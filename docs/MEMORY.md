# ARAHIN: Project Memory (Living Context)

> Terakhir diperbarui: **2026-12-11**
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
- `app.dart`: Shell utama `ArahinApp`, manajemen sesi & peran, navbar adaptif (**3 tab Pengunjung:** `Jelajah`, `Direktori`, `Pengaturan`; **4 tab Pengelola:** `Peta`, `Studio`, `Direktori`, `Pengaturan`), `refreshPublishedFloors`, dan `editActiveMergedFloor` (edit langsung dari overlay menyatu).
- `brand.dart`: Tema **Warm Paper (GSM 2.0)**, komponen kartu `ArahinSectionCard`, `CampusBanner`, serta `ArahinFloorPillSwitcher` (kapsul pemilih lantai vertikal kiri bawah ala Google Maps).
- `onboarding.dart`: Alur onboarding 3 tahap (`welcome` -> `chooseRole` -> `roleSummary`) dengan tombol utama di thumb-zone bawah.
- `settings_page.dart`: Halaman Pengaturan bergaya kartu grup modern (tanpa form input API key user; status layanan AI dikelola otomatis).
- `sensor_check.dart`: Layar "Sebelum membuka denah" visual dengan banner maskot, cek izin lokasi/aktivitas fisik, status sensor (kompas, akselerometer, barometer), dan akses mode manual.
- `campus_map.dart`: Peta luar OpenStreetMap dengan 19 pin gedung kampus ITS (Hijau = dikelola, Terakota = tersedia untuk diklaim), gerbang radius berhisteresis (`IndoorRadiusGate`), overlay denah lantai langsung di atas gedung OSM (`OverlayImageLayer`), kapsul pemilih lantai kiri bawah (`ArahinFloorPillSwitcher`), tombol cepat `Edit` & `Arahkan`, dan pin ruangan adaptif zoom + mode padat (`_MergedRoomPin`).
- `campus.dart`, `catalog.dart`, `location.dart`, `building_plans.dart`, `floor_view.dart`: Model gedung/lantai/ruangan/`CorridorSegment`, katalog gabungan Supabase + preset lokal `campus_buildings.json`, lokasi GPS, tampilan denah interaktif, kapsul lantai kiri bawah, serta integrasi pemilih rute dan HUD panah kompas mata angin.
- `indoor_routing.dart`: Mesin pencari rute koridor A* intra-lantai & lintas-lantai (`Lift` / `Tangga`), perhitungan azimuth dunia nyata (`worldBearingForPoints`), label mata angin Bahasa Indonesia, dan panduan belok relatif kompas (`shortestAngleDeltaDeg`, `relativeTurnGuidance`).
- `building_footprint.dart`: Mesin *Footprint-First* berbasis poligon gedung OSM (preset lokal + Overpass API), proyeksi metrik lokal ENU, *Convex Hull + Rotating Calipers OBB*, ekstraksi `widthM x lengthM`, `uvPolygon`, auto 3-titik `FloorAlignment`, `clampToFootprint`, dan solver rotasi foto kompas (`solvePhotoRotationCwDeg`).
- `gemini_key_pool.dart`: Router multi-key anti rate-limit (sliding-window **RPM, TPM, RPD** + least-loaded round-robin + failover HTTP 429/503/401/403 + fallback tier model `gemini-2.5-flash` -> `gemini-2.5-flash-lite` + auto-deteksi endpoint Vertex AI Express `AQ.` vs AI Studio `AIza`).
- `plan_templates.dart` & `plan_drafts.dart`: 5 generator template denah kampus adaptif yang patuh terhadap siluet `uvPolygon` gedung, penyimpanan draf lokal `PlanLocalDraftStore`, dan konverter lantai bawaan terimplementasi (`rowFromImplementedFloor`).
- `plan_editor.dart`: Studio Denah 2D full-canvas mobile-first (`EditMap.png`/`EditMap2.png`) dengan rasio kanvas dinamis `widthM/lengthM`, masking siluet L/U/T transparan saat ekspor PNG, mode `Pilih`/`Edit`/`Tambah`/`Rekomendasi`, `Draggable` langsung ke kanvas (drag-to-spawn), multi-select (*marquee* & aksi massal + 1 Undo), dan handle perpanjang/resize on-canvas >= `48x48 dp` (hingga `8.0x`).
- `plan_symbols.dart`: Perpustakaan Grafik 10 kategori memadukan 41 aset simbol eksternal open-source (`assets/arahin/symbols/*.png`, dikompilasi dari SVG Pictogrammers MDI & Tabler Icons) dan vektor parametrik melar gaya Warm Paper.
- `plan_alignment.dart` & `plan_geometry.dart`: Kalibrasi peta dengan `Auto OSM`, pratinjau siluet poligon OSM, tombol `Putar 90°` / `Balik 180°` / perbaikan urutan sudut, radius peta, dan pembacaan dimensi `widthM`/`lengthM`/`corridors` asli.
- `plan_ai_standardizer.dart`: Pipeline AI `standardize` (deteksi `planCropBox`, pembacaan arah kompas `detectedNorthInImageDeg`, auto-crop & rotasi trace + fitting poligon) dan `recommendForFootprint`.
- `management.dart` & `profile_photo.dart`: Autentikasi email + deep link `id.arahin.campus://auth/confirm`, lihat/sembunyikan sandi, ganti sandi, unggah avatar privat (`profile-photos`, dengan validasi header gambar), pemulihan draf lokal ke klaim, auto-registrasi gedung baru (`arahin_register_building_for_claim`), dan panel review klaim superadmin.
- `instruments.dart`, `steps.dart`, `survey.dart`: Bacaan sensor/langkah, survei checkpoint antar-ruang, kalibrasi panjang langkah, dan galat GPS terhadap alignment.

### Aset & Dokumentasi
- `docs/GSM.md`: Graphic Standards Manual **Edisi 2.0 (Warm Paper Light Mode)**.
- `docs/PRD.md`: Referensi produk awal (sebagian mendahului perubahan terakhir; cocokkan dengan kode aktif).
- `assets/arahin/`: `splash.webp`, `banner-{welcome,roles,sensors,manager,login,register,settings}.webp`, `tower2.json` (Lantai 7 & Lantai 10 ruang `1001..1020` + koridor), `tower2-l7.png`, `tower2-l10.png`, `campus_buildings.json` (19 gedung ITS beserta poligon OSM), `symbols/*.png` + `symbols/svg/*.svg` + `symbols/LICENSES.md`.
- `assets/Inspirasi/`: Referensi gaya tema, layout pengaturan, dan studio floor plan dari pemilik proyek.

### Backend Supabase (`supabase/`)
- `migrations/202612110000_campus.sql`: Katalog `buildings` & `building_claims`.
- `migrations/202612110001_claim_review.sql`: Skema privat `arahin_private`, tabel superadmin, fungsi peninjauan klaim, kebijakan storage draf.
- `migrations/202612110002_profile_photos.sql`: Bucket privat `profile-photos` per akun.
- `migrations/202612110003_indoor_plans.sql`: Tabel `public.indoor_plans` (satu dokumen per gedung+lantai, revisi optimistik) & bucket publik `floorplan-published`.
- `migrations/202612110004_claim_draft_and_radius.sql`: Kewajiban draf denah awal pada klaim gedung & dukungan kolom/konfigurasi `radius_m`.
- `migrations/202612110005_campus_buildings.sql`: Seed 19 gedung kampus ITS sekitar Tower 2 + RPC `arahin_register_building_for_claim`.
- `functions/standardize-floorplan/index.ts`: Edge Function multi-key anti rate-limit (RPM/TPM/RPD + auto-endpoint `AQ.`/`AIza`), mendukung mode `standardize` (upload foto + crop/kompas) dan `recommend` (sesuai poligon gedung).
- `check_superadmin.sql`, `seed_superadmin.sql`: Cek dan seed peran superadmin target **`otwkeeropa@gmail.com`** (mencabut peran akun lama `adminArahinMobile@gmail.com` tanpa menghapus akun Auth).
- `supabase/README.md`: Panduan lengkap urutan migrasi (`0000`..`0005`), konfigurasi Auth Redirect URL, superadmin, serta penyetelan secret `GEMINI_API_KEYS` (Dashboard & CLI).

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
- **Lokal:** `flutter analyze --no-pub` bersih (0 isu), **107/107 tes Flutter lulus** (termasuk suite baru `arahin_routing_test`, `arahin_ai_key_pool_test`, `arahin_footprint_autofit_test`, serta pembaruan `arahin_plan_test`, `arahin_campus_test`, `arahin_cloud_survey_test`).
- **Perangkat Fisik (Samsung Galaxy A54):** APK debug (`--dart-define-from-file=.env`) terpasang dan diverifikasi langsung dengan 0 error `logcat`: pin 19 gedung kampus ITS, kapsul pemilih lantai kiri bawah `10`/`7` bergaya Google Maps, overlay Tower 2 ITS Lantai 7 & Lantai 10 (`1001..1020`), tombol langsung `Edit denah Lt. X` saat menyatu, fitur Direction dengan HUD panah kompas mata angin real-time, Studio Denah 2D baru, serta Pengaturan tanpa form input API key. Build APK final dengan 3 penyempurnaan visual terbaru (pil kompak Lantai 10, label pin Studio ringkas + toggle `Pin`, dan default rute lantai aktif) sudah selesai di `build/app/outputs/flutter-apk/app-debug.apk` (siap dipasang ulang saat kabel USB disambungkan kembali).
- **Supabase Aktif (terverifikasi baca-saja via publishable key sebelumnya):**
  - `buildings` berisi 1 gedung (`its-tower-2`) hingga migrasi `0005` dijalankan (klien sudah menampilkan 19 gedung ITS dari preset lokal gabungan).
  - `arahin_managed_buildings` mengembalikan `its-tower-2` (klaim `approved` lama sudah ada).
  - `indoor_plans` aktif dan masih kosong (`[]`).
  - Bucket `profile-photos`, `floorplan-drafts`, `floorplan-published` sudah ada.

### Masih Terbuka (Butuh Eksekusi Admin di Supabase Dashboard & Uji Live)
- [ ] Jalankan migrasi `202612110004_claim_draft_and_radius.sql` dan `202612110005_campus_buildings.sql` di SQL Editor (`postgres`).
- [ ] Pastikan `otwkeeropa@gmail.com` terverifikasi di **Authentication -> Users**, lalu jalankan `check_superadmin.sql` dan `seed_superadmin.sql`.
- [ ] Pastikan `id.arahin.campus://auth/confirm` terdaftar di **Authentication -> URL Configuration -> Redirect URLs**.
- [ ] Setel secret `GEMINI_API_KEYS` (key yang dirotasi/dibatasi) di **Edge Functions -> Secrets** dan deploy `standardize-floorplan` (lihat `supabase/README.md` Bagian 6).
- [ ] Uji end-to-end di proyek aktif pada HP fisik: konfirmasi email asli, upload avatar, login superadmin (`Tinjau klaim gedung`), ajukan & setujui klaim dengan denah awal pada salah satu gedung kampus lain, publikasikan lantai ke `indoor_plans`, lalu verifikasi overlay dari akun pengunjung.

---

## 5. Jebakan Teknis yang Pernah Ditemui (Agar Tidak Terulang)

1. **`flutter test` gagal HTTP 403 WebSocket ke `127.0.0.1`:** Disebabkan variabel `http_proxy`/`https_proxy` lokal tanpa pengecualian loopback. Selalu jalankan dengan `NO_PROXY="127.0.0.1,localhost,${NO_PROXY:-}"`.
2. **SDK lokal di mesin pengembangan utama:** Jika `flutter` atau `adb` tidak ada di `PATH`, cek `.pub-cache/toolchain/flutter/bin/flutter` dan `~/Android/Sdk/platform-tools/adb`.
3. **Tes lokasi GPS ditolak `CampusLocation._receive`:** Timestamp GPS di masa depan (`DateTime.now().add(...)`) sengaja ditolak. Gunakan timestamp masa lalu (`now.subtract(...)`) pada tes.
4. **Assertion `ListTile` di dalam kartu kustom:** `ArahinSectionCard` wajib memakai `Material` (bukan `Container`) agar ink splash dan background `ListTile` valid.
5. **Finder widget test setelah overlay aktif:** Teks nomor ruang (seperti `"704"`) sekarang sah muncul di dua tempat sekaligus (pin overlay peta dan `FloorPage`), jadi gunakan `find.descendant` yang spesifik dalam tes.
