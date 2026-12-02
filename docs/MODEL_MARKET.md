# Tržiště 3D modelů (/modely) – co je potřeba nastavit

Tvůrci z **Voxario Studio Engine** mohou na webu (a přímo z enginu) prodávat nebo zdarma sdílet své modely.
Kód je hotový (web, edge funkce, migrace). Aby tržiště fungovalo naostro, musí správce udělat kroky níže.

## 0) Prompt pro Lovable chat (zkopíruj celý blok)

> Spusť prosím přesně tuto SQL migraci na databázi projektu (soubor `supabase/migrations/20261202120000_model_market.sql`).
> Migrace je idempotentní – lze ji spustit opakovaně. Nic v ní neměň, nic dalšího nepřidávej. Po spuštění
> nasaď edge funkce `market-seller`, `market-submit`, `market-checkout`, `market-download`, `market-admin`
> a znovu `stripe-webhook` (všechny mají v `supabase/config.toml` `verify_jwt = false`, ověřují uživatele samy).

```sql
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
```

## 1) Migrace a funkce

1. Vlož prompt výše do Lovable chatu (nebo SQL spusť v Supabase SQL editoru).
2. Zkontroluj, že vznikly tabulky `market_sellers`, `market_listings`, `market_purchases`, `market_reports`
   a buckety `market-files` (soukromý, 100 MB) a `market-previews` (veřejný, 5 MB, jen obrázky).
   > Pozor: celkový limit velikosti souboru v úložišti projektu může být nižší (výchozí bývá 50 MB). Pokud chceš
   > opravdu 100 MB, zvyš ho v Supabase → Storage → Settings (Upload file size limit).
3. Nasaď edge funkce (Lovable je nasadí samo po commitu, případně je o to požádej).

## 2) Stripe Connect (výplaty prodejcům)

1. Stripe Dashboard → **Connect** → *Get started*. Zvol model **Platform / marketplace** a typ účtů **Express**.
2. Vyplň **platform profile** (co platforma dělá: tržiště digitálních 3D modelů, prodejci jsou jednotlivci,
   platby přijímá platforma pomocí *destination charges*).
3. Connect → Settings → **Branding** (název, logo, barva) – uvidí to prodejci při onboardingu.
4. Connect → Settings → Express: povol země prodejců (minimálně **Česko**) a výplaty v CZK.
5. Zkontroluj, že máš v Settings → Payment methods zapnuté **karty, Apple Pay a Google Pay** (Checkout je pak
   nabídne kupujícím sám).
6. Vše nejdřív vyzkoušej v **testovacím režimu** (sk_test_…), pak přepni na live klíče.

**Zvolené nastavení v průvodci Stripe Connect (2. 12. 2026)** – odpovídá kódu, při změně je nutné upravit funkce:

| Otázka v průvodci | Volba | Proč |
|---|---|---|
| Kdo přijímá platby | *Buyers will purchase from you* | destination charges v `market-checkout` |
| Výplaty | *Sellers will be paid out individually* | 1 nákup = 1 model = 1 autor |
| Onboarding | *Onboarding hosted by Stripe* | Account Link v `market-seller` (`/prodej` → Stripe → zpět) |
| Dashboard prodejců | *Express Dashboard* | login link „Stripe přehled výplat“ na `/prodej` |
| Odvětví | *E-commerce products* | tržiště digitálních 3D modelů |
| Prodejci nabízejí podobné zboží | *Yes, they're similar* | všichni prodávají 3D modely |
| Cena jedné položky | *Less than $10,000 USD* | cena modelu 15–50 000 Kč |

Prodejci z EU, Velké Británie a Gibraltaru; vratky a spory řeší platforma (ručně ve Stripe Dashboardu).

## 3) Webhook

Stávající koncový bod `https://<projekt>.supabase.co/functions/v1/stripe-webhook` zůstává. Přidej do něj události:

- `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`,
  `checkout.session.expired` (už tam jsou kvůli obchodu – nákupy modelů se poznají podle `metadata.market_purchase_id`),
- **`account.updated`** – změny účtů prodejců. Tahle událost chodí z *připojených účtů*, takže ve Stripe vytvoř
  **druhý koncový bod se stejnou URL** a zaškrtni „**Listen to events on Connected accounts**“ s událostí
  `account.updated`. Jeho podpisový klíč (whsec_…) ulož jako `STRIPE_CONNECT_WEBHOOK_SECRET`.
  Funkce přijme podpis od kteréhokoli z obou klíčů.

Když webhook `account.updated` chybí, stav prodejce se stejně obnoví při otevření stránky `/prodej`
(funkce `market-seller` → `status` si ho načte přímo ze Stripe).

## 4) Secrets (Lovable Cloud → Secrets)

| Název | Povinné | Popis |
|---|---|---|
| `STRIPE_SECRET_KEY` | ano | už existuje (obchod); musí patřit účtu se zapnutým Connect |
| `STRIPE_WEBHOOK_SECRET` | ano | už existuje (platformní koncový bod) |
| `STRIPE_CONNECT_WEBHOOK_SECRET` | doporučené | podpisový klíč Connect koncového bodu (`account.updated`) |
| `GOOGLE_GEMINI_API_KEY` | volitelné | AI kontrola náhledů; bez něj se AI přeskočí a nabídka dostane příznak `ai:unchecked` |

Žádné klíče nepatří do kódu ani do `VITE_*` proměnných.

## 5) Jak fungují peníze a poplatky

- Prodejce si u každého modelu nastaví **cenu** (0 Kč = zdarma, jinak 15–50 000 Kč) a **dobrovolný podíl pro
  platformu** 0–100 % (výchozí 10 %).
- Platba je Stripe **destination charge**: kupující platí na platformě (Checkout, karta / Apple Pay / Google Pay),
  `application_fee_amount = podíl platformy + odhad poplatku brány (3 % + 8 Kč)` zůstane platformě a zbytek Stripe
  automaticky převede na Express účet prodejce (`transfer_data[destination]`). Výplaty na bankovní účet řídí Stripe
  podle nastavení prodejce (přehled v „Stripe přehled výplat“ na `/prodej`).
- **Kdo platí poplatky Stripe:** u destination charges strhává Stripe poplatek z účtu platformy. Proto se k
  dobrovolnému podílu přičítá odhad poplatku brány (3 % + 8 Kč, funkce `market-checkout`, na webu `gatewayFee`
  v `src/lib/market.ts`). Prodejce tak dostane `cena − podíl platformy − poplatek brány` a platforma neprodělá
  ani při podílu 0 %. Pokud se poplatky Stripe změní, uprav obě místa.
- Vrácení peněz (refund) se dělá ručně ve Stripe Dashboardu (u destination charge zaškrtni „reverse transfer“
  a případně „refund application fee“); stav nákupu v `market_purchases` pak ručně nastav na `refunded`.

## 6) Ověření 18+

- Zdarma sdílet smí každý přihlášený uživatel (bez Stripe).
- Prodávat za peníze smí jen **ověřený prodejce**: na `/prodej` zadá datum narození (musí mu být 18+), pak ho
  Stripe provede onboardingem (totožnost, datum narození, bankovní účet).
- `age_verified = true` jen když: deklarovaný věk ≥ 18 **a** Stripe `details_submitted` **a** `charges_enabled`
  **a** (pokud Stripe vrátí `individual.dob`) i věk podle Stripe ≥ 18.

## 7) Moderace

1. Každá nová nabídka má stav **Čeká na schválení** (`pending`) a veřejně není vidět.
2. Automaticky: filtr nevhodných slov (CZ + EN, celé slovo, bez ohledu na diakritiku a záměny 0/1/3/4/@) na název,
   popis a štítky – nález = nabídka se vůbec neuloží. AI (Gemini) zkontroluje náhledy – nález
   (`ai:nsfw`, `ai:gore`, `ai:hate`, `ai:scam`) se jen zvýrazní moderátorovi.
3. Admin / editor na **`/admin/modely`** (odkaz v Administraci → Zakázky → Modely) vidí frontu, náhledy, příznaky,
   může soubor stáhnout, **schválit**, **zamítnout** s poznámkou, nebo schválený model **odstranit**.
4. Kupující mohou model **nahlásit**; nahlášení jsou ve stejné stránce na záložce „Nahlášení“.
5. Max. 20 čekajících nabídek na uživatele.

## 8) Rozhraní pro Voxario Studio Engine

Všechny funkce: `POST https://<projekt>.supabase.co/functions/v1/<funkce>`, hlavička
`Authorization: Bearer <access token uživatele>` + `apikey: <anon key>`, tělo JSON. Chyby vrací `{ error: "…" }`
česky s HTTP kódem 4xx/5xx.

| Funkce | Požadavek | Odpověď |
|---|---|---|
| `market-seller` | `{action:"status"}` | `{has_account, charges_enabled, payouts_enabled, details_submitted, age_verified, declared_dob}` |
| `market-seller` | `{action:"onboard", dob:"YYYY-MM-DD", country?:"CZ"}` | `{url}` (onboarding Stripe) |
| `market-seller` | `{action:"dashboard"}` | `{url}` (Stripe Express přehled) |
| `market-submit` | `{title, description, category, tags, price_czk, platform_share_pct, file_path, file_name, file_size, preview_paths, engine_version}` | `{id, status:"pending"}` |
| `market-checkout` | `{listing_id}` | `{url}` nebo `{free:true}` |
| `market-download` | `{listing_id}` | `{url, file_name}` (podepsaný odkaz na 1 h) |
| `market-admin` | `{listing_id, action:"approve"\|"reject"\|"remove", note?}` / `{action:"report-handled", report_id}` | `{ok:true, status?}` |

Nahrávání souborů: engine nahraje model do bucketu `market-files` na cestu `<user_id>/<uuid>-<název>` a 1–5 náhledů
(PNG/JPG/WEBP/GIF, max 5 MB) do `market-previews/<user_id>/<uuid>.<přípona>` (Supabase Storage API s tokenem
uživatele), pak zavolá `market-submit`. Kategorie: `game_asset`, `blockbench`, `print_model`, `animation`.
