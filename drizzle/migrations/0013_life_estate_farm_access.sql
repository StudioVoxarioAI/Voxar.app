-- Life Estate Farm (hra na Voxario Studio Engine): přístup jako u Fantasy – správce, editor nebo udělený přístup
-- (game_access). Buildy v soukromém bucketu game-updates:
--   unity/life-estate-farm/…, unity/latest-life-estate-farm.json  → Life Estate Farm

create or replace function public.game_access_known(p_game text)
returns boolean language sql immutable as $$
  select p_game in ('ashes-of-eryon', 'fantasy', 'life-estate-farm');
$$;

create or replace function public.my_platform_role()
returns jsonb language sql stable security definer set search_path = public as $$
  select case when auth.uid() is null then jsonb_build_object('signed_in', false) else jsonb_build_object(
    'signed_in', true,
    'role', case when public.has_role(auth.uid(), 'admin') then 'admin'
                 when public.has_role(auth.uid(), 'editor') then 'editor' else 'player' end,
    'games', (select coalesce(jsonb_agg(g), '[]'::jsonb)
              from unnest(array['ashes-of-eryon', 'fantasy', 'life-estate-farm']) g where public.game_can_play(g)),
    'manages', (select coalesce(jsonb_agg(g), '[]'::jsonb)
                from unnest(array['ashes-of-eryon', 'fantasy', 'life-estate-farm']) g where public.game_is_manager(g))
  ) end;
$$;

drop policy if exists game_updates_life_estate_farm_read on storage.objects;
create policy game_updates_life_estate_farm_read on storage.objects for select to authenticated
  using (
    bucket_id = 'game-updates'
    and (name like 'unity/life-estate-farm/%' or name = 'unity/latest-life-estate-farm.json')
    and public.game_can_play('life-estate-farm')
  );

-- Ashes of Eryon: všechno ostatní v unity/ kromě Fantasy a Life Estate Farm
drop policy if exists game_updates_ashes_read on storage.objects;
create policy game_updates_ashes_read on storage.objects for select to authenticated
  using (
    bucket_id = 'game-updates'
    and name like 'unity/%'
    and name not like 'unity/fantasy/%'
    and name <> 'unity/latest-fantasy.json'
    and name not like 'unity/life-estate-farm/%'
    and name <> 'unity/latest-life-estate-farm.json'
    and public.game_can_play('ashes-of-eryon')
  );
