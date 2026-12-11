begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-photos', 'profile-photos', false, 524288, array['image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists arahin_read_avatar on storage.objects;
create policy arahin_read_avatar on storage.objects for select to authenticated
using (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '/avatar.png');

drop policy if exists arahin_add_avatar on storage.objects;
create policy arahin_add_avatar on storage.objects for insert to authenticated
with check (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '/avatar.png');

drop policy if exists arahin_replace_avatar on storage.objects;
create policy arahin_replace_avatar on storage.objects for update to authenticated
using (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '/avatar.png')
with check (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '/avatar.png');

commit;
