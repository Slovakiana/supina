-- Nástraha, montáž, hĺbka a miesto sú rybárske tajomstvo: presúvajú sa
-- z catches do vlastnej tabuľky. Vidí ich autor; ostatní len vtedy, keď
-- ich rybár zdieľa (shared) a úlovok je verejný.
create table public.catch_journal (
  catch_id uuid primary key references public.catches(id) on delete cascade,
  angler_id uuid not null default auth.uid()
    references public.profiles(id) on delete cascade,
  shared boolean not null default false,
  data jsonb not null default '{}'::jsonb
    constraint catch_journal_data_object check (
      jsonb_typeof(data) = 'object' and pg_column_size(data) <= 4096
    ),
  updated_at timestamptz not null default now()
);
create index catch_journal_angler_id_idx on public.catch_journal (angler_id);

alter table public.catch_journal enable row level security;

create policy "journal readable" on public.catch_journal
  for select to authenticated using (
    angler_id = (select auth.uid())
    or (shared and exists (
      select 1 from public.catches c
       where c.id = catch_id and c.visibility = 'public'))
  );
create policy "journal insert own" on public.catch_journal
  for insert to authenticated with check (
    angler_id = (select auth.uid())
    and exists (select 1 from public.catches c
                 where c.id = catch_id and c.angler_id = (select auth.uid()))
  );
create policy "journal update own" on public.catch_journal
  for update to authenticated
  using (angler_id = (select auth.uid()))
  with check (
    angler_id = (select auth.uid())
    and exists (select 1 from public.catches c
                 where c.id = catch_id and c.angler_id = (select auth.uid()))
  );
create policy "journal delete own" on public.catch_journal
  for delete to authenticated using (angler_id = (select auth.uid()));

revoke all on public.catch_journal from anon;
grant select, insert, update, delete on public.catch_journal to authenticated;

-- Zatiaľ v nich nie sú žiadne údaje (overené pred migráciou).
alter table public.catches
  drop column bait,
  drop column rig,
  drop column depth_m;

create or replace function public.create_fish_with_catch(
  p_catch_id uuid,
  p_water_id uuid,
  p_species text,
  p_name text,
  p_side text,
  p_photo_path text,
  p_weight_kg numeric default null,
  p_length_cm numeric default null,
  p_note text default null,
  p_caught_at timestamptz default null,
  p_extras jsonb default '{}'::jsonb,
  p_visibility text default 'public'
) returns public.fish
language plpgsql security invoker set search_path = '' as $$
declare
  f public.fish;
begin
  select fi.* into f from public.catches c join public.fish fi on fi.id = c.fish_id
   where c.id = p_catch_id and c.angler_id = (select auth.uid());
  if found then return f; end if;

  insert into public.fish (water_id, species, name)
  values (p_water_id, p_species, p_name)
  returning * into f;

  insert into public.catches (id, fish_id, side, weight_kg, length_cm, photo_path,
                              note, caught_at, released, weather, details,
                              visibility)
  values (p_catch_id, f.id, p_side, p_weight_kg, p_length_cm, p_photo_path, p_note,
          coalesce(p_caught_at, now()),
          (p_extras->>'released')::boolean,
          case when jsonb_typeof(p_extras->'weather') = 'object' then p_extras->'weather' end,
          case when jsonb_typeof(p_extras->'details') = 'object' then p_extras->'details' else '{}'::jsonb end,
          p_visibility);

  if jsonb_typeof(p_extras->'journal') = 'object' and p_extras->'journal' <> '{}'::jsonb then
    insert into public.catch_journal (catch_id, angler_id, shared, data)
    values (p_catch_id, (select auth.uid()),
            coalesce((p_extras->>'journal_shared')::boolean, false),
            p_extras->'journal');
  end if;
  return f;
end $$;

