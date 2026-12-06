-- 1) Rybársky denník: viac údajov o úlovku a počasie.
-- Presná poloha sa NEUKLADÁ (úlovky vidia všetci); appka z nej len
-- zistí počasie a uloží ho.
alter table public.catches
  add column bait text check (char_length(bait) <= 80),
  add column rig text check (char_length(rig) <= 80),
  add column depth_m numeric(4,1) check (depth_m >= 0 and depth_m < 100),
  add column released boolean,
  add column weather jsonb;

-- 2) Nahlásenie nevhodného obsahu (pravidlá App Store / Google Play).
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  catch_id uuid references public.catches(id) on delete cascade,
  comment_id uuid references public.catch_comments(id) on delete cascade,
  reported_user_id uuid references public.profiles(id) on delete cascade,
  reason text not null check (char_length(reason) between 1 and 500),
  created_at timestamptz not null default now(),
  check (num_nonnulls(catch_id, comment_id, reported_user_id) >= 1)
);
create index reports_reporter_id_idx on public.reports (reporter_id);
create index reports_catch_id_idx on public.reports (catch_id);
create index reports_comment_id_idx on public.reports (comment_id);
create index reports_reported_user_id_idx on public.reports (reported_user_id);
alter table public.reports enable row level security;
create policy "report as self" on public.reports for insert to authenticated
  with check (reporter_id = (select auth.uid()));
create policy "read own reports" on public.reports for select to authenticated
  using (reporter_id = (select auth.uid()));

-- 3) Blokovanie rybárov (ich obsah sa blokujúcemu nezobrazí).
create table public.blocks (
  blocker_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index blocks_blocked_id_idx on public.blocks (blocked_id);
alter table public.blocks enable row level security;
create policy "read own blocks" on public.blocks for select to authenticated
  using (blocker_id = (select auth.uid()));
create policy "block as self" on public.blocks for insert to authenticated
  with check (blocker_id = (select auth.uid()));
create policy "unblock own" on public.blocks for delete to authenticated
  using (blocker_id = (select auth.uid()));

-- 4) Zmazanie účtu. Ryby a revíry, ktoré rybár založil, zostanú
-- (chytali ich aj iní), len stratia odkaz na autora.
alter table public.fish alter column named_by drop not null;
alter table public.fish drop constraint fish_named_by_fkey,
  add constraint fish_named_by_fkey foreign key (named_by)
  references public.profiles(id) on delete set null;
alter table public.waters alter column created_by drop not null;
alter table public.waters drop constraint waters_created_by_fkey,
  add constraint waters_created_by_fkey foreign key (created_by)
  references public.profiles(id) on delete set null;

-- SECURITY DEFINER je zámerný (zmazať auth.users smie len vlastník
-- databázy); funkcia maže výhradne účet volajúceho (auth.uid()).
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not signed in';
  end if;
  -- úlovky (ryby bez úlovkov zmaže trigger), potom účet; profil,
  -- lajky, komentáre, nahlásenia a blokovania sa zmažú kaskádou.
  delete from public.catches where angler_id = uid;
  delete from auth.users where id = uid;
end $$;
revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
