-- Profilová fotka rybára (cesta v buckete avatars)
alter table public.profiles add column avatar_path text;

-- Lajky úlovkov
create table public.catch_likes (
  catch_id uuid not null references public.catches(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (catch_id, user_id)
);
create index catch_likes_user on public.catch_likes (user_id);

-- Komentáre k úlovkom
create table public.catch_comments (
  id uuid primary key default gen_random_uuid(),
  catch_id uuid not null references public.catches(id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index catch_comments_catch on public.catch_comments (catch_id, created_at);
create index catch_comments_author on public.catch_comments (author_id);

alter table public.catch_likes enable row level security;
alter table public.catch_comments enable row level security;

create policy "likes readable" on public.catch_likes for select to authenticated using (true);
create policy "like as self" on public.catch_likes for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "unlike own" on public.catch_likes for delete to authenticated
  using (user_id = (select auth.uid()));

create policy "comments readable" on public.catch_comments for select to authenticated using (true);
create policy "comment as self" on public.catch_comments for insert to authenticated
  with check (author_id = (select auth.uid()));
-- Komentár zmaže autor alebo majiteľ úlovku.
create policy "delete own or on own catch" on public.catch_comments for delete to authenticated
  using (
    author_id = (select auth.uid())
    or exists (select 1 from public.catches c
               where c.id = catch_id and c.angler_id = (select auth.uid()))
  );

-- Keď sa zmaže posledný úlovok ryby, ryba bez úlovkov sa odstráni.
create or replace function public.delete_fish_without_catches()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.fish f
  where f.id = old.fish_id
    and not exists (select 1 from public.catches c where c.fish_id = old.fish_id);
  return null;
end $$;
revoke execute on function public.delete_fish_without_catches() from public, anon, authenticated;

create trigger catches_cleanup_fish
  after delete on public.catches
  for each row execute function public.delete_fish_without_catches();

-- Profilové fotky: verejné čítanie, zápis len do vlastného priečinka.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 5242880, array['image/jpeg','image/png','image/heic','image/webp']);

create policy "upload own avatar" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "delete own avatar" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
