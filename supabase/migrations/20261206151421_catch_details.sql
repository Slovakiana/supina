-- Ďalšie údaje k úlovku: starostlivosť o rybu (čas mimo vody, ošetrená,
-- zranenie) a neskôr bohatší denník. Jeden JSON, aby nové polia nepotrebovali
-- migráciu; veľkosť je obmedzená.
alter table public.catches
  add column details jsonb not null default '{}'::jsonb
  constraint catches_details_object check (
    jsonb_typeof(details) = 'object' and pg_column_size(details) <= 4096
  );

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
                              weather, details, visibility)
  values (p_catch_id, f.id, p_side, p_weight_kg, p_length_cm, p_photo_path, p_note,
          coalesce(p_caught_at, now()),
          p_extras->>'bait', p_extras->>'rig', (p_extras->>'depth_m')::numeric,
          (p_extras->>'released')::boolean,
          case when jsonb_typeof(p_extras->'weather') = 'object' then p_extras->'weather' end,
          case when jsonb_typeof(p_extras->'details') = 'object' then p_extras->'details' else '{}'::jsonb end,
          p_visibility);
  return f;
end $$;

