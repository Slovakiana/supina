-- Private research-only buckets. No change to existing application buckets.
insert into storage.buckets (id,name,public,file_size_limit)
values ('brain-models','brain-models',false,52428800),
       ('brain-training','brain-training',false,15728640);
-- Explicit deny for app client roles, even if future permissive policies are added.
create policy "brain private buckets deny application clients"
on storage.objects as restrictive for all to anon, authenticated
using (bucket_id not in ('brain-models','brain-training'))
with check (bucket_id not in ('brain-models','brain-training'));
create schema brain_private;
revoke all on schema brain_private from public, anon, authenticated;
create table brain_private.model_archives (
  archive_sha256 text primary key check (archive_sha256 ~ '^[0-9a-f]{64}$'),
  model_name text not null,
  source_run bigint not null check (source_run > 0),
  code_commit text not null check (code_commit ~ '^[0-9a-f]{40}$'),
  archive_bytes bigint not null check (archive_bytes > 0),
  members_sha256 jsonb not null check (jsonb_typeof(members_sha256) = 'object'),
  dataset_source text not null,
  license_as_reported text not null,
  storage_status text not null default 'pending_upload' check (storage_status in ('pending_upload','uploaded_unverified','verified')),
  storage_path text,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  check (storage_status <> 'verified' or (storage_path is not null and verified_at is not null))
);
alter table brain_private.model_archives enable row level security;
revoke all on brain_private.model_archives from public, anon, authenticated;
-- Register provenance only. No weights, credentials, personal photos or activation.
