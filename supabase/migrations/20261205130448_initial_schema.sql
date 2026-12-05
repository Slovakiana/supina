-- Profily rybárov (1:1 k auth.users)
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 40),
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'), ''), 'Rybár'));
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Revíry
create table public.waters (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 80),
  type text not null check (type in ('private', 'union')),
  location text,
  created_by uuid not null default auth.uid() references public.profiles(id),
  created_at timestamptz not null default now()
);

-- Konkrétne ryby (jedince)
create table public.fish (
  id uuid primary key default gen_random_uuid(),
  water_id uuid not null references public.waters(id) on delete cascade,
  species text not null,
  name text not null check (char_length(name) between 1 and 40),
  named_by uuid not null default auth.uid() references public.profiles(id),
  created_at timestamptz not null default now()
);
create index fish_water_species on public.fish (water_id, species);
create index fish_named_by on public.fish (named_by);

-- Úlovky
create table public.catches (
  id uuid primary key default gen_random_uuid(),
  fish_id uuid not null references public.fish(id) on delete cascade,
  angler_id uuid not null default auth.uid() references public.profiles(id),
  caught_at timestamptz not null default now(),
  side text not null check (side in ('left', 'right')),
  weight_kg numeric(5,2) check (weight_kg > 0 and weight_kg < 200),
  length_cm numeric(5,1) check (length_cm > 0 and length_cm < 400),
  photo_path text,
  note text check (char_length(note) <= 500),
  created_at timestamptz not null default now()
);
create index catches_fish on public.catches (fish_id, caught_at desc);
create index catches_angler on public.catches (angler_id, caught_at desc);
create index catches_caught_at on public.catches (caught_at desc);

-- Row Level Security: prihlásení vidia všetko, meniť môžu len svoje.
alter table public.profiles enable row level security;
alter table public.waters   enable row level security;
alter table public.fish     enable row level security;
alter table public.catches  enable row level security;

create policy "profiles readable" on public.profiles for select to authenticated using (true);
create policy "own profile update" on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy "waters readable" on public.waters for select to authenticated using (true);
create policy "waters insert" on public.waters for insert to authenticated
  with check (created_by = (select auth.uid()));
create policy "own waters update" on public.waters for update to authenticated
  using (created_by = (select auth.uid())) with check (created_by = (select auth.uid()));

create policy "fish readable" on public.fish for select to authenticated using (true);
create policy "fish insert" on public.fish for insert to authenticated
  with check (named_by = (select auth.uid()));
create policy "own fish rename" on public.fish for update to authenticated
  using (named_by = (select auth.uid())) with check (named_by = (select auth.uid()));

create policy "catches readable" on public.catches for select to authenticated using (true);
create policy "catches insert" on public.catches for insert to authenticated
  with check (angler_id = (select auth.uid()));
create policy "own catches update" on public.catches for update to authenticated
  using (angler_id = (select auth.uid())) with check (angler_id = (select auth.uid()));
create policy "own catches delete" on public.catches for delete to authenticated
  using (angler_id = (select auth.uid()));

-- Úložisko fotiek: verejné čítanie, nahrávať len do vlastného priečinka <user_id>/...
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('catch-photos', 'catch-photos', true, 10485760, array['image/jpeg','image/png','image/heic','image/webp']);

create policy "upload own catch photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'catch-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "delete own catch photos" on storage.objects for delete to authenticated
  using (bucket_id = 'catch-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
