# Panduan Setup dan Deploy Database Supabase ARAHIN

Panduan ini disusun berurutan agar database, autentikasi, peran superadmin, wajib denah saat klaim, serta layanan AI perapi denah berjalan lancar saat pengembangan maupun deploy.

## 1. Konfigurasi Klien (`.env` Lokal)

Konfigurasi Android Studio **ARAHIN Android** (`.run/ARAHIN.run.xml`) dan perintah terminal memakai `.env` di root proyek melalui `--dart-define-from-file=.env` (sudah masuk `.gitignore`, tidak pernah masuk Git).
Variabel `.env` lokal:
- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `GEMINI_API_KEYS` *(opsional khusus uji R&D lokal sebelum Edge Function aktif: daftar key dipisah koma, mendukung format Vertex AI Express `AQ.` maupun AI Studio `AIza`)*

Jangan pernah menaruh `service_role` key, kata sandi akun, atau API key ke dalam kode Dart/TypeScript maupun commit GitHub.

## 2. Urutan Eksekusi Migrasi SQL (SQL Editor, Role `postgres`)

Jalankan berkas migrasi di **Supabase Dashboard -> SQL Editor** dengan role `postgres` secara berurutan dari atas ke bawah:

1. [202612110000_campus.sql](migrations/202612110000_campus.sql): Membuat tabel `public.buildings`, `public.building_claims`, indeks unik `one_approved_claim_per_building`, serta data awal `its-tower-2`.
2. [202612110001_claim_review.sql](migrations/202612110001_claim_review.sql): Membuat skema privat `arahin_private`, tabel `arahin_private.superadmins`, RPC tinjauan klaim, dan bucket Storage `floorplan-drafts` + `floorplan-published`.
   - Jika dashboard memunculkan peringatan tabel tanpa RLS / operasi `DROP POLICY IF EXISTS`, pilih **Run and enable RLS**. Fungsi `SECURITY DEFINER` milik `postgres` tetap berjalan aman.
3. [202612110002_profile_photos.sql](migrations/202612110002_profile_photos.sql): Membuat bucket privat `profile-photos` dan kebijakan akses satu avatar PNG per akun.
4. [202612110003_indoor_plans.sql](migrations/202612110003_indoor_plans.sql): Membuat tabel `public.indoor_plans`, kebijakan baca pengunjung & tulis pemilik terverifikasi, serta trigger revisi otomatis `arahin_private.advance_plan_revision()`.
5. [202612110004_claim_draft_and_radius.sql](migrations/202612110004_claim_draft_and_radius.sql): Menambahkan tabel `public.claim_plan_drafts`, mewajibkan minimal 1 lantai denah awal melalui RPC `arahin_submit_claim_with_plan`, menampilkan pratinjau draf pada superadmin (`arahin_claim_draft`), serta otomatis menerbitkan draf ke `public.indoor_plans` saat klaim disetujui.
   - Catatan: Migrasi `0004` mengganti signature `arahin_pending_claims()` memakai `DROP FUNCTION IF EXISTS` sebelum `CREATE FUNCTION`. Ini aman dan disengaja.
6. [202612110005_campus_buildings.sql](migrations/202612110005_campus_buildings.sql): Menambahkan 18 gedung kampus ITS sekitar Tower 2 (MIPA Tower, Matematika, Fisika, Statistika, Kimia, Biologi FMIPA, Theater A/B/C, Teknik Elektro, Teknik Komputer, Teknik Fisika, Sistem Informasi, Perpustakaan, Rektorat, Kantin Pusat, Masjid Manarul Ilmi, SCC) ke `public.buildings` + RPC `arahin_register_building_for_claim` untuk klaim gedung baru dari peta OSM.
7. [202612120006_profiles_and_claim_proofs.sql](migrations/202612120006_profiles_and_claim_proofs.sql): Menambahkan tabel profil verifikasi privat `public.user_profiles` (RLS ketat pemilik saja), kategori & kotak footprint pada `public.buildings`, kolom & bucket privat bukti kuat kepemilikan `claim-proofs`, akses baca avatar pemohon bagi superadmin + hak hapus foto profil bagi pemilik, hak `DELETE` pada `public.indoor_plans`, serta RPC CRUD lengkap (`arahin_submit_claim_with_proof`, `arahin_my_claims`, `arahin_update_building_info`, `arahin_cancel_my_claim`, `arahin_claim_review_detail`, `arahin_delete_my_account`).
8. [202612120007_user_floor_drafts.sql](migrations/202612120007_user_floor_drafts.sql): Menambahkan tabel `public.user_floor_drafts` (RLS pemilik akun) agar pengelola dapat menyimpan, mengedit, dan menghapus draf denah di database Supabase **sebelum** klaim bangunan diajukan/disetujui, sehingga draf otomatis siap dipilih 1-ketuk di halaman `Ajukan klaim bangunan` tanpa unduh/unggah PNG.
9. [202612120008_fix_indoor_plans_publish.sql](migrations/202612120008_fix_indoor_plans_publish.sql): Mengamankan fungsi trigger `arahin_private.advance_plan_revision()` dengan `SECURITY DEFINER` dan `pg_catalog.gen_random_uuid()` agar pembaruan lantai terbit oleh pengelola terverifikasi berjalan mulus tanpa error izin skema privat.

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

## 6. Deploy AI Perapi & Rekomendasi Denah (Multi-Key Anti Rate Limit)

Pengguna aplikasi **tidak pernah diminta memasukkan API key**. Seluruh permintaan AI mendukung rotasi multi-key anti rate limit (**RPM, TPM, RPD**) dan auto-deteksi endpoint (`AQ.` -> Vertex AI Express Mode `aiplatform.googleapis.com`; `AIza` -> Gemini Developer API `generativelanguage.googleapis.com`).

### Peran Supabase Edge Function vs `.env` Lokal

- **Supabase Edge Function (`GEMINI_API_KEYS` di Secrets) = Jalur UTAMA (Produksi).** Key aman di server Supabase, tidak pernah tertanam di dalam APK yang dibagikan ke orang lain, dan bisa diganti tanpa build ulang APK.
- **File `.env` lokal = Jalur CADANGAN khusus pengembangan (R&D) di perangkat Anda.** Selama Edge Function belum dideploy, aplikasi otomatis jatuh ke `.env` lokal agar fitur AI tetap berjalan saat pengujian. Menjelang rilis publik, hapus `GEMINI_API_KEYS` dari `.env` klien.

### Cara Menyetel Secret `GEMINI_API_KEYS` di Supabase (Produksi, Direkomendasikan)

#### Opsi 1: Lewat Website Supabase Dashboard (Tanpa CLI)
1. Buka proyek Anda di **Supabase Dashboard**.
2. Masuk ke menu **Edge Functions -> Secrets**.
3. Klik **Add new secret**:
   - **Name:** `GEMINI_API_KEYS`
   - **Value:** `<KEY_UTAMA>,<KEY_CADANGAN>` *(pisahkan dengan koma tanpa spasi dan tanpa menekan Enter di tengah key)*
4. Klik **Save**. Opsional: Anda juga dapat menyetel `GEMINI_FLOORPLAN_MODELS` (default: `gemini-2.5-flash,gemini-2.5-flash-lite`), `GEMINI_MAX_RPM_PER_KEY` (default: `10`), `GEMINI_MAX_TPM_PER_KEY` (default: `200000`), dan `GEMINI_MAX_RPD_PER_KEY` (default: `250`).
5. Buka menu **Edge Functions -> Deploy a new function -> Via Editor**, beri nama persis `standardize-floorplan`, tempel seluruh isi [standardize-floorplan/index.ts](functions/standardize-floorplan/index.ts), pastikan **Enforce JWT verification** aktif, lalu klik **Deploy function**.

#### Opsi 2: Lewat Supabase CLI (Terminal)
```bash
npx supabase login
npx supabase link --project-ref <PROJECT_REF_ANDA>
npx supabase secrets set GEMINI_API_KEYS="<KEY_UTAMA>,<KEY_CADANGAN>"
npx supabase functions deploy standardize-floorplan
```

### Jalur Cadangan Uji Lokal (`.env` Ter-ignore Git)
Jika Edge Function belum dideploy saat uji R&D lokal di HP fisik, tambahkan baris berikut ke file `.env` lokal di root proyek (pastikan `git check-ignore .env` mengembalikan `.env`):
```dotenv
GEMINI_API_KEYS=<KEY_UTAMA>,<KEY_CADANGAN>
```
Lalu jalankan atau build dengan `--dart-define-from-file=.env`. Jangan pernah meng-commit `.env` atau menyalin API key ke kode Dart/TypeScript. Untuk rilis publik, hapus `GEMINI_API_KEYS` dari `.env` klien agar seluruh trafik AI melewati Supabase Edge Function.

## 7. Daftar Cek Cepat Jika Terjadi Galat

- `PGRST202` pada `arahin_submit_claim_with_plan` atau `arahin_claim_draft`: jalankan migrasi `0004` di SQL Editor.
- `23505` saat superadmin menyetujui klaim: gedung tersebut sudah memiliki pemilik berstatus `approved` (cek Bagian 5).
- `PGRST205` pada `indoor_plans`: jalankan migrasi `0001` lalu `0003`.
- Gambar unggahan gagal dirapikan AI: aplikasi otomatis menaruh gambar sebagai **latar trace manual** di kanvas agar pengelola tetap dapat menyusun simbol dan menerbitkan denah.
