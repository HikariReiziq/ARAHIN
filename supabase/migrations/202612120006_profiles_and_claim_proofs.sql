-- Apply after 202612110005_campus_buildings.sql.
-- Adds:
--   1. Private user verification profiles (public.user_profiles) with strict owner-only RLS
--   2. Building category, address, and custom footprint metadata + owner update RPC
--   3. Strong ownership proof metadata on public.building_claims + private bucket `claim-proofs`
--   4. Superadmin read access & owner delete access on `profile-photos`
--   5. Complete CRUD grants/RPCs: DELETE on public.indoor_plans, cancel pending claim,
--      list my claims, superadmin full review dossier, and permanent self-account deletion.
begin;

-- 1. Private user verification profiles (strict RLS: owner only; superadmin reads via RPC)
create table if not exists public.user_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '' check (length(full_name) <= 120),
  home_address text not null default '' check (length(home_address) <= 400),
  phone_number text not null default '' check (length(phone_number) <= 24),
  ktp_number text not null default '' check (ktp_number = '' or ktp_number ~ '^[0-9]{16}$'),
  social_media text not null default '' check (length(social_media) <= 160),
  birth_place text not null default '' check (length(birth_place) <= 80),
  birth_date date,
  updated_at timestamptz not null default now()
);

alter table public.user_profiles enable row level security;
revoke all on public.user_profiles from public, anon, authenticated;
grant select, insert, update, delete on public.user_profiles to authenticated;

drop policy if exists arahin_profile_owner_select on public.user_profiles;
create policy arahin_profile_owner_select on public.user_profiles
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists arahin_profile_owner_insert on public.user_profiles;
create policy arahin_profile_owner_insert on public.user_profiles
  for insert to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists arahin_profile_owner_update on public.user_profiles;
create policy arahin_profile_owner_update on public.user_profiles
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists arahin_profile_owner_delete on public.user_profiles;
create policy arahin_profile_owner_delete on public.user_profiles
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- 2. Universal buildings metadata (houses, boarding houses, offices, campus, public)
alter table public.buildings
  add column if not exists category text not null default 'campus',
  add column if not exists address text not null default '',
  add column if not exists footprint_json jsonb;

-- Replace register RPC with optional universal parameters (backward compatible).
drop function if exists public.arahin_register_building_for_claim(text, text, double precision, double precision);
create or replace function public.arahin_register_building_for_claim(
  target_id text,
  target_name text,
  target_lat double precision,
  target_lon double precision,
  target_category text default 'campus',
  target_address text default '',
  target_footprint jsonb default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  clean_id text := lower(trim(coalesce(target_id, '')));
  clean_name text := trim(coalesce(target_name, ''));
  clean_cat text := lower(trim(coalesce(target_category, 'campus')));
  clean_addr text := trim(coalesce(target_address, ''));
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu untuk mendaftarkan bangunan' using errcode = '42501';
  end if;
  if clean_id !~ '^[a-z0-9][a-z0-9-]{2,63}$' then
    raise exception 'ID bangunan tidak valid';
  end if;
  if length(clean_name) not between 2 and 120 then
    raise exception 'Nama bangunan harus 2 sampai 120 karakter';
  end if;
  if target_lat is null or target_lat not between -90 and 90
     or target_lon is null or target_lon not between -180 and 180 then
    raise exception 'Koordinat bangunan tidak valid';
  end if;
  if clean_cat not in ('house', 'boarding', 'campus', 'office', 'public') then
    clean_cat := 'public';
  end if;

  insert into public.buildings (id, name, latitude, longitude, category, address, footprint_json)
  values (clean_id, clean_name, target_lat, target_lon, clean_cat, clean_addr, target_footprint)
  on conflict (id) do nothing;
end $$;

-- Owner update RPC for managed buildings (approved owner or sole pending applicant)
create or replace function public.arahin_update_building_info(
  target_id text,
  target_name text,
  target_category text default 'public',
  target_address text default '',
  target_lat double precision default null,
  target_lon double precision default null,
  target_footprint jsonb default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  clean_name text := trim(coalesce(target_name, ''));
  clean_cat text := lower(trim(coalesce(target_category, 'public')));
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.building_claims c
    where c.building_id = target_id
      and c.applicant_id = caller
      and c.status in ('approved', 'pending')
  ) then
    raise exception 'Anda tidak memiliki hak mengubah info bangunan ini' using errcode = '42501';
  end if;
  if length(clean_name) not between 2 and 120 then
    raise exception 'Nama bangunan harus 2 sampai 120 karakter';
  end if;
  if clean_cat not in ('house', 'boarding', 'campus', 'office', 'public') then
    clean_cat := 'public';
  end if;

  update public.buildings
  set
    name = clean_name,
    category = clean_cat,
    address = coalesce(trim(target_address), address),
    latitude = coalesce(target_lat, latitude),
    longitude = coalesce(target_lon, longitude),
    footprint_json = coalesce(target_footprint, footprint_json)
  where id = target_id;
end $$;

-- 3. Strong ownership proof fields on building_claims + private bucket `claim-proofs`
alter table public.building_claims
  add column if not exists proof_type text not null default '',
  add column if not exists proof_note text not null default '',
  add column if not exists proof_storage_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'claim-proofs',
  'claim-proofs',
  false,
  3145728,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists arahin_claim_proof_read on storage.objects;
create policy arahin_claim_proof_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'claim-proofs'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or public.arahin_is_superadmin()
    )
  );

drop policy if exists arahin_claim_proof_insert on storage.objects;
create policy arahin_claim_proof_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'claim-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists arahin_claim_proof_update on storage.objects;
create policy arahin_claim_proof_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'claim-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'claim-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists arahin_claim_proof_delete on storage.objects;
create policy arahin_claim_proof_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'claim-proofs'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- 4. Update `profile-photos` policies: superadmin can inspect applicant avatar + owner can delete
drop policy if exists arahin_read_avatar on storage.objects;
create policy arahin_read_avatar on storage.objects
  for select to authenticated
  using (
    bucket_id = 'profile-photos'
    and (
      name = (select auth.uid())::text || '/avatar.png'
      or public.arahin_is_superadmin()
    )
  );

drop policy if exists arahin_delete_avatar on storage.objects;
create policy arahin_delete_avatar on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'profile-photos'
    and name = (select auth.uid())::text || '/avatar.png'
  );

-- 5. Enable DELETE on public.indoor_plans (enforced by existing indoor_owner_write RLS)
grant delete on public.indoor_plans to authenticated;

-- 6. Atomic claim submission with profile check + strong proof + initial floor plan
create or replace function public.arahin_submit_claim_with_proof(
  target_building text,
  target_floor integer,
  plan_name text,
  plan_document jsonb,
  p_proof_type text,
  p_proof_note text,
  p_proof_storage_path text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  prof record;
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu untuk mengajukan klaim' using errcode = '42501';
  end if;
  select * into prof from public.user_profiles where user_id = caller;
  if not found
     or length(trim(coalesce(prof.full_name, ''))) < 2
     or length(trim(coalesce(prof.home_address, ''))) < 5
     or length(trim(coalesce(prof.phone_number, ''))) < 8
     or coalesce(prof.ktp_number, '') !~ '^[0-9]{16}$'
     or length(trim(coalesce(prof.birth_place, ''))) < 2
     or prof.birth_date is null then
    raise exception 'Lengkapi profil verifikasi akun terlebih dahulu';
  end if;
  if length(trim(coalesce(p_proof_type, ''))) < 2
     or length(trim(coalesce(p_proof_storage_path, ''))) < 5 then
    raise exception 'Lampirkan foto bukti kuat kepemilikan atau pengelolaan';
  end if;
  if p_proof_storage_path not like (caller::text || '/%') then
    raise exception 'Path bukti kepemilikan tidak valid' using errcode = '42501';
  end if;
  if plan_name is null or length(trim(plan_name)) not between 1 and 80 then
    raise exception 'Nama denah harus 1 sampai 80 karakter';
  end if;
  if plan_document is null
     or jsonb_typeof(plan_document) <> 'object'
     or not (plan_document ?& array['elements','preview','alignment'])
     or jsonb_typeof(plan_document->'elements') <> 'array'
     or jsonb_array_length(plan_document->'elements') > 250
     or octet_length(plan_document::text) > 6000000 then
    raise exception 'Dokumen denah awal tidak valid atau terlalu besar';
  end if;

  insert into public.building_claims (
    building_id, applicant_id, status, proof_type, proof_note, proof_storage_path
  ) values (
    target_building,
    caller,
    'pending',
    trim(p_proof_type),
    trim(coalesce(p_proof_note, '')),
    trim(p_proof_storage_path)
  );

  insert into public.claim_plan_drafts (
    building_id, applicant_id, floor_number, name, document
  ) values (
    target_building, caller, target_floor, trim(plan_name), plan_document
  );
end $$;

-- 7. List all claims submitted by the current authenticated manager
create or replace function public.arahin_my_claims()
returns table(
  building_id text,
  building_name text,
  category text,
  address text,
  latitude double precision,
  longitude double precision,
  footprint_json jsonb,
  status text,
  proof_type text,
  proof_note text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu' using errcode = '42501';
  end if;
  return query
  select
    c.building_id,
    b.name,
    b.category,
    b.address,
    b.latitude,
    b.longitude,
    b.footprint_json,
    c.status,
    c.proof_type,
    c.proof_note,
    c.created_at
  from public.building_claims c
  join public.buildings b on b.id = c.building_id
  where c.applicant_id = caller
  order by c.created_at desc;
end $$;

-- 8. Cancel own pending or rejected claim (CRUD Delete for claims)
create or replace function public.arahin_cancel_my_claim(target_building text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu' using errcode = '42501';
  end if;
  delete from public.building_claims
  where building_id = target_building
    and applicant_id = caller
    and status in ('pending', 'rejected');
  if not found then
    raise exception 'Pengajuan tidak ditemukan atau sudah disetujui';
  end if;
end $$;

-- 9. Superadmin pending list + full applicant dossier (profile, avatar, proof, footprint, draft)
drop function if exists public.arahin_pending_claims();
create function public.arahin_pending_claims()
returns table(
  building_id text,
  building_name text,
  building_category text,
  applicant_id uuid,
  applicant_email text,
  applicant_name text,
  proof_type text,
  has_proof boolean,
  has_draft boolean,
  draft_floor_number integer,
  draft_plan_name text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.arahin_is_superadmin() then
    raise exception 'Akses khusus superadmin' using errcode = '42501';
  end if;
  return query
  select
    c.building_id,
    b.name,
    b.category,
    c.applicant_id,
    u.email::text,
    coalesce(nullif(trim(p.full_name), ''), u.email::text) as applicant_name,
    c.proof_type,
    (c.proof_storage_path is not null and length(trim(c.proof_storage_path)) > 0) as has_proof,
    (d.building_id is not null) as has_draft,
    d.floor_number as draft_floor_number,
    d.name as draft_plan_name,
    c.created_at
  from public.building_claims c
  join public.buildings b on b.id = c.building_id
  join auth.users u on u.id = c.applicant_id
  left join public.user_profiles p on p.user_id = c.applicant_id
  left join public.claim_plan_drafts d
    on d.building_id = c.building_id and d.applicant_id = c.applicant_id
  where c.status = 'pending'
  order by c.created_at;
end $$;

create or replace function public.arahin_claim_review_detail(
  target_building text,
  applicant uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result jsonb;
begin
  if not public.arahin_is_superadmin() then
    raise exception 'Akses khusus superadmin' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'building_id', c.building_id,
    'building_name', b.name,
    'building_category', b.category,
    'building_address', b.address,
    'latitude', b.latitude,
    'longitude', b.longitude,
    'footprint_json', b.footprint_json,
    'status', c.status,
    'created_at', c.created_at,
    'proof_type', c.proof_type,
    'proof_note', c.proof_note,
    'proof_storage_path', c.proof_storage_path,
    'applicant_id', c.applicant_id,
    'applicant_email', u.email::text,
    'profile', case when p.user_id is null then null else jsonb_build_object(
      'full_name', p.full_name,
      'home_address', p.home_address,
      'phone_number', p.phone_number,
      'ktp_number', p.ktp_number,
      'social_media', p.social_media,
      'birth_place', p.birth_place,
      'birth_date', p.birth_date
    ) end,
    'draft', case when d.building_id is null then null else jsonb_build_object(
      'floor_number', d.floor_number,
      'name', d.name,
      'document', d.document
    ) end
  ) into result
  from public.building_claims c
  join public.buildings b on b.id = c.building_id
  join auth.users u on u.id = c.applicant_id
  left join public.user_profiles p on p.user_id = c.applicant_id
  left join public.claim_plan_drafts d
    on d.building_id = c.building_id and d.applicant_id = c.applicant_id
  where c.building_id = target_building and c.applicant_id = applicant;

  return result;
end $$;

-- 10. Permanent self-account deletion (removes auth user + cascaded profile & claims)
create or replace function public.arahin_delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu' using errcode = '42501';
  end if;
  if public.arahin_is_superadmin() then
    raise exception 'Akun superadmin tidak dapat dihapus dari aplikasi';
  end if;
  delete from public.user_profiles where user_id = caller;
  delete from public.building_claims where applicant_id = caller;
  delete from auth.users where id = caller;
end $$;

revoke all on function
  public.arahin_register_building_for_claim(text, text, double precision, double precision, text, text, jsonb),
  public.arahin_update_building_info(text, text, text, text, double precision, double precision, jsonb),
  public.arahin_submit_claim_with_proof(text, integer, text, jsonb, text, text, text),
  public.arahin_my_claims(),
  public.arahin_cancel_my_claim(text),
  public.arahin_pending_claims(),
  public.arahin_claim_review_detail(text, uuid),
  public.arahin_delete_my_account()
from public, anon, authenticated;

grant execute on function
  public.arahin_register_building_for_claim(text, text, double precision, double precision, text, text, jsonb),
  public.arahin_update_building_info(text, text, text, text, double precision, double precision, jsonb),
  public.arahin_submit_claim_with_proof(text, integer, text, jsonb, text, text, text),
  public.arahin_my_claims(),
  public.arahin_cancel_my_claim(text),
  public.arahin_pending_claims(),
  public.arahin_claim_review_detail(text, uuid),
  public.arahin_delete_my_account()
to authenticated;

commit;
