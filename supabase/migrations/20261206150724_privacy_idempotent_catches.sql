-- 1) Mazanie fotiek: Storage pri remove() a list() potrebuje aj SELECT.
--    Bez tohto pravidla sa fotky pri zmazaní úlovku či účtu nezmazali.
create policy "read own catch photos" on storage.objects for select to authenticated
  using (bucket_id = 'catch-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "read own avatar" on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- 2) Súkromný úlovok: vidí ho len autor.
alter table public.catches
  add column visibility text not null default 'public'
  check (visibility in ('public', 'private'));

drop policy "catches readable" on public.catches;
create policy "catches readable" on public.catches for select to authenticated
  using (visibility = 'public' or angler_id = (select auth.uid()));

-- Súkromný úlovok nikomu nepošle upozornenie.
create or replace function public.notify_recatch()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r uuid;
begin
  if new.visibility = 'private' then return new; end if;
  for r in
    select distinct c.angler_id from public.catches c
     where c.fish_id = new.fish_id and c.id <> new.id
    union
    select f.named_by from public.fish f where f.id = new.fish_id
  loop
    perform public.notify(r, 'recatch', new.angler_id, new.id, new.fish_id);
  end loop;
  return new;
end $$;
revoke execute on function public.notify_recatch() from public, anon, authenticated;

-- 3) Nová ryba + prvý úlovok naraz, s ID úlovku z appky. Opakované
--    odoslanie (výpadok siete po zápise) vráti tú istú rybu, nie duplikát.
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
                              note, caught_at, bait, rig, depth_m, released,
                              weather, visibility)
  values (p_catch_id, f.id, p_side, p_weight_kg, p_length_cm, p_photo_path, p_note,
          coalesce(p_caught_at, now()),
          p_extras->>'bait', p_extras->>'rig', (p_extras->>'depth_m')::numeric,
          (p_extras->>'released')::boolean,
          case when jsonb_typeof(p_extras->'weather') = 'object' then p_extras->'weather' end,
          p_visibility);
  return f;
end $$;

revoke execute on function public.create_fish_with_catch(uuid, uuid, text, text, text, text, numeric, numeric, text, timestamptz, jsonb, text) from public, anon;
grant execute on function public.create_fish_with_catch(uuid, uuid, text, text, text, text, numeric, numeric, text, timestamptz, jsonb, text) to authenticated;
