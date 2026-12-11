begin;
create table if not exists public.buildings (
  id text primary key, name text not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180)
);
create table if not exists public.building_claims (
  building_id text not null references public.buildings(id),
  applicant_id uuid not null default auth.uid() references auth.users(id),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  primary key (building_id, applicant_id)
);
create unique index if not exists one_approved_claim_per_building on public.building_claims(building_id) where status='approved';
alter table public.buildings enable row level security;
alter table public.building_claims enable row level security;
revoke all on public.buildings, public.building_claims from public, anon, authenticated;
grant select on public.buildings to anon, authenticated;
grant select, insert(building_id) on public.building_claims to authenticated;
drop policy if exists "Katalog gedung dapat dibaca" on public.buildings;
create policy "Katalog gedung dapat dibaca" on public.buildings for select to anon, authenticated using (true);
drop policy if exists "Pemohon melihat klaim sendiri" on public.building_claims;
create policy "Pemohon melihat klaim sendiri" on public.building_claims for select to authenticated using (applicant_id=(select auth.uid()));
drop policy if exists "Pemohon mengajukan klaim sendiri" on public.building_claims;
create policy "Pemohon mengajukan klaim sendiri" on public.building_claims for insert to authenticated
with check (applicant_id=(select auth.uid()) and status='pending');
insert into public.buildings values ('its-tower-2','Tower 2 ITS',-7.2852456,112.7953424) on conflict(id) do nothing;
commit;
