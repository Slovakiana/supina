-- Upozornenia v appke: niekto chytil tvoju rybu, komentár, lajk.
-- Zapisujú ich len triggery (security definer); rybár ich číta a označí ako prečítané.

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('recatch', 'comment', 'like')),
  actor_id uuid not null references public.profiles(id) on delete cascade,
  catch_id uuid not null references public.catches(id) on delete cascade,
  fish_id uuid not null references public.fish(id) on delete cascade,
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index notifications_user on public.notifications (user_id, created_at desc);
create index notifications_actor on public.notifications (actor_id);
create index notifications_catch on public.notifications (catch_id);
create index notifications_fish on public.notifications (fish_id);
-- Opakovaný lajk (odlajkovať a znova) nepošle druhé upozornenie.
create unique index notifications_like_once
  on public.notifications (user_id, actor_id, catch_id) where kind = 'like';

alter table public.notifications enable row level security;

create policy "read own notifications" on public.notifications
  for select to authenticated using (user_id = (select auth.uid()));
create policy "mark own notifications" on public.notifications
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "delete own notifications" on public.notifications
  for delete to authenticated using (user_id = (select auth.uid()));

revoke insert, update on public.notifications from anon, authenticated;
grant update (read_at) on public.notifications to authenticated;

-- Pošle upozornenie, ak to nie je ten istý rybár a príjemca ho neblokuje.
create or replace function public.notify(
  p_user uuid, p_kind text, p_actor uuid, p_catch uuid, p_fish uuid
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_user is null or p_user = p_actor then return; end if;
  if exists (select 1 from public.blocks b
             where b.blocker_id = p_user and b.blocked_id = p_actor) then
    return;
  end if;
  insert into public.notifications (user_id, kind, actor_id, catch_id, fish_id)
  values (p_user, p_kind, p_actor, p_catch, p_fish)
  on conflict do nothing;
end $$;

-- Nový úlovok: všetci, čo rybu chytili predtým, a ten, kto ju pomenoval.
create or replace function public.notify_recatch()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r uuid;
begin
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

create or replace function public.notify_comment()
returns trigger language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  select angler_id, fish_id into c from public.catches where id = new.catch_id;
  perform public.notify(c.angler_id, 'comment', new.author_id, new.catch_id, c.fish_id);
  return new;
end $$;

create or replace function public.notify_like()
returns trigger language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  select angler_id, fish_id into c from public.catches where id = new.catch_id;
  perform public.notify(c.angler_id, 'like', new.user_id, new.catch_id, c.fish_id);
  return new;
end $$;

create trigger catches_notify after insert on public.catches
  for each row execute function public.notify_recatch();
create trigger catch_comments_notify after insert on public.catch_comments
  for each row execute function public.notify_comment();
create trigger catch_likes_notify after insert on public.catch_likes
  for each row execute function public.notify_like();

revoke execute on function public.notify(uuid, text, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.notify_recatch() from public, anon, authenticated;
revoke execute on function public.notify_comment() from public, anon, authenticated;
revoke execute on function public.notify_like() from public, anon, authenticated;
