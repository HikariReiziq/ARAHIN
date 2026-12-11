-- Run in the project's SQL Editor before changing the account.
select case
  when u.id is null then 'Akun belum terdaftar'
  when u.email_confirmed_at is null then 'Menunggu verifikasi email'
  when s.user_id is null then 'Terverifikasi, jalankan seed_superadmin.sql'
  when exists (
    select 1
    from arahin_private.superadmins old_role
    join auth.users old_user on old_user.id = old_role.user_id
    where lower(old_user.email) = 'adminarahinmobile@gmail.com'
  ) then 'Akun baru aktif, jalankan seed_superadmin.sql untuk mencabut peran akun lama'
  else 'Superadmin aktif, gunakan pemulihan kata sandi jika login gagal'
end as status
from (values ('otwkeeropa@gmail.com')) as target(email)
left join auth.users u on lower(u.email)=lower(target.email)
left join arahin_private.superadmins s on s.user_id=u.id;
