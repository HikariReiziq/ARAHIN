# ARAHIN: Riwayat Pengembangan & Keputusan (History Log)

Dokumen ini mencatat kronologi milestone, perubahan desain, perbaikan bug, dan alasan teknis di balik setiap keputusan proyek **ARAHIN**.

---

## [2026-12-11] Fase 6: Inisialisasi GitHub, Panduan Tim, & Memori Lintas AI Agent

- **Perubahan:**
  - Inisialisasi repositori Git lokal dan push awal ke `https://github.com/HikariReiziq/ARAHIN.git` branch `main` (root commit `c9f4646`, 185 file terunggah, working tree bersih).
  - Verifikasi pengecualian file sensitif dan artefak build (`.env`, `android/local.properties`, `build/`, `.pub-cache/`, `.dart_tool/`, `.idea/`, `android/.gradle/`).
  - Pemetaan panduan onboarding rekan tim: hanya `.env` yang perlu dibagikan secara privat setelah `git clone`; seluruh file cache/IDE/Gradle wrapper dibuat otomatis.
  - Penambahan sistem aturan & memori lintas AI Agent: `AGENTS.md`, `GEMINI.md`, `CLAUDE.md`, `docs/MEMORY.md`, dan `docs/HISTORY.md`.
- **Keputusan:**
  - Semua commit wajib standar Conventional Commits dengan author murni akun developer manusia (tanpa trailer `Co-Authored-By:` AI).

---

## [2026-12-11] Fase 5: Perbaikan Overlay Denah Menimpa Peta OSM & Pin Adaptif Zoom

- **Masalah:** Pada perangkat fisik A54, denah Tower 2 ITS Lantai 7 belum menimpa gedung di peta OSM (hanya muncul pin gedung tengah), dan saat overlay diaktifkan, label pin fasilitas yang panjang saling bertumpuk di zoom 19.
- **Akar Masalah:**
  1. `assets/arahin/tower2.json` masih memiliki `"alignment": null`.
  2. `lib/arahin/app.dart` tidak memuat ulang daftar lantai terbit setelah publikasi baru.
  3. Pin gedung tengah tetap tampil menutupi denah saat status menyatu aktif.
- **Perbaikan:**
  - Menambahkan georeferensi resmi OSM `way/1392707940` ke `assets/arahin/tower2.json` (`topLeft`, `topRight`, `bottomLeft`, `radiusM: 45`).
  - Mengganti mekanisme muat overlay menjadi `refreshPublishedFloors` di `lib/arahin/app.dart`.
  - Menyembunyikan pin gedung tengah ketika overlay sedang menyatu dan mengubah `_MergedRoomPin` di `lib/arahin/campus_map.dart` menjadi adaptif zoom (nomor ruang + badge ikon 24x24 di bawah zoom 20; label penuh di zoom >= 20).
  - Memperbaiki finder `test/arahin_campus_test.dart` agar spesifik ke `FloorPage`.
- **Bukti Uji:** `flutter analyze` bersih, 97/97 tes Flutter lulus, dan terverifikasi visual langsung di Samsung Galaxy A54 (denah Lantai 7 menimpa footprint Tower 2 ITS dengan status `Denah menyatu · dalam radius 45 m`).

---

## [2026-12-11] Fase 4: Perombakan Desain GSM 2.0, Studio Denah 2D + AI Gemini, & Peta Berbasis Radius

- **Perubahan Desain & UX:**
  - Merombak `docs/GSM.md` ke **Edisi 2.0 (Warm Paper Light Mode)** terinspirasi `assets/Inspirasi/` sambil menjaga identitas maskot kertas berlapis ARAHIN.
  - Memperdalam warna aksen Terracotta dari `#D95D2B` ke `#AE3E15` (dan permukaan `#FEF2EB`) agar seluruh pasangan warna lulus audit kontras WCAG AA.
  - Menambahkan 2 ilustrasi banner maskot WebP baru (`assets/arahin/banner-roles.webp`, `assets/arahin/banner-sensors.webp`).
  - Membangun onboarding 3 tahap (`lib/arahin/onboarding.dart`): salam pembuka -> pilih mode -> ringkasan peran.
  - Menerapkan navbar adaptif di `lib/arahin/app.dart`: 3 tab Pengunjung (`Jelajah`, `Direktori`, `Pengaturan`) dan 4 tab Pengelola (`Peta`, `Studio`, `Direktori`, `Pengaturan`).
  - Merombak layar "Sebelum membuka denah" (`lib/arahin/sensor_check.dart`) dan halaman Pengaturan bergaya kartu grup (`lib/arahin/settings_page.dart`).
  - Memperbaiki posisi tombol recenter GPS di `campus_map.dart` agar tidak menabrak teks atribusi OSM, serta mengganti `Container` ke `Material` pada `ArahinSectionCard` di `brand.dart`.
- **Perubahan Fitur Inti & Backend:**
  - Membangun Perpustakaan Grafik 10 kategori berbasis vektor `CustomPainter` (`lib/arahin/plan_symbols.dart`) dan meningkatkan Studio Denah 2D (`lib/arahin/plan_editor.dart`) dengan drag-and-drop/tap-to-place, snap-to-grid, undo/redo, pratinjau, dan ekspor PNG bernama.
  - Membangun pipeline standardisasi gambar denah via Gemini Vision: `lib/arahin/plan_ai_standardizer.dart` + Edge Function `supabase/functions/standardize-floorplan/index.ts` (utama) + cadangan lokal `flutter_secure_storage` Android Keystore.
  - Menambahkan kewajiban minimal 1 denah lantai saat pengajuan klaim gedung dan konfigurasi radius (`supabase/migrations/202612110004_claim_draft_and_radius.sql`, `lib/arahin/management.dart`).
  - Mengimplementasikan penggabungan denah indoor ke peta OSM berbasis radius (`IndoorRadiusGate` di `campus.dart`, `plan_alignment.dart`, `campus_map.dart`, `floor_view.dart`).
  - Memperbarui panduan lengkap backend di `supabase/README.md`.
- **Bukti Uji:** 97/97 tes Flutter lulus, analisis statis bersih, dan uji layar langsung pada Samsung Galaxy A54 tanpa error `logcat`.

---

## [Sesi Sebelumnya] Fase 1 sampai Fase 3: Fondasi ARAHIN, Autentikasi, Sensor, & Backend Awal

- **Fase 1 (Autentikasi, Mode Pengelola, & Avatar):**
  - Memperbaiki redirect konfirmasi email yang sebelumnya mengarah ke `localhost:3000` dengan callback Android `id.arahin.campus://auth/confirm` (`lib/arahin/management.dart`, `AndroidManifest.xml`).
  - Mengunci mode pengelola agar wajib sesi Supabase valid (tamu dan sesi kedaluwarsa kembali ke mode pengunjung).
  - Menambahkan fitur foto profil privat per akun (`lib/arahin/profile_photo.dart`, migrasi `202612110002_profile_photos.sql`, bucket `profile-photos`).
- **Fase 2 (Identitas Awal, Peta, Sensor, & Survei):**
  - Merancang logo huruf A lipatan denah, maskot kertas berlapis, splash native Android, serta formulir sandi dengan tombol lihat/sembunyikan dan ganti kata sandi.
  - Membangun peta kampus OSM, katalog Supabase + fallback offline Tower 2 ITS Lantai 7 (`Kelas 704` + konfirmasi posisi manual `Saya di ruang ini`), integrasi sensor native Android (`SensorChannelManager.kt`, `GnssDiagnostics.kt`), dan survei checkpoint (`lib/arahin/survey.dart`).
- **Fase 3 (Studio Denah Awal, `indoor_plans`, & Superadmin):**
  - Menyiapkan migrasi `0000` (katalog & klaim), `0001` (skema privat `arahin_private` & review klaim), dan `0003` (`public.indoor_plans` + bucket `floorplan-published`).
  - Mengubah target akun superadmin ke `otwkeeropa@gmail.com` pada `supabase/check_superadmin.sql` dan `supabase/seed_superadmin.sql` (teruji di PostgreSQL lokal; menunggu eksekusi di proyek Supabase aktif).

---

## Template Entri Baru (Untuk Rekan Tim & AI Agent)

```markdown
## [YYYY-MM-DD] Ringkasan Singkat Perubahan

- **Perubahan:** ...
- **File Terdampak:** ...
- **Keputusan / Catatan:** ...
- **Bukti Uji:** (tes lokal / perangkat fisik / Supabase aktif)
```
