-- Pravidlá revíru: číslo revíru (pre sumár), horná lovná miera kapra, poznámka.
alter table public.waters
  add column code text check (code is null or char_length(code) between 1 and 20),
  add column carp_max_cm smallint check (carp_max_cm is null or carp_max_cm between 30 and 150),
  add column rules_note text check (rules_note is null or char_length(rules_note) <= 500);
