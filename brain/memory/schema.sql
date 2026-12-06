-- Experimental memory schema, intentionally NOT applied to production.
-- Run only after reviewing existing Supabase schema and access requirements.
begin;
create schema if not exists supina_ai;
revoke all on schema supina_ai from public, anon, authenticated;
grant usage on schema supina_ai to service_role;
create table if not exists supina_ai.identities (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 species text not null check(length(species) between 1 and 80),
 created_at timestamptz not null default now(),
 unique(id, owner_id)
);
create table if not exists supina_ai.observations (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 identity_id uuid,
 storage_key text not null,
 sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$'),
 species text not null,
 anatomical_side text not null check(anatomical_side in ('left','right','unknown')),
 status text not null default 'pending' check(status in ('pending','confirmed','rejected')),
 training_consent boolean not null default false,
 created_at timestamptz not null default now(),
 unique(id,owner_id),
 unique(owner_id,sha256),
 foreign key(identity_id,owner_id) references supina_ai.identities(id,owner_id),
 check(status <> 'confirmed' or identity_id is not null)
);
create table if not exists supina_ai.fingerprints (
 observation_id uuid not null,
 owner_id uuid not null,
 algorithm_version text not null,
 variant integer not null check(variant>=0),
 descriptor_storage_key text not null,
 point_count integer not null check(point_count>=0),
 created_at timestamptz not null default now(),
 primary key(observation_id,algorithm_version,variant),
 foreign key(observation_id,owner_id) references supina_ai.observations(id,owner_id) on delete cascade
);
create table if not exists supina_ai.feedback (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null,
 observation_id uuid not null,
 candidate_id uuid,
 model_version text not null,
 score double precision,
 verdict text not null check(verdict in ('confirmed','rejected','uncertain')),
 created_at timestamptz not null default now(),
 foreign key(observation_id,owner_id) references supina_ai.observations(id,owner_id) on delete cascade,
 foreign key(candidate_id,owner_id) references supina_ai.identities(id,owner_id) on delete cascade
);
create table if not exists supina_ai.model_registry (
 version text primary key,
 algorithm text not null,
 artifact_key text not null,
 metrics jsonb not null default '{}',
 status text not null default 'candidate' check(status in ('candidate','validated','active','retired')),
 created_at timestamptz not null default now()
);
create unique index if not exists one_active_model on supina_ai.model_registry ((status)) where status='active';
create index if not exists memory_owner_identity on supina_ai.observations(owner_id,identity_id);
create index if not exists memory_training on supina_ai.observations(owner_id,status,training_consent);
alter table supina_ai.identities enable row level security;
alter table supina_ai.observations enable row level security;
alter table supina_ai.fingerprints enable row level security;
alter table supina_ai.feedback enable row level security;
alter table supina_ai.model_registry enable row level security;
-- No direct client policies: only trusted API service may access memory.
revoke all on all tables in schema supina_ai from public, anon, authenticated;
grant select,insert,update,delete on all tables in schema supina_ai to service_role;
commit;
