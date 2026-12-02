-- Tržiště 3D modelů (/modely): tvůrci z Voxario Studio Engine prodávají nebo zdarma sdílejí modely.
--
-- * market_sellers   – stav prodejce: Stripe Connect Express účet, deklarované datum narození, ověření 18+.
-- * market_listings  – nabídky modelů. Každá nová nabídka čeká na schválení (status 'pending').
-- * market_purchases – nákupy (zdarma i placené přes Stripe Checkout, destination charge na účet prodejce).
-- * market_reports   – nahlášení nabídek kupujícími.
--
-- Zápisy dělají jen edge funkce (service role): market-seller, market-submit, market-checkout,
-- market-download, market-admin a stripe-webhook. Klient smí jen číst (a nahlásit nabídku).
-- Skript je idempotentní – lze ho spustit opakovaně.

-- ── Prodejci ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.market_sellers (
  user_id uuid primary key references auth.users (id) on delete cascade,
  stripe_account_id text,
  declared_dob date,
  charges_enabled boolean not null default false,
  payouts_enabled boolean not null default false,
  details_submitted boolean not null default false,
  age_verified boolean not null default false,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create unique index if not exists market_sellers_stripe_account_idx
  on public.market_sellers (stripe_account_id) where stripe_account_id is not null;

alter table public.market_sellers enable row level security;

drop policy if exists market_sellers_own_read on public.market_sellers;
create policy market_sellers_own_read on public.market_sellers
  for select to authenticated using (user_id = auth.uid());

drop policy if exists market_sellers_staff_read on public.market_sellers;
create policy market_sellers_staff_read on public.market_sellers
  for select to authenticated
  using (public.has_role(auth.uid(), 'admin') or public.has_role(auth.uid(), 'editor'));

-- ── Nabídky ──────────────────────────────────────────────────────────────────────────────
create table if not exists public.market_listings (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references auth.users (id) on delete cascade,
  title text not null check (char_length(title) between 3 and 80),
  description text not null default '' check (char_length(description) <= 2000),
  category text not null check (category in ('game_asset', 'blockbench', 'print_model', 'animation')),
  tags text[] not null default '{}',
  file_path text not null,
  file_name text,
  file_size bigint,
  preview_paths text[] not null default '{}',
  price_czk integer not null default 0 check (price_czk = 0 or price_czk between 15 and 50000),
  platform_share_pct integer not null default 10 check (platform_share_pct between 0 and 100),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'removed')),
  moderation_note text,
  auto_flags text[] not null default '{}',
  engine_version text,
  downloads integer not null default 0,
  sales integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  approved_at timestamptz
);

create index if not exists market_listings_status_idx on public.market_listings (status, created_at desc);
create index if not exists market_listings_seller_idx on public.market_listings (seller_id, created_at desc);
create index if not exists market_listings_category_idx on public.market_listings (category) where status = 'approved';

alter table public.market_listings enable row level security;

drop policy if exists market_listings_public_read on public.market_listings;
create policy market_listings_public_read on public.market_listings
  for select to anon, authenticated using (status = 'approved');

drop policy if exists market_listings_own_read on public.market_listings;
create policy market_listings_own_read on public.market_listings
  for select to authenticated using (seller_id = auth.uid());

drop policy if exists market_listings_staff_read on public.market_listings;
create policy market_listings_staff_read on public.market_listings
  for select to authenticated
  using (public.has_role(auth.uid(), 'admin') or public.has_role(auth.uid(), 'editor'));

create or replace function public.market_touch_updated_at()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists market_listings_touch on public.market_listings;
create trigger market_listings_touch before update on public.market_listings
  for each row execute function public.market_touch_updated_at();

drop trigger if exists market_sellers_touch on public.market_sellers;
create trigger market_sellers_touch before update on public.market_sellers
  for each row execute function public.market_touch_updated_at();

-- ── Nákupy ───────────────────────────────────────────────────────────────────────────────
create table if not exists public.market_purchases (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.market_listings (id) on delete cascade,
  buyer_id uuid not null references auth.users (id) on delete cascade,
  amount_czk integer not null default 0,
  platform_fee_czk integer not null default 0,
  status text not null default 'pending' check (status in ('pending', 'paid', 'cancelled', 'refunded')),
  stripe_session_id text,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);

create index if not exists market_purchases_buyer_idx on public.market_purchases (buyer_id, created_at desc);
create index if not exists market_purchases_listing_idx on public.market_purchases (listing_id);
-- jeden kupující nemůže mít stejný model zaplacený dvakrát
create unique index if not exists market_purchases_one_paid_idx
  on public.market_purchases (listing_id, buyer_id) where status = 'paid';

alter table public.market_purchases enable row level security;

drop policy if exists market_purchases_buyer_read on public.market_purchases;
create policy market_purchases_buyer_read on public.market_purchases
  for select to authenticated using (buyer_id = auth.uid());

drop policy if exists market_purchases_seller_read on public.market_purchases;
create policy market_purchases_seller_read on public.market_purchases
  for select to authenticated
  using (exists (select 1 from public.market_listings l where l.id = market_purchases.listing_id and l.seller_id = auth.uid()));

drop policy if exists market_purchases_admin_read on public.market_purchases;
create policy market_purchases_admin_read on public.market_purchases
  for select to authenticated using (public.has_role(auth.uid(), 'admin'));

-- atomické navýšení počtu prodejů (volá stripe-webhook / market-checkout přes service role)
create or replace function public.market_increment_sales(_listing_id uuid)
returns void language sql security definer set search_path = public as $$
  update public.market_listings set sales = sales + 1 where id = _listing_id;
$$;

create or replace function public.market_increment_downloads(_listing_id uuid)
returns void language sql security definer set search_path = public as $$
  update public.market_listings set downloads = downloads + 1 where id = _listing_id;
$$;

revoke all on function public.market_increment_sales(uuid) from public, anon, authenticated;
revoke all on function public.market_increment_downloads(uuid) from public, anon, authenticated;
grant execute on function public.market_increment_sales(uuid) to service_role;
grant execute on function public.market_increment_downloads(uuid) to service_role;

-- ── Nahlášení ────────────────────────────────────────────────────────────────────────────
create table if not exists public.market_reports (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.market_listings (id) on delete cascade,
  reporter_id uuid not null references auth.users (id) on delete cascade,
  reason text not null check (char_length(reason) between 3 and 500),
  handled boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists market_reports_open_idx on public.market_reports (handled, created_at desc);

alter table public.market_reports enable row level security;

drop policy if exists market_reports_insert_own on public.market_reports;
create policy market_reports_insert_own on public.market_reports
  for insert to authenticated with check (reporter_id = auth.uid() and handled = false);

drop policy if exists market_reports_staff_read on public.market_reports;
create policy market_reports_staff_read on public.market_reports
  for select to authenticated
  using (public.has_role(auth.uid(), 'admin') or public.has_role(auth.uid(), 'editor'));

drop policy if exists market_reports_staff_update on public.market_reports;
create policy market_reports_staff_update on public.market_reports
  for update to authenticated
  using (public.has_role(auth.uid(), 'admin') or public.has_role(auth.uid(), 'editor'))
  with check (public.has_role(auth.uid(), 'admin') or public.has_role(auth.uid(), 'editor'));

-- ── Práva ────────────────────────────────────────────────────────────────────────────────
grant select on public.market_listings to anon, authenticated;
grant select on public.market_sellers to authenticated;
grant select on public.market_purchases to authenticated;
grant select, insert, update on public.market_reports to authenticated;
grant all on public.market_sellers, public.market_listings, public.market_purchases, public.market_reports to service_role;

-- ── Úložiště ─────────────────────────────────────────────────────────────────────────────
-- market-files: soukromé soubory modelů (stahování jen přes podepsaný odkaz z funkce market-download)
insert into storage.buckets (id, name, public, file_size_limit)
values ('market-files', 'market-files', false, 104857600)
on conflict (id) do update set public = false, file_size_limit = 104857600;

-- market-previews: veřejné náhledy (jen obrázky do 5 MB)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('market-previews', 'market-previews', true, 5242880, array['image/png', 'image/jpeg', 'image/webp', 'image/gif'])
on conflict (id) do update set public = true, file_size_limit = 5242880,
  allowed_mime_types = array['image/png', 'image/jpeg', 'image/webp', 'image/gif'];

drop policy if exists market_files_owner_insert on storage.objects;
create policy market_files_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'market-files' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists market_files_owner_read on storage.objects;
create policy market_files_owner_read on storage.objects for select to authenticated
  using (bucket_id = 'market-files' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists market_files_owner_delete on storage.objects;
create policy market_files_owner_delete on storage.objects for delete to authenticated
  using (bucket_id = 'market-files' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists market_previews_owner_insert on storage.objects;
create policy market_previews_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'market-previews' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists market_previews_owner_delete on storage.objects;
create policy market_previews_owner_delete on storage.objects for delete to authenticated
  using (bucket_id = 'market-previews' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists market_previews_public_read on storage.objects;
create policy market_previews_public_read on storage.objects for select to anon, authenticated
  using (bucket_id = 'market-previews');
