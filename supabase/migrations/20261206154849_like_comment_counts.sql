-- Počty lajkov a komentárov: appka nemusí sťahovať všetky riadky.
-- security_invoker = platia RLS pravidlá prihláseného rybára.
create view public.catch_like_counts with (security_invoker = true) as
  select catch_id, count(*)::int as likes from public.catch_likes group by catch_id;
create view public.catch_comment_counts with (security_invoker = true) as
  select catch_id, count(*)::int as comments from public.catch_comments group by catch_id;
revoke all on public.catch_like_counts, public.catch_comment_counts from anon;
grant select on public.catch_like_counts, public.catch_comment_counts to authenticated;
