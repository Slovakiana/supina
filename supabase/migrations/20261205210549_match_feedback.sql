-- Spätná väzba pre mozog: čo navrhol a čo rybár zvolil.
-- Každý riadok je označený príklad na kalibráciu prahu a učenie.
create table public.match_feedback (
  id uuid primary key default gen_random_uuid(),
  catch_id uuid references public.catches(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  model text not null check (char_length(model) <= 60),
  suggested jsonb not null default '[]'::jsonb,
  brain_said_new boolean not null,
  chosen_fish_id uuid references public.fish(id) on delete set null,
  chose_new boolean not null,
  took_ms integer,
  created_at timestamptz not null default now()
);
create index match_feedback_catch_id_idx on public.match_feedback (catch_id);
create index match_feedback_user_id_idx on public.match_feedback (user_id);
create index match_feedback_chosen_fish_id_idx on public.match_feedback (chosen_fish_id);

alter table public.match_feedback enable row level security;
create policy "insert own feedback" on public.match_feedback for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "read own feedback" on public.match_feedback for select to authenticated
  using (user_id = (select auth.uid()));
