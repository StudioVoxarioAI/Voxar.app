drop policy if exists "Cosmetics are viewable by everyone" on public.user_cosmetics;

drop policy if exists "Equipped cosmetics are public" on public.user_cosmetics;

create policy "Equipped cosmetics are public" on public.user_cosmetics

  for select using (

    equipped = true

    or auth.uid() = user_id

    or public.has_role(auth.uid(), 'admin')

    or public.has_role(auth.uid(), 'editor')

  );