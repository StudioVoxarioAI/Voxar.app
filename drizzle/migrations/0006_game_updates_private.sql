-- Soukromé úložiště her: buildy Ashes of Eryon a Fantasy (bucket game-updates, složka unity/) smí stáhnout jen
-- přihlášený uživatel s přístupem ke konkrétní hře (game_can_play – správce, editor, nebo udělený přístup).
-- (Přepnutí bucketu game-updates na soukromý se provádí zvlášť přes nastavení úložiště.)

drop policy if exists game_updates_launcher_read on storage.objects;
create policy game_updates_launcher_read on storage.objects for select to anon, authenticated
  using (bucket_id = 'game-updates' and name like 'launcher/%');

drop policy if exists game_updates_fantasy_read on storage.objects;
create policy game_updates_fantasy_read on storage.objects for select to authenticated
  using (
    bucket_id = 'game-updates'
    and (name like 'unity/fantasy/%' or name = 'unity/latest-fantasy.json')
    and public.game_can_play('fantasy')
  );

drop policy if exists game_updates_ashes_read on storage.objects;
create policy game_updates_ashes_read on storage.objects for select to authenticated
  using (
    bucket_id = 'game-updates'
    and name like 'unity/%'
    and name not like 'unity/fantasy/%'
    and name <> 'unity/latest-fantasy.json'
    and public.game_can_play('ashes-of-eryon')
  );