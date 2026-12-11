-- Apply after 202612110004_claim_draft_and_radius.sql.
-- Seeds nearby ITS campus buildings (verified OpenStreetMap coordinates) so
-- building managers can view and claim other campus buildings on the map,
-- plus a safe RPC to register newly discovered buildings before claiming.
begin;

insert into public.buildings (id, name, latitude, longitude) values
  ('its-tower-2', 'Tower 2 ITS', -7.2852456, 112.7953424),
  ('its-mipa-tower', 'MIPA Tower ITS', -7.2850531, 112.7941012),
  ('its-matematika', 'Departemen Matematika ITS', -7.2848857, 112.7949936),
  ('its-fisika', 'Departemen Fisika ITS', -7.2845627, 112.7948625),
  ('its-statistika', 'Departemen Statistika ITS', -7.2854211, 112.7941195),
  ('its-kimia', 'Departemen Kimia ITS', -7.2840442, 112.7952457),
  ('its-biologi-fmipa', 'Biologi FMIPA ITS', -7.2856993, 112.7943141),
  ('its-teater-a', 'Gedung Teater A ITS', -7.2834098, 112.7950775),
  ('its-theater-b', 'Theater B ITS', -7.2842467, 112.7950735),
  ('its-theater-c', 'Theater C ITS', -7.2846113, 112.795325),
  ('its-elektro', 'Teknik Elektro ITS', -7.2849264, 112.7960776),
  ('its-komputer', 'Teknik Komputer ITS', -7.2845437, 112.7965505),
  ('its-teknik-fisika', 'Teknik Fisika ITS', -7.284261, 112.7956066),
  ('its-sistem-informasi', 'Sistem Informasi ITS', -7.2824206, 112.794766),
  ('its-perpustakaan', 'Perpustakaan Pusat ITS', -7.2816421, 112.7954909),
  ('its-rektorat', 'Rektorat ITS', -7.2814435, 112.7945823),
  ('its-kantin-pusat', 'Kantin Pusat ITS', -7.2838303, 112.7941179),
  ('its-masjid-manarul-ilmi', 'Masjid Manarul Ilmi ITS', -7.2823058, 112.7929938),
  ('its-scc', 'Student Community Center (SCC) ITS', -7.2834464, 112.7935925)
on conflict (id) do nothing;

create or replace function public.arahin_register_building_for_claim(
  target_id text,
  target_name text,
  target_lat double precision,
  target_lon double precision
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
begin
  if caller is null then
    raise exception 'Masuk terlebih dahulu untuk mendaftarkan gedung' using errcode = '42501';
  end if;
  if clean_id !~ '^[a-z0-9][a-z0-9-]{2,63}$' then
    raise exception 'ID gedung tidak valid';
  end if;
  if length(clean_name) not between 2 and 120 then
    raise exception 'Nama gedung harus 2 sampai 120 karakter';
  end if;
  if target_lat is null or target_lat not between -90 and 90
     or target_lon is null or target_lon not between -180 and 180 then
    raise exception 'Koordinat gedung tidak valid';
  end if;

  insert into public.buildings (id, name, latitude, longitude)
  values (clean_id, clean_name, target_lat, target_lon)
  on conflict (id) do nothing;
end $$;

revoke all on function public.arahin_register_building_for_claim(text, text, double precision, double precision)
from public, anon, authenticated;

grant execute on function public.arahin_register_building_for_claim(text, text, double precision, double precision)
to authenticated;

commit;
