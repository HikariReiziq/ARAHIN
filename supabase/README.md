# Panduan Setup dan Deploy Database Supabase ARAHIN

Panduan ini disusun berurutan agar database, autentikasi, peran superadmin, wajib denah saat klaim, serta layanan AI perapi denah berjalan lancar saat pengembangan maupun deploy.

## 1. Konfigurasi Klien (`.env` Lokal)

Konfigurasi Android Studio **ARAHIN Android** (`.run/ARAHIN.run.xml`) dan perintah terminal memakai `.env` di root proyek melalui `--dart-define-from-file=.env`.
Variabel klien hanya berisi:
- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`

Jangan pernah menaruh `service_role` key, kata sandi akun, atau `GEMINI_API_KEY` di dalam `.env` klien maupun kode Dart.

## 2. Urutan Eksekusi Migrasi SQL (SQL Editor, Role `postgres`)

Jalankan berkas migrasi di **Supabase Dashboard → SQL Editor** dengan role `postgres` secara berurutan dari atas ke bawah:

1. [202612110000_campus.sql](migrations/202612110000_campus.sql): Membuat tabel `public.buildings`, `public.building_claims`, indeks unik `one_approved_claim_per_building`, serta data awal `its-tower-2`.
2. [202612110001_claim_review.sql](migrations/202612110001_claim_review.sql): Membuat skema privat `arahin_private`, tabel `arahin_private.superadmins`, RPC tinjauan klaim, dan bucket Storage `floorplan-drafts` + `floorplan-published`.
   - Jika dashboard memunculkan peringatan tabel tanpa RLS / operasi `DROP POLICY IF EXISTS`, pilih **Run and enable RLS**. Fungsi `SECURITY DEFINER` milik `postgres` tetap berjalan aman.
3. [202612110002_profile_photos.sql](migrations/202612110002_profile_photos.sql): Membuat bucket privat `profile-photos` dan kebijakan akses satu avatar PNG per akun.
4. [202612110003_indoor_plans.sql](migrations/202612110003_indoor_plans.sql): Membuat tabel `public.indoor_plans`, kebijakan baca pengunjung & tulis pemilik terverifikasi, serta trigger revisi otomatis `arahin_private.advance_plan_revision()`.
5. [202612110004_claim_draft_and_radius.sql](migrations/202612110004_claim_draft_and_radius.sql): Menambahkan tabel `public.claim_plan_drafts`, mewajibkan minimal 1 lantai denah awal melalui RPC `arahin_submit_claim_with_plan`, menampilkan pratinjau draf pada superadmin (`arahin_claim_draft`), serta otomatis menerbitkan draf ke `public.indoor_plans` saat klaim disetujui.
   - Catatan: Migrasi `0004` mengganti signature `arahin_pending_claims()` memakai `DROP FUNCTION IF EXISTS` sebelum `CREATE FUNCTION`. Ini aman dan disengaja.

## 3. Pengaturan Authentication dan Konfirmasi Email Android

1. Buka **Authentication → URL Configuration → Redirect URLs**. Tambahkan persis `id.arahin.campus://auth/confirm` lalu simpan.
2. Buka **Authentication → Email Templates → Confirm signup**. Pastikan tombol konfirmasi mengarah ke `{{ .ConfirmationURL }}` (atau `{{ .Token }}` bila memakai verifikasi kode).
3. Untuk mengirim email konfirmasi ke alamat di luar tim Supabase, aktifkan **Custom SMTP** di pengaturan Authentication.
4. Untuk akun lama yang tautan email sebelumnya sempat mengarah ke `localhost:3000`, coba masuk dengan kata sandi di aplikasi lalu tekan **Kirim ulang email konfirmasi**.

## 4. Aktivasi Superadmin (`otwkeeropa@gmail.com`)

1. Pastikan akun `otwkeeropa@gmail.com` sudah terdaftar dan emailnya terkonfirmasi di **Authentication → Users** (gunakan kata sandi baru yang kuat).
2. Jalankan [check_superadmin.sql](check_superadmin.sql) di SQL Editor untuk melihat status aktual.
3. Jika status meminta menjalankan seed, jalankan [seed_superadmin.sql](seed_superadmin.sql) dengan role `postgres`. Skrip ini memberi peran ke `otwkeeropa@gmail.com` yang terverifikasi dan mencabut peran `adminArahinMobile@gmail.com` tanpa menghapus akun Auth lain.
4. Jalankan ulang [check_superadmin.sql](check_superadmin.sql) hingga hasilnya: `'Superadmin aktif, gunakan pemulihan kata sandi jika login gagal'`.
5. Masuk di aplikasi pada **Pengaturan → Akun dan klaim gedung**. Menu **Tinjau klaim gedung** akan muncul untuk akun superadmin.

## 5. Pengujian Alur Klaim Ketika `its-tower-2` Sudah Memiliki Klaim Disetujui

Karena indeks `one_approved_claim_per_building` membatasi maksimal satu klaim `approved` per gedung, jalankan kueri baca-saja berikut terlebih dahulu di SQL Editor untuk melihat daftar klaim aktif:

```sql
select c.building_id, b.name as building_name, u.email as applicant_email,
       c.status, c.created_at, c.reviewed_at
from public.building_claims c
join public.buildings b on b.id = c.building_id
join auth.users u on u.id = c.applicant_id
order by c.building_id, c.created_at;
```

- **Opsi A (Non-destruktif, direkomendasikan):** Tambah gedung ke-2 untuk pengujian tanpa mengganggu `its-tower-2`:
  ```sql
  insert into public.buildings (id, name, latitude, longitude)
  values ('its-uji-klaim', 'Gedung Uji ARAHIN', -7.2856000, 112.7957000)
  on conflict (id) do nothing;
  ```
- **Opsi B (Reset klaim uji lama di `its-tower-2`):** Jika hasil kueri di atas membuktikan pemilik lama hanya akun uji yang tidak dipakai lagi, ubah/hapus baris uji tersebut secara eksplisit di SQL Editor sebelum mengajukan klaim baru pada `its-tower-2`.

## 6. Deploy AI Perapi Denah (Gemini Vision)

ARAHIN mendukung dua jalur aman untuk fitur **Unggah & Rapikan AI** di Studio Denah:

1. **Jalur Utama Produksi (Supabase Edge Function, direkomendasikan):**
   - Putar/buat API key Gemini baru di Google AI Studio.
   - Simpan key sebagai secret server (tidak pernah masuk APK):
     ```bash
     supabase secrets set GEMINI_API_KEY=<API_KEY_GEMINI_BARU>
     supabase functions deploy standardize-floorplan
     ```
   - Kode fungsi tersedia di [standardize-floorplan/index.ts](functions/standardize-floorplan/index.ts). Fungsi memverifikasi JWT pengguna login sebelum memanggil Gemini Vision.
2. **Jalur Cadangan Uji Lokal (Perangkat HP):**
   - Jika Edge Function belum dideploy, pengelola dapat memasukkan API key Gemini cadangan sekali melalui **Pengaturan → Studio dan perapi AI → AI Perapi Denah (Gemini)**. Key disimpan terenkripsi di Android Keystore (`flutter_secure_storage`), bukan di source code atau repositori GitHub.

## 7. Daftar Cek Cepat Jika Terjadi Galat

- `PGRST202` pada `arahin_submit_claim_with_plan` atau `arahin_claim_draft`: jalankan migrasi `0004` di SQL Editor.
- `23505` saat superadmin menyetujui klaim: gedung tersebut sudah memiliki pemilik berstatus `approved` (cek Bagian 5).
- `PGRST205` pada `indoor_plans`: jalankan migrasi `0001` lalu `0003`.
- Gambar unggahan gagal dirapikan AI: aplikasi otomatis menaruh gambar sebagai **latar trace manual** di kanvas agar pengelola tetap dapat menyusun simbol dan menerbitkan denah.
