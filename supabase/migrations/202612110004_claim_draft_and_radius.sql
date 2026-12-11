-- Apply after 202612110001_claim_review.sql and 202612110003_indoor_plans.sql.
-- Enforces submitting at least 1 indoor floor plan draft with every new building claim
-- and automatically publishes that draft to public.indoor_plans upon superadmin approval.
begin;

create table if not exists public.claim_plan_drafts (
  building_id text not null,
  applicant_id uuid not null,
  floor_number integer not null check (floor_number between -20 and 300),
  name text not null check (length(trim(name)) between 1 and 80),
  document jsonb not null check (
    jsonb_typeof(document) = 'object'
    and document ?& array['elements','preview','alignment']
    and jsonb_typeof(document->'elements') = 'array'
    and jsonb_array_length(document->'elements') <= 250
    and octet_length(document::text) <= 6000000
  ),
  created_at timestamptz not null default now(),
  primary key (building_id, applicant_id),
  foreign key (building_id, applicant_id)
    references public.building_claims(building_id, applicant_id)
    on delete cascade
);

alter table public.claim_plan_drafts enable row level security;
revoke all on public.claim_plan_drafts from public, anon, authenticated;
grant select on public.claim_plan_drafts to authenticated;

drop policy if exists "Pemohon atau superadmin melihat draf klaim" on public.claim_plan_drafts;
create policy "Pemohon atau superadmin melihat draf klaim"
  on public.claim_plan_drafts for select to authenticated
  using (
    applicant_id = (select auth.uid())
    or public.arahin_is_superadmin()
  );

-- Route new claim inserts through the atomic RPC so bare claims without a floor plan are blocked.
revoke insert on public.building_claims from authenticated;

create or replace function public.arahin_submit_claim_with_plan(
  target_building text,
  target_floor integer,
  plan_name text,
  plan_document jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu untuk mengajukan klaim' using errcode = '42501';
  end if;
  if target_building is null or length(trim(target_building)) = 0 then
    raise exception 'Gedung tujuan tidak valid';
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

  insert into public.building_claims (building_id, applicant_id, status)
  values (target_building, caller, 'pending');

  insert into public.claim_plan_drafts (
    building_id, applicant_id, floor_number, name, document
  ) values (
    target_building, caller, target_floor, trim(plan_name), plan_document
  );
end $$;

drop function if exists public.arahin_pending_claims();
create function public.arahin_pending_claims()
returns table(
  building_id text,
  building_name text,
  applicant_id uuid,
  applicant_email text,
  created_at timestamptz,
  has_draft boolean,
  draft_floor_number integer,
  draft_plan_name text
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
    c.applicant_id,
    u.email::text,
    c.created_at,
    (d.building_id is not null) as has_draft,
    d.floor_number as draft_floor_number,
    d.name as draft_plan_name
  from public.building_claims c
  join public.buildings b on b.id = c.building_id
  join auth.users u on u.id = c.applicant_id
  left join public.claim_plan_drafts d
    on d.building_id = c.building_id and d.applicant_id = c.applicant_id
  where c.status = 'pending'
  order by c.created_at;
end $$;

create or replace function public.arahin_claim_draft(
  target_building text,
  applicant uuid
)
returns table(
  floor_number integer,
  name text,
  document jsonb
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
  select d.floor_number, d.name, d.document
  from public.claim_plan_drafts d
  where d.building_id = target_building and d.applicant_id = applicant;
end $$;

create or replace function public.arahin_review_claim(
  target_building text,
  applicant uuid,
  decision text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.arahin_is_superadmin() then
    raise exception 'Akses khusus superadmin' using errcode = '42501';
  end if;
  if decision is null or decision not in ('approved', 'rejected') then
    raise exception 'Keputusan tidak valid';
  end if;

  update public.building_claims
    set status = decision, reviewed_at = now(), reviewed_by = auth.uid()
    where building_id = target_building
      and applicant_id = applicant
      and status = 'pending';

  if not found then
    raise exception 'Pengajuan ini sudah ditinjau atau tidak tersedia';
  end if;

  if decision = 'approved' then
    insert into public.indoor_plans (building_id, floor_number, name, document)
    select d.building_id, d.floor_number, d.name, d.document
    from public.claim_plan_drafts d
    where d.building_id = target_building and d.applicant_id = applicant
    on conflict (building_id, floor_number) do update
      set name = excluded.name, document = excluded.document;
  end if;
end $$;

revoke all on function
  public.arahin_submit_claim_with_plan(text, integer, text, jsonb),
  public.arahin_pending_claims(),
  public.arahin_claim_draft(text, uuid),
  public.arahin_review_claim(text, uuid, text)
from public, anon, authenticated;

grant execute on function
  public.arahin_submit_claim_with_plan(text, integer, text, jsonb),
  public.arahin_pending_claims(),
  public.arahin_claim_draft(text, uuid),
  public.arahin_review_claim(text, uuid, text)
to authenticated;

commit;
