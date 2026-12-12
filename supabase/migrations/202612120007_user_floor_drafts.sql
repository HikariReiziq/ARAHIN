-- Apply after 202612120006_profiles_and_claim_proofs.sql.
-- Enables signed-in managers to save, list, edit, and delete their own floor
-- plan drafts directly in Supabase BEFORE a building claim is submitted or
-- approved, so saved drafts appear automatically for 1-tap attachment on the
-- Claim Building screen without downloading/re-uploading PNG files.
begin;

create table if not exists public.user_floor_drafts (
  user_id uuid not null references auth.users(id) on delete cascade,
  building_id text not null check (length(trim(building_id)) between 1 and 80),
  building_name text not null default '' check (length(building_name) <= 120),
  floor_number integer not null check (floor_number between -20 and 300),
  name text not null check (length(trim(name)) between 1 and 80),
  document jsonb not null check (
    jsonb_typeof(document) = 'object'
    and document ?& array['elements','preview','alignment']
    and jsonb_typeof(document->'elements') = 'array'
    and jsonb_array_length(document->'elements') <= 250
    and octet_length(document::text) <= 6000000
  ),
  updated_at timestamptz not null default now(),
  primary key (user_id, building_id, floor_number)
);

alter table public.user_floor_drafts enable row level security;
revoke all on public.user_floor_drafts from public, anon, authenticated;
grant select, insert, update, delete on public.user_floor_drafts to authenticated;

drop policy if exists arahin_user_drafts_owner_select on public.user_floor_drafts;
create policy arahin_user_drafts_owner_select on public.user_floor_drafts
  for select to authenticated
  using (user_id = (select auth.uid()) or public.arahin_is_superadmin());

drop policy if exists arahin_user_drafts_owner_insert on public.user_floor_drafts;
create policy arahin_user_drafts_owner_insert on public.user_floor_drafts
  for insert to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists arahin_user_drafts_owner_update on public.user_floor_drafts;
create policy arahin_user_drafts_owner_update on public.user_floor_drafts
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists arahin_user_drafts_owner_delete on public.user_floor_drafts;
create policy arahin_user_drafts_owner_delete on public.user_floor_drafts
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- Allow authenticated users to store personal pre-claim draft assets under users/<uid>/...
drop policy if exists arahin_user_floorplan_draft_files on storage.objects;
create policy arahin_user_floorplan_draft_files on storage.objects
  for all to authenticated
  using (
    bucket_id = 'floorplan-drafts'
    and (storage.foldername(name))[1] = 'users'
    and (storage.foldername(name))[2] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'floorplan-drafts'
    and (storage.foldername(name))[1] = 'users'
    and (storage.foldername(name))[2] = (select auth.uid())::text
  );

commit;
