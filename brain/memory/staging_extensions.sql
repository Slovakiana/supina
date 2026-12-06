-- Staging migration; apply only after schema.sql on a non-production database.
begin;
create table if not exists supina_ai.training_runs (
 id uuid primary key default gen_random_uuid(),
 model_version text not null,
 manifest_sha256 text not null check(manifest_sha256 ~ '^[0-9a-f]{64}$'),
 status text not null default 'queued' check(status in ('queued','running','completed','failed','cancelled')),
 metrics jsonb not null default '{}',
 created_at timestamptz not null default now(),
 finished_at timestamptz,
 unique(model_version,manifest_sha256)
);
alter table supina_ai.training_runs enable row level security;
revoke all on supina_ai.training_runs from public,anon,authenticated;
grant select,insert,update,delete on supina_ai.training_runs to service_role;
-- Atomic confirmation of an already stored and verified pending observation.
-- The service must verify the image and ownership before creating that observation.
create or replace function supina_ai.confirm_observation(p_owner uuid,p_observation uuid,p_identity uuid default null)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare obs supina_ai.observations%rowtype; chosen uuid;
begin
 select * into obs from supina_ai.observations where id=p_observation and owner_id=p_owner for update;
 if not found then raise exception 'Observation unavailable'; end if;
 if obs.status='confirmed' then
   if p_identity is not null and obs.identity_id<>p_identity then raise exception 'Already confirmed'; end if;
   return obs.identity_id;
 end if;
 if obs.status<>'pending' then raise exception 'Observation not pending'; end if;
 if p_identity is null then
   insert into supina_ai.identities(owner_id,species) values(p_owner,obs.species) returning id into chosen;
 else
   select id into chosen from supina_ai.identities where id=p_identity and owner_id=p_owner and species=obs.species;
   if not found then raise exception 'Identity unavailable'; end if;
 end if;
 update supina_ai.observations set identity_id=chosen,status='confirmed' where id=p_observation and owner_id=p_owner;
 return chosen;
end;
$$;
revoke all on function supina_ai.confirm_observation(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function supina_ai.confirm_observation(uuid,uuid,uuid) to service_role;
commit;
