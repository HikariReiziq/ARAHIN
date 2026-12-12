# ARAHIN: Riwayat Pengembangan & Keputusan (History Log)

Dokumen ini mencatat kronologi milestone, perubahan desain, perbaikan bug, dan alasan teknis di balik setiap keputusan proyek **ARAHIN**.

---

## [2026-12-12] Fase 9: Perbaikan Overflow & Red Screen Editor, Integrasi Draf DB <-> Klaim 1-Ketuk, CRUD Pin Langsung, Template Arsitektural CAD, Multi-Overlay Bersamaan, Pencarian Suara AI (STT Hardened), & APK Rilis WhatsApp

- **Perubahan:**
  - **Perbaikan Overflow 88 px, Red Screen `_dependents.isEmpty`, & Gagal Simpan `debugNeedsPaint` (`plan_alignment.dart`, `plan_editor.dart`, `brand.dart`):** Menjadikan baris chip `Radius menyatu` horizontal scrollable di lebar 360 dp, meringkas judul AppBar (`Arah & posisi peta`) dan chip mode (`Geser & skala`), menaikkan zoom awal rumah kecil ke `20.6` dengan badge `ATAS` di luar tepi atas, menstabilkan slot loading & widget layer peta, mengekstrak `_PlanPreviewPage` stateful, menangkap `png` & `backgroundPng` sebelum transisi rute agar bebas `RenderRepaintBoundary.debugNeedsPaint` saat menyimpan denah di Android, serta menambahkan `Flexible` + elipsis pada `ArahinStatusPill`.
  - **Integrasi Draf Database (`user_floor_drafts`) <-> Klaim 1-Ketuk & CRUD Pin Langsung (`supabase/migrations/202612120007_user_floor_drafts.sql`, `plan_drafts.dart`, `claim_building_page.dart`, `building_plans.dart`, `my_buildings_page.dart`, `supabase/README.md`):** Menambahkan tabel `public.user_floor_drafts` + `PlanDraftRepository` (sinkronisasi cloud + fallback lokal otomatis) dan indeks global draf lintas bangunan, tombol 1-ketuk `Pilih dari draf tersimpan` di `ClaimBuildingPage` tanpa unduh/unggah ulang PNG, serta tombol CRUD langsung `Ubah nama, titik, & kotak peta` dan `Hapus bangunan` pada AppBar `BuildingPlans`.
  - **Template Denah Arsitektural CAD & Multi-Overlay Dinamis Hibrida (`plan_architectural_renderer.dart`, `plan_templates.dart`, `plan_symbols.dart`, `campus_map.dart`, `app.dart`):** Mengganti kotak mengambang dengan mesin cetak biru 2D CAD (`ArchitecturalFloorplateRenderer`, 960 px) untuk seluruh 8 template rumah/kost/kampus serta simbol vektor tampak atas `bed` & `car`. Memungkinkan seluruh bangunan dalam radius (termasuk pin manual baru seperti `Rumah tetangga` bersama `Rumah Hikari`) menimpa peta OSM secara bersamaan dengan fokus aktif pada 1 bangunan + badge pindah fokus cepat, serta pin ruangan rumah kecil ringkas (`22x22`) di bawah zoom `21.5`.
  - **Pencarian Suara AI Hardened Samsung/Android (`SpeechChannelManager.kt`, `MainActivity.kt`, `AndroidManifest.xml`, `proguard-rules.pro`, `voice_search.dart`, `floor_view.dart`, `supabase/functions/standardize-floorplan/index.ts`):** Menerapkan strategi `androidIntentLookup` ala `csdcorp/speech_to_text` (melewati `com.google.android.as`, memprioritaskan `com.google.android.tts`, cooldown teardown Main-Looper 220 ms, dan fallback dialog `RecognizerIntent.ACTION_RECOGNIZE_SPEECH`), resolver AI 3 lapis anti-halusinasi (Edge Function `voice_search` -> `.env` `GeminiKeyPoolRouter` -> pencocokan semantik/deskripsi ruang offline termasuk frasa `"dari X ke Y"`), serta sheet `VoiceSearchSheet` di Peta & Direktori yang langsung memulai rute Turn-by-Turn via `Arahkan ke ruang ini`.
  - **APK Rilis Universal WhatsApp (Opsi 1):** Membangun `build/app/outputs/flutter-apk/ARAHIN-release.apk` hanya dengan `SUPABASE_URL` & `SUPABASE_PUBLISHABLE_KEY` (0 kunci Gemini tertanam di APK).
- **Bukti Uji:**
  - **Lokal:** `flutter analyze --no-pub --no-version-check` bersih (0 isu), **130/130 tes Flutter lulus** (termasuk 4 suite regresi baru: `arahin_editor_crash_regression_test`, `arahin_pin_crud_and_claim_draft_test`, `arahin_architectural_templates_and_overlay_test`, `arahin_voice_search_test`).
  - **Perangkat Fisik Galaxy A54 (`SM-A546E`):** Diverifikasi langsung pada APK debug terbaru: template arsitektural `Rumah tetangga`, layar `Arah & posisi peta` bebas overflow/crash, simpan draf Lantai 1 berhasil tanpa error, pratinjau + tombol `Pilih dari draf tersimpan (1)` di `ClaimBuildingPage`, **2 denah menyatu bersamaan** (`Rumah Hikari` + `Rumah tetangga`) di atas OSM, serta `Pencarian Suara AI` menemukan `Kelas 701 (Ruang co-working space dosen)` tanpa error di `logcat`.
  - **Belum dijalankan di server Supabase aktif:** Migrasi `0007_user_floor_drafts.sql` dan deploy ulang Edge Function `standardize-floorplan` (mode `voice_search`) siap dieksekusi di Supabase Dashboard.

---

## [2026-12-12] Fase 8: Bangunan Universal, CRUD Lengkap, Verifikasi Identitas & Bukti Klaim, Wajib Arah Peta, Navigasi Belok Real-Time, Lantai 6, & Rumah Hikari

- **Perubahan:**
  - **Bangunan Universal & Pemilih Kotak Manual (`manual_building_picker.dart`, `campus_map.dart`, `app.dart`):** Menghapus label teknis `"Katalog Supabase"` dari peta, menyembunyikan kartu `Tower 2 ITS` saat GPS jauh (> 250 m) dan menampilkan CTA `+ Klaim bangunan di lokasi ini` untuk pengelola, menambahkan pemilih pin & kotak bangunan manual pada peta OSM (preset rumah, slider lebar/panjang/putar, mode 3 sudut, `CustomBuildingStore`), serta auto-switch overlay menyatu multi-bangunan (Tower 2 ITS + Rumah Hikari + bangunan custom).
  - **Foto Profil Sinkron, Pemisahan Kelola Gedung, Profil Verifikasi, Bukti Kuat, & Panel Superadmin (`profile_photo.dart`, `settings_page.dart`, `user_profile.dart`, `management.dart`, `my_buildings_page.dart`, `claim_building_page.dart`, `superadmin_review.dart`, `supabase/migrations/202612120006_profiles_and_claim_proofs.sql`):** Menambahkan `ProfileAvatarCache` + `ArahinUserAvatar` (foto profil kini tampil sinkron di Pengaturan, Profil, dan Superadmin, plus hapus foto profil), memisahkan Tab 2 menjadi **Kelola Gedung** dan kartu cepat Pengaturan menjadi `Kelola gedung`, menambahkan form profil verifikasi privat (nama lengkap, alamat rumah, no. HP, no. KTP 16 digit tersamar default, media sosial, tempat & tanggal lahir, umur otomatis, hapus data profil, & hapus akun permanen), mewajibkan bukti kuat kepemilikan (`claim-proofs`) saat klaim, serta membangun `ClaimReviewDetailPage` lengkap bagi Superadmin.
  - **Konfirmasi Email Tautan (`management.dart`):** Memperbaiki layar verifikasi pasca-daftar agar mengutamakan panduan 3 langkah klik tautan Gmail + tombol `Saya sudah klik tautan · Masuk`, sementara input kode angka dipindah ke `ExpansionTile` opsional.
  - **Template Rumah, Splash Jujur, & Wajib Arah Utara + Timpa Manual Peta (`plan_symbols.dart`, `plan_templates.dart`, `plan_intro_sheet.dart`, `plan_alignment.dart`, `plan_editor.dart`, `plan_ai_standardizer.dart`, `supabase/functions/standardize-floorplan/index.ts`):** Menambahkan 5 jenis ruangan hunian & 3 template rumah (`house_floor1`, `house_upper`, `boarding_house`), layar pengantar jujur `PlanIntroSheet` (tanpa janji otomatis), serta gerbang wajib menentukan arah Utara dan menimpa denah secara manual di atas kotak peta asli sebelum menyimpan draf maupun menerbitkan denah.
  - **Navigasi Belok Real-Time Tanpa Teks Mata Angin (`indoor_navigation_tracker.dart`, `indoor_routing.dart`, `floor_view.dart`):** Membangun mesin turn-by-turn memadukan kompas + sensor langkah (`StepSession`) + proyeksi GPS live pada denah yang langsung mengganti perintah `Belok kiri` -> `Lurus` -> `Sebentar lagi belok` -> maju segmen otomatis hingga tiba tanpa teks mata angin berlebih.
  - **Persiapan Demo (Lantai 6, Deskripsi Ruang Manual, Rumah Hikari, & CRUD Lengkap):** Menambahkan Lantai 6 Tower 2 ITS (`601..605`) di `assets/arahin/tower2.json`, mengisi deskripsi awal `"Ruang co-working space dosen"` khusus pada Ruang `701` (ruang lain kosong siap diisi manual), menambahkan tombol CRUD Edit/Hapus info & deskripsi ruang langsung di `FloorPage` (`PlaceMetadataOverrideStore`), tombol CRUD Edit/Hapus lantai di `BuildingPlans` (plus `grant delete on public.indoor_plans`), serta memasang denah asli `Rumah Hikari` Lantai 1 (`assets/arahin/rumah-hikari-l1.png`, `assets/arahin/rumah_hikari.json`) di lokasi `Jalan Ubud III` radius 20 m.
- **Bukti Uji:** `flutter analyze --no-pub --no-version-check` bersih (0 isu), **119/119 tes Flutter lulus** (termasuk 5 suite baru: `arahin_universal_building_test`, `arahin_profile_claim_test`, `arahin_house_templates_test`, `arahin_turn_navigation_test`, `arahin_demo_floor6_crud_test`), serta build APK debug `--dart-define-from-file=.env`.

---

## [2026-12-11] Fase 7: Lantai 10 (1001-1020), Kapsul Lantai Vertikal, Direction Kompas, Studio Denah 2D Baru, Footprint Auto-Fit, AI Multi-Key, & 19 Pin Gedung ITS

- **Perubahan:**
  - **Lantai 10 & Kapsul Lantai:** Merender [tower2-l10.png](file:///home/reiziqzip/AndroidStudioProjects/ARAHIN-RND/assets/arahin/tower2-l10.png) (`480x960`, palet eksak Lantai 7, rotasi 90° CCW sesuai OSM `way/1392707940`), menambahkan Lantai 10 dengan 20 ruang dosen `1001..1020` + fasilitas dan graf koridor ke `assets/arahin/tower2.json`, serta membuat komponen kapsul pemilih lantai kiri bawah `ArahinFloorPillSwitcher` bergaya Google Maps (`10` di atas, `7` di bawah) di `brand.dart`, `campus_map.dart`, dan `floor_view.dart`.
  - **Navigasi Direction & Panah Mata Angin:** Menambahkan `lib/arahin/indoor_routing.dart` (A* koridor intra-lantai & lintas-lantai via Lift/Tangga, azimuth dunia nyata, panduan belok relatif) dan mengintegrasikan pemilih `Dari -> Ke`, garis rute di denah, serta HUD panah kompas mata angin real-time di `floor_view.dart`.
  - **Footprint-First Auto-Fit & AI Multi-Key Anti Rate-Limit:** Menambahkan `lib/arahin/building_footprint.dart` (ENU metric OBB Rotating Calipers + `uvPolygon` + solver rotasi foto kompas), `lib/arahin/plan_templates.dart` (5 template adaptif poligon), `lib/arahin/gemini_key_pool.dart` (sliding-window RPM/TPM/RPD, auto-endpoint Vertex `AQ.` vs AI Studio `AIza`, failover 429, fallback model tier), memperbarui `plan_ai_standardizer.dart`, `plan_geometry.dart`, Edge Function `supabase/functions/standardize-floorplan/index.ts`, dan panduan `supabase/README.md`, serta menghapus form input API key dari `settings_page.dart`.
  - **Perombakan Studio Denah 2D & Aset Eksternal:** Mengompilasi 41 aset ikon eksternal open-source (Pictogrammers MDI & Tabler Icons, `assets/arahin/symbols/`) ke PNG 128x128 jernih, merombak `plan_editor.dart` menjadi full-canvas mobile-first dengan masking siluet L/U/T transparan saat ekspor, `Draggable` drag-to-spawn instan, multi-select (*marquee* & hapus massal + 1 Undo), handle perpanjang/resize on-canvas >= `48x48 dp` hingga `8.0x`, serta `plan_alignment.dart` dengan tombol `Auto OSM`, `Putar 90°`, dan `Balik 180°`.
  - **Edit Denah Terimplementasi, Draf Lokal, Edit Langsung dari Overlay, & 19 Pin Gedung ITS:** Menambahkan `assets/arahin/campus_buildings.json` (19 poligon OSM gedung ITS), migrasi `supabase/migrations/202612110005_campus_buildings.sql`, `lib/arahin/plan_drafts.dart`, integrasi `Edit lantai` untuk semua lantai bawaan/cloud di `building_plans.dart`, serta tombol langsung `Edit denah Lt. X` saat overlay menyatu di `campus_map.dart` dan `app.dart`.
  - **Perbaikan Defensif:** Menambahkan pengecekan magic-byte gambar di `profile_photo.dart`, `errorBuilder` pratinjau draf di `management.dart`, dan mengganti fixture PNG CRC rusak di `test/arahin_cloud_survey_test.dart`.
- **Bukti Uji:** `flutter analyze --no-pub` bersih (0 isu), **107/107 tes Flutter lulus** (termasuk `arahin_routing_test`, `arahin_ai_key_pool_test`, `arahin_footprint_autofit_test`), verifikasi layar langsung di Samsung Galaxy A54 tanpa error `logcat`, dan APK debug final (`--dart-define-from-file=.env`) berhasil dibangun.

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
