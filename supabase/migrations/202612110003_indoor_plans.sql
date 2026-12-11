begin;
create table if not exists public.indoor_plans (
  building_id text not null references public.buildings(id) on delete cascade,
  floor_number integer not null check (floor_number between -20 and 300),
  name text not null check (length(trim(name)) between 1 and 80),
  document jsonb not null check (jsonb_typeof(document) = 'object'
    and document ?& array['elements','preview','alignment']
    and jsonb_typeof(document->'elements') = 'array'
    and jsonb_array_length(document->'elements') <= 250
    and octet_length(document::text) <= 6000000),
  revision uuid not null default gen_random_uuid(),
  primary key (building_id, floor_number)
);
alter table public.indoor_plans enable row level security;
revoke all on public.indoor_plans from public, anon, authenticated;
grant select on public.indoor_plans to anon, authenticated;
grant insert, update(name,document,revision) on public.indoor_plans to authenticated;
drop policy if exists indoor_read on public.indoor_plans;
create policy indoor_read on public.indoor_plans for select using(true);
drop policy if exists indoor_owner_write on public.indoor_plans;
create policy indoor_owner_write on public.indoor_plans for all to authenticated
using (exists(select 1 from public.building_claims c where c.building_id=indoor_plans.building_id and c.applicant_id=(select auth.uid()) and c.status='approved'))
with check (exists(select 1 from public.building_claims c where c.building_id=indoor_plans.building_id and c.applicant_id=(select auth.uid()) and c.status='approved'));
create or replace function arahin_private.advance_plan_revision() returns trigger
language plpgsql set search_path='' as $$
begin new.revision = gen_random_uuid(); return new; end $$;
drop trigger if exists indoor_plan_revision on public.indoor_plans;
create trigger indoor_plan_revision before update on public.indoor_plans
for each row execute function arahin_private.advance_plan_revision();
commit;
