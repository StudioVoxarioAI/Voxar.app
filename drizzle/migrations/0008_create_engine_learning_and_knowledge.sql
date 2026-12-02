create table if not exists public.engine_learning_events (
    user_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
    id         text        not null check (char_length(id) between 4 and 80),
    kind       text        not null default 'print' check (kind in ('print', 'model')),
    data       jsonb       not null check (octet_length(data::text) < 262144),
    created_at timestamptz not null default now(),
    primary key (user_id, id)
);
create index if not exists engine_learning_events_user_created on public.engine_learning_events (user_id, created_at);
alter table public.engine_learning_events enable row level security;
drop policy if exists "engine learning: read own" on public.engine_learning_events;
create policy "engine learning: read own" on public.engine_learning_events for select to authenticated using (user_id = auth.uid());
drop policy if exists "engine learning: insert own" on public.engine_learning_events;
create policy "engine learning: insert own" on public.engine_learning_events for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "engine learning: update own" on public.engine_learning_events;
create policy "engine learning: update own" on public.engine_learning_events for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "engine learning: delete own" on public.engine_learning_events;
create policy "engine learning: delete own" on public.engine_learning_events for delete to authenticated using (user_id = auth.uid());
grant select, insert, update, delete on public.engine_learning_events to authenticated;

create table if not exists public.engine_knowledge (
    id         bigserial   primary key,
    version    text        not null unique,
    hash       text        not null,
    users      integer     not null default 0,
    data       jsonb       not null,
    created_at timestamptz not null default now()
);
alter table public.engine_knowledge enable row level security;
drop policy if exists "engine knowledge: read all" on public.engine_knowledge;
create policy "engine knowledge: read all" on public.engine_knowledge for select to anon, authenticated using (true);
grant select on public.engine_knowledge to anon, authenticated;