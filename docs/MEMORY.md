# ARAHIN: Project Memory (Living Context)

> Terakhir diperbarui: **2026-12-12**
> Dokumen ini menyimpan kondisi proyek saat ini agar setiap sesi AI Agent baru dan setiap anggota tim langsung memiliki konteks akurat tanpa membaca ulang seluruh percakapan lama.

---

## 1. Identitas & Lingkungan Proyek

| Atribut | Nilai |
| :--- | :--- |
| **Nama Aplikasi** | ARAHIN (Navigasi Kampus & Denah Indoor) |
| **Repositori GitHub** | `https://github.com/HikariReiziq/ARAHIN.git` (branch `main`) |
| **Dart Package** | `navbuilding` (`pubspec.yaml`) |
| **Android Application ID** | `id.arahin.campus` |
| **Kotlin Namespace** | `com.fauzan.navbuilding` |
| **Entry Point Aktif** | `lib/main.dart` -> `ArahinApp` (`lib/arahin/app.dart`) |
| **Versi SDK Minimum** | Flutter `3.50.2` (stable), Dart `^3.14.2`, JDK `17`, Android `compileSdk = 37` |
| **Perangkat Uji Fisik Utama** | Samsung Galaxy A54 (`SM-A546E`) via USB |
| **Konfigurasi Klien** | `.env` di root proyek (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, serta `GEMINI_API_KEYS` opsional khusus R&D lokal; ter-ignore Git), dijalankan dengan `--dart-define-from-file=.env` |

### Onboarding Rekan Tim (Setelah `git clone`)
- **Satu-satunya file ter-ignore yang dibagikan (via jalur privat):** `.env` di root proyek.
- **Jangan pernah bagikan:** `android/local.properties`, `.dart_tool/`, `.pub-cache/`, `.flutter-plugins-dependencies`, `GeneratedPluginRegistrant.java`, `android/gradlew*`, `gradle-wrapper.jar`, `build/`, `android/.gradle/`, `.idea/` (semua dibuat otomatis oleh Flutter/Android Studio).
- **Catatan Windows:** `.run/ARAHIN.run.xml` memakai `/bin/sh`. Di Windows, jalankan langsung lewat terminal `flutter run --dart-define-from-file=.env` atau buat Run Configuration Flutter di Android Studio dengan *Additional run args* `--dart-define-from-file=.env`.
- `env.example.json` adalah sisa prototipe lama (`GEMINI_API_KEY`) dan tidak dipakai oleh entry point ARAHIN.

---

## 2. Peta Arsitektur & File Utama

### Aplikasi Flutter (`lib/arahin/`)
- `app.dart`: Shell utama `ArahinApp`, manajemen sesi & peran, navbar adaptif (**3 tab Pengunjung:** `Jelajah`, `Direktori`, `Pengaturan`; **4 tab Pengelola:** `Peta`, `Gedung`, `Direktori`, `Pengaturan`), dukungan multi-bangunan menyatu otomatis berbasis radius (Tower 2 ITS + Rumah Hikari + bangunan custom lokal), `refreshPublishedFloors`, dan `editActiveMergedFloor`.
- `brand.dart`: Tema **Warm Paper (GSM 2.0)**, komponen kartu `ArahinSectionCard`, `CampusBanner`, serta `ArahinFloorPillSwitcher` (kapsul pemilih lantai vertikal kiri bawah ala Google Maps).
- `onboarding.dart`: Alur onboarding 3 tahap (`welcome` -> `chooseRole` -> `roleSummary`) dengan tombol utama di thumb-zone bawah.
- `settings_page.dart`: Halaman Pengaturan bergaya kartu grup modern dengan foto profil sinkron (`ArahinUserAvatar`), kartu cepat `Kelola gedung`, kartu terpisah khusus **Panel Superadmin** (hanya untuk `arahin_is_superadmin()`), dan teks layanan AI bersih tanpa jargon teknis.
- `sensor_check.dart`: Layar "Sebelum membuka denah" visual dengan banner maskot, cek izin lokasi/aktivitas fisik, status sensor (kompas, akselerometer, barometer), dan akses mode manual.
- `campus_map.dart`: Peta luar OpenStreetMap universal tanpa label teknis `"Katalog Supabase"`, menyembunyikan kartu `Tower 2 ITS` saat GPS jauh (> 250 m) dan menampilkan tombol `+ Klaim bangunan di lokasi ini` untuk pengelola, gerbang radius berhisteresis (`IndoorRadiusGate`), overlay denah lantai langsung di atas gedung/rumah OSM, kapsul pemilih lantai kiri bawah (`10`, `7`, `6`), tombol cepat `Edit` & `Arahkan`, dan pin ruangan adaptif zoom.
- `manual_building_picker.dart`, `my_buildings_page.dart`, `claim_building_page.dart`, `superadmin_review.dart`: Alur klaim bangunan universal di luar kampus (taruh pin & atur kotak manual di peta OSM + `CustomBuildingStore`), Tab 2 **Kelola Gedung** (CRUD daftar bangunan diklaim, edit info/kotak, batalkan/hapus klaim/draf), pengajuan klaim wajib profil lengkap + foto bukti kuat kepemilikan (`claim-proofs`) + minimal 1 denah awal, serta panel **Detail Verifikasi Superadmin** (avatar pemohon, seluruh data profil verifikasi, zoom bukti kuat, peta mini kotak bangunan, dan pratinjau denah awal).
- `campus.dart`, `catalog.dart`, `location.dart`, `building_plans.dart`, `floor_view.dart`: Model gedung/lantai/ruangan (termasuk `Place.description`), `PlaceMetadataOverrideStore` (CRUD ubah/hapus nama, kategori, deskripsi ruang, & sembunyikan/pulihkan lantai bawaan), CRUD hapus lantai di `BuildingPlans`, pengeditan deskripsi ruang langsung dari bottom sheet ruang, serta tampilan navigasi turn-by-turn real-time.
- `indoor_routing.dart` & `indoor_navigation_tracker.dart`: Mesin pencari rute koridor A* intra-lantai & lintas-lantai (`6 <-> 7 <-> 10` serta internal `Rumah Hikari`) dan pelacak navigasi belok real-time yang memadukan **kompas + sensor langkah (`StepSession`) + proyeksi GPS live** untuk mengganti instruksi secara otomatis (`Belok kiri` -> `Lurus` -> `Sebentar lagi belok` -> maju segmen -> `Anda tiba`) tanpa teks mata angin berlebih.
- `building_footprint.dart`: Mesin geometri poligon bangunan OSM (preset lokal + Overpass API), proyeksi metrik lokal ENU, *Convex Hull + Rotating Calipers OBB*, ekstraksi `widthM x lengthM`, `uvPolygon`, auto 3-titik `FloorAlignment`, `clampToFootprint`, dan solver rotasi foto kompas.
- `gemini_key_pool.dart`: Router multi-key anti rate-limit (sliding-window **RPM, TPM, RPD** + least-loaded round-robin + failover HTTP 429/503/401/403 + fallback tier model + auto-deteksi endpoint Vertex AI Express `AQ.` vs AI Studio `AIza`).
- `plan_templates.dart`, `plan_intro_sheet.dart`, & `plan_drafts.dart`: 8 template adaptif mencakup **3 template rumah & hunian** (`house_floor1`, `house_upper`, `boarding_house`) dan 5 template kampus/kantor, layar pengantar jujur `PlanIntroSheet` saat tambah lantai, `PlanLocalDraftStore`, dan `PlaceMetadataOverrideStore`.
- `plan_editor.dart`: Studio Denah 2D full-canvas mobile-first dengan input deskripsi ruang pada pin, filter template rumah/kampus, serta gerbang wajib konfirmasi arah Utara & penyesuaian manual kotak peta sebelum menyimpan draf maupun menerbitkan denah.
- `plan_symbols.dart`: Perpustakaan Grafik 10 kategori (41 aset simbol eksternal open-source + jenis ruang hunian `bedroom`, `living`, `kitchen`, `garage`, `balcony`).
- `plan_alignment.dart` & `plan_geometry.dart`: Kalibrasi manual arah Utara (`Atas = Utara/Timur/Selatan/Barat`, `Putar 90°`, `Balik 180°`, slider putar halus), 2 mode tempel manual di atas kotak peta (`Geser & skala manual` dan `Atur 3 sudut`), tombol bantu OSM opsional, radius peta, dan pembacaan `description`/`widthM`/`lengthM`/`corridors`.
- `plan_ai_standardizer.dart`: Pipeline AI `standardize` dan `recommendForFootprint` (mendukung kategori rumah & gedung publik).
- `management.dart`, `user_profile.dart`, & `profile_photo.dart`: Autentikasi email dengan alur **tautan konfirmasi utama** (`Saya sudah klik tautan · Masuk` + kode OTP opsional terlipat), `ProfileAvatarCache` + `ArahinUserAvatar` + hapus foto profil, serta CRUD lengkap **Profil Verifikasi Pemilik** (nama lengkap, alamat rumah, no. HP, no. KTP 16 digit tersamar default, media sosial, tempat & tanggal lahir, umur otomatis, hapus data profil, dan hapus akun dengan konfirmasi `HAPUS`).
- `instruments.dart`, `steps.dart`, `survey.dart`: Bacaan sensor/langkah, survei checkpoint antar-ruang, kalibrasi panjang langkah, dan galat GPS terhadap alignment.

### Aset & Dokumentasi
- `docs/GSM.md`: Graphic Standards Manual **Edisi 2.0 (Warm Paper Light Mode)**.
- `docs/PRD.md`: Referensi produk awal (sebagian mendahului perubahan terakhir; cocokkan dengan kode aktif).
- `assets/arahin/`: `splash.webp`, `banner-{welcome,roles,sensors,manager,login,register,settings}.webp`, `tower2.json` (**Lantai 6 `601..605`**, **Lantai 7 `701..705`** dengan deskripsi `"Ruang co-working space dosen"` khusus pada `701`, dan **Lantai 10 `1001..1020`** + koridor), `tower2-l7.png`, `tower2-l10.png`, **`rumah_hikari.json`** & **`rumah-hikari-l1.png`** (crop bersih dari `assets/DenahTempatLain/DenahLantai1RumahHikari.jpg`, 7 ruang hunian + koridor internal + alignment `Jalan Ubud III` radius 20 m), `campus_buildings.json` (19 gedung ITS), `symbols/*.png` + `symbols/svg/*.svg` + `symbols/LICENSES.md`.
- `assets/Inspirasi/`: Referensi gaya tema, layout pengaturan, dan studio floor plan dari pemilik proyek.

### Backend Supabase (`supabase/`)
- `migrations/202612110000_campus.sql`: Katalog `buildings` & `building_claims`.
- `migrations/202612110001_claim_review.sql`: Skema privat `arahin_private`, tabel superadmin, fungsi peninjauan klaim, kebijakan storage draf.
- `migrations/202612110002_profile_photos.sql`: Bucket privat `profile-photos` per akun.
- `migrations/202612110003_indoor_plans.sql`: Tabel `public.indoor_plans` (satu dokumen per gedung+lantai, revisi optimistik) & bucket publik `floorplan-published`.
- `migrations/202612110004_claim_draft_and_radius.sql`: Kewajiban draf denah awal pada klaim gedung & dukungan kolom/konfigurasi `radius_m`.
- `migrations/202612110005_campus_buildings.sql`: Seed 19 gedung kampus ITS sekitar Tower 2 + RPC `arahin_register_building_for_claim`.
- `migrations/202612120006_profiles_and_claim_proofs.sql`: Tabel privat `public.user_profiles` (RLS ketat pemilik saja), kategori/alamat/footprint pada `public.buildings`, kolom & bucket privat bukti kuat `claim-proofs`, izin baca avatar oleh superadmin & hapus avatar oleh pemilik, `grant delete on public.indoor_plans`, serta RPC CRUD lengkap (`arahin_submit_claim_with_proof`, `arahin_my_claims`, `arahin_update_building_info`, `arahin_cancel_my_claim`, `arahin_claim_review_detail`, `arahin_delete_my_account`).
- `functions/standardize-floorplan/index.ts`: Edge Function multi-key anti rate-limit (RPM/TPM/RPD + auto-endpoint `AQ.`/`AIza`), mendukung mode `standardize` dan `recommend` (termasuk tata letak rumah & gedung publik).
- `check_superadmin.sql`, `seed_superadmin.sql`: Cek dan seed peran superadmin target **`otwkeeropa@gmail.com`**.
- `supabase/README.md`: Panduan lengkap urutan migrasi (`0000`..`0006`), konfigurasi Auth Redirect URL, superadmin, serta panduan lengkap penyetelan secret `GEMINI_API_KEYS` (Website Dashboard & CLI) dan penjelasan peran Supabase (utama produksi) vs `.env` lokal (cadangan R&D).

---

## 3. Keputusan Desain & Teknis yang Dikunci

1. **Desain GSM 2.0 (Warm Paper Light Mode dahulu):**
   - Canvas `#FAF6F0`, Card `#FFFFFF`, Forest Primary `#185640`, Terracotta Accent `#AE3E15`, Soft Terracotta `#FEF2EB`, Ink `#132A22`.
   - Rasio kontras terverifikasi lulus WCAG AA (`#FFFFFF` di `#AE3E15` = 6.00:1; `#AE3E15` di `#FEF2EB` = 5.46:1).
   - Mode Gelap ditunda sesuai keputusan user (fokus Mode Terang dulu).
2. **Georeferensi Resmi Tower 2 ITS (`assets/arahin/tower2.json`):**
   - Berdasarkan footprint OSM `way/1392707940` (sisi atas gambar menghadap Timur/Elektro ~91.35 derajat, kiri Utara, kanan Selatan):
     - `topLeft` (NE): `[-7.2851029, 112.7955706]`
     - `topRight` (SE): `[-7.2853988, 112.7955635]`
     - `bottomLeft` (NW): `[-7.2850924, 112.7951212]`
     - `radiusM`: `45`
3. **Perilaku Overlay Peta Berbasis Radius:**
   - Di luar `radiusM`: hanya pin gedung tampil; ketuk pin untuk langsung membuka denah.
   - Di dalam `radiusM`: denah menimpa gedung pada peta OSM, pin gedung tengah disembunyikan, pin ruangan tampil adaptif zoom (zoom < 20: nomor ruang kelas + badge ikon fasilitas 24x24 agar bebas tumpang tindih; zoom >= 20: label penuh).
4. **Arsitektur Gemini AI:**
   - Utama: Supabase Edge Function (`GEMINI_API_KEY` disimpan sebagai secret server, tidak pernah di APK).
   - Cadangan lokal R&D: disimpan di Android Keystore lewat menu Pengaturan.

---

## 4. Status Verifikasi & Hal yang Masih Terbuka

### Sudah Terverifikasi
- **Lokal:** `flutter analyze --no-pub --no-version-check` bersih (0 isu), **119/119 tes Flutter lulus** (seluruh 107 tes lama ditambah 5 suite baru: `arahin_universal_building_test`, `arahin_profile_claim_test`, `arahin_house_templates_test`, `arahin_turn_navigation_test`, dan `arahin_demo_floor6_crud_test`).
- **Supabase Aktif (terverifikasi baca-saja via publishable key sebelumnya):**
  - `buildings` berisi 1 gedung (`its-tower-2`) hingga migrasi `0005`/`0006` dijalankan (klien sudah menampilkan 19 gedung ITS + Rumah Hikari + bangunan custom lokal).
  - `arahin_managed_buildings` mengembalikan `its-tower-2` (klaim `approved` lama sudah ada).
  - `indoor_plans` aktif dan masih kosong (`[]`).
  - Bucket `profile-photos`, `floorplan-drafts`, `floorplan-published` sudah ada (`claim-proofs` dibuat di migrasi `0006`).

### Masih Terbuka (Butuh Eksekusi Admin di Supabase Dashboard & Uji Live)
- [ ] Jalankan migrasi `202612110004_claim_draft_and_radius.sql`, `202612110005_campus_buildings.sql`, dan `202612120006_profiles_and_claim_proofs.sql` berurutan di SQL Editor (`postgres`).
- [ ] Pastikan `otwkeeropa@gmail.com` terverifikasi di **Authentication -> Users**, lalu jalankan `check_superadmin.sql` dan `seed_superadmin.sql`.
- [ ] Pastikan `id.arahin.campus://auth/confirm` terdaftar di **Authentication -> URL Configuration -> Redirect URLs**.
- [ ] Pastikan secret `GEMINI_API_KEYS` tersimpan di **Edge Functions -> Secrets** dan deploy [standardize-floorplan/index.ts](supabase/functions/standardize-floorplan/index.ts) (versi terbaru yang sudah mendukung rumah & gedung publik).
- [ ] Uji end-to-end di proyek aktif pada HP fisik: konfirmasi email tautan, foto profil + hapus foto, isi profil verifikasi, ajukan klaim + foto bukti kuat, tinjau di Panel Superadmin, serta CRUD hapus lantai terbit.

---

## 5. Jebakan Teknis yang Pernah Ditemui (Agar Tidak Terulang)

1. **`flutter test` gagal HTTP 403 WebSocket ke `127.0.0.1`:** Disebabkan variabel `http_proxy`/`https_proxy` lokal tanpa pengecualian loopback. Selalu jalankan dengan `NO_PROXY="127.0.0.1,localhost,${NO_PROXY:-}"`.
2. **SDK lokal di mesin pengembangan utama:** Jika `flutter` atau `adb` tidak ada di `PATH`, cek `.pub-cache/toolchain/flutter/bin/flutter` dan `~/Android/Sdk/platform-tools/adb`.
3. **Tes lokasi GPS ditolak `CampusLocation._receive`:** Timestamp GPS di masa depan (`DateTime.now().add(...)`) sengaja ditolak. Gunakan timestamp masa lalu (`now.subtract(...)`) pada tes.
4. **Assertion `ListTile` di dalam kartu kustom:** `ArahinSectionCard` wajib memakai `Material` (bukan `Container`) agar ink splash dan background `ListTile` valid.
5. **Finder widget test setelah overlay aktif:** Teks nomor ruang (seperti `"704"`) sekarang sah muncul di dua tempat sekaligus (pin overlay peta dan `FloorPage`), jadi gunakan `find.descendant` yang spesifik dalam tes.
