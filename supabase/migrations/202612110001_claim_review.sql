-- Apply after the initial buildings and building_claims migration.
begin;

create schema if not exists arahin_private;
revoke all on schema arahin_private from public, anon, authenticated;
create table if not exists arahin_private.superadmins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
revoke all on arahin_private.superadmins from public, anon, authenticated;

alter table public.building_claims
  add column if not exists reviewed_at timestamptz,
  add column if not exists reviewed_by uuid references auth.users(id);

create or replace function public.arahin_is_superadmin()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists(select 1 from arahin_private.superadmins where user_id = auth.uid())
$$;

create or replace function public.arahin_managed_buildings()
returns table(building_id text) language sql stable security definer set search_path = ''
as $$
  select c.building_id from public.building_claims c where c.status = 'approved'
$$;

create or replace function public.arahin_pending_claims()
returns table(building_id text, building_name text, applicant_id uuid, applicant_email text, created_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.arahin_is_superadmin() then
    raise exception 'Akses khusus superadmin' using errcode = '42501';
  end if;
  return query select c.building_id, b.name, c.applicant_id, u.email::text, c.created_at
    from public.building_claims c join public.buildings b on b.id = c.building_id
    join auth.users u on u.id = c.applicant_id
    where c.status = 'pending' order by c.created_at;
end $$;

create or replace function public.arahin_review_claim(target_building text, applicant uuid, decision text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.arahin_is_superadmin() then
    raise exception 'Akses khusus superadmin' using errcode = '42501';
  end if;
  if decision is null or decision not in ('approved', 'rejected') then
    raise exception 'Keputusan tidak valid';
  end if;
  update public.building_claims set status = decision, reviewed_at = now(), reviewed_by = auth.uid()
    where building_id = target_building and applicant_id = applicant and status = 'pending';
  if not found then raise exception 'Pengajuan ini sudah ditinjau atau tidak tersedia'; end if;
end $$;

revoke all on function public.arahin_is_superadmin(), public.arahin_pending_claims(),
  public.arahin_review_claim(text,uuid,text), public.arahin_managed_buildings() from public, anon, authenticated;
grant execute on function public.arahin_is_superadmin(), public.arahin_pending_claims(),
  public.arahin_review_claim(text,uuid,text) to authenticated;
grant execute on function public.arahin_managed_buildings() to anon, authenticated;

-- Draft paths start with the owner's building ID. Published assets are server-written.
insert into storage.buckets (id,name,public) values
  ('floorplan-drafts','floorplan-drafts',false),
  ('floorplan-published','floorplan-published',true)
on conflict (id) do nothing;

drop policy if exists arahin_manage_floorplan_drafts on storage.objects;
create policy arahin_manage_floorplan_drafts on storage.objects for all to authenticated
using (bucket_id = 'floorplan-drafts' and exists (
  select 1 from public.building_claims c where c.applicant_id = (select auth.uid())
  and c.status = 'approved' and c.building_id = (storage.foldername(name))[1]))
with check (bucket_id = 'floorplan-drafts' and exists (
  select 1 from public.building_claims c where c.applicant_id = (select auth.uid())
  and c.status = 'approved' and c.building_id = (storage.foldername(name))[1]));

commit;
