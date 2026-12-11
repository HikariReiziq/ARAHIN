-- Run as database administrator after the new Auth account verifies its email.
do $$
declare
  target uuid;
begin
  select id into strict target
  from auth.users
  where lower(email) = 'otwkeeropa@gmail.com' and email_confirmed_at is not null;

  insert into arahin_private.superadmins (user_id)
  values (target) on conflict do nothing;

  delete from arahin_private.superadmins s
  using auth.users u
  where s.user_id = u.id and lower(u.email) = 'adminarahinmobile@gmail.com';
exception when no_data_found then
  raise exception 'Buat dan verifikasi akun otwkeeropa@gmail.com di Supabase Auth, lalu ulangi seed.';
end $$;
