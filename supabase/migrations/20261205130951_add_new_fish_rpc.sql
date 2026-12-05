-- Nová ryba + jej prvý úlovok v jednej transakcii (RLS platí, SECURITY INVOKER).
create or replace function public.add_new_fish(
  p_water_id uuid,
  p_species text,
  p_name text,
  p_side text,
  p_photo_path text,
  p_weight_kg numeric default null,
  p_length_cm numeric default null,
  p_note text default null
) returns public.fish
language plpgsql security invoker set search_path = '' as $$
declare
  f public.fish;
begin
  insert into public.fish (water_id, species, name)
  values (p_water_id, p_species, p_name)
  returning * into f;

  insert into public.catches (fish_id, side, weight_kg, length_cm, photo_path, note)
  values (f.id, p_side, p_weight_kg, p_length_cm, p_photo_path, p_note);

  return f;
end $$;

revoke execute on function public.add_new_fish(uuid, text, text, text, text, numeric, numeric, text) from public, anon;
grant execute on function public.add_new_fish(uuid, text, text, text, text, numeric, numeric, text) to authenticated;
