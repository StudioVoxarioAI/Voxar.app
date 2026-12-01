-- Voxario Studio Engine: sdílené znalosti („mirror patch“) pro všechny klienty.
-- Každý den v 17:00 workflow knowledge.yml (engine) sloučí naučené od všech uživatelů do anonymního
-- balíčku (jen hodnoty potvrzené >= 3 uživateli, žádná jména souborů ani vlastní vzory) a pokud se
-- změnil, vloží nový řádek. Číst smí každý engine (i bez přihlášení), zapisuje jen service_role.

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
create policy "engine knowledge: read all" on public.engine_knowledge
    for select to anon, authenticated using (true);

grant select on public.engine_knowledge to anon, authenticated;
