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
- `app.dart`: Shell utama `ArahinApp`, manajemen sesi & peran tahan offline (`hasRecoverableSession` + refresh sesi bertimeout + `_exitManagerModeSafely` lewat `addPostFrameCallback` & `popUntil`), navbar adaptif (**3 tab Pengunjung:** `Jelajah`, `Direktori`, `Pengaturan`; **4 tab Pengelola:** `Peta`, `Gedung`, `Direktori`, `Pengaturan`) dengan `ValueKey` eksplisit di setiap tab/shell, fokus gedung atomik (`_maybeSwitchToNearbyBuilding` -> `focusBuilding`), dukungan multi-bangunan menyatu **bersamaan** berbasis radius (`_buildExtraOverlays`, Tower 2 ITS + Rumah Hikari + bangunan custom lokal), `refreshPublishedFloors`, `editActiveMergedFloor`, serta `openVoiceSearch` (peta & direktori -> navigasi langsung `FloorPage`).
- `brand.dart`: Tema **Warm Paper (GSM 2.0)**, komponen kartu `ArahinSectionCard`, `CampusBanner`, `ArahinStatusPill` (bebas overflow dengan `Flexible` + elipsis), serta `ArahinFloorPillSwitcher` (kapsul pemilih lantai vertikal kiri bawah ala Google Maps).
- `onboarding.dart`: Alur onboarding 3 tahap (`welcome` -> `chooseRole` -> `roleSummary`) dengan tombol utama di thumb-zone bawah.
- `settings_page.dart`: Halaman Pengaturan bergaya kartu grup modern dengan foto profil sinkron (`ArahinUserAvatar`), kartu cepat `Kelola gedung`, kartu terpisah khusus **Panel Superadmin** (hanya untuk `arahin_is_superadmin()`), dan teks layanan AI bersih tanpa jargon teknis.
- `sensor_check.dart`: Layar "Sebelum membuka denah" visual dengan banner maskot, cek izin lokasi/aktivitas fisik, status sensor (kompas, akselerometer, barometer), dan akses mode manual.
- `campus_map.dart`: Peta luar OpenStreetMap universal tanpa label teknis `"Katalog Supabase"`, tombol mikrofon **Pencarian Suara AI** di bilah cari, isolasi listener sensor 50 Hz khusus pada penanda panah GPS (mencegah rebuild massal `FlutterMap`), `ValueKey` eksplisit pada semua layer & `Marker`, `Semantics` pengganti `Tooltip`/`OverlayPortal` pada pin peta agar bebas crash `_dependents.isEmpty` dan `rendering/object.dart`, `onPositionChanged` ditunda ke post-frame, menyembunyikan kartu `Tower 2 ITS` saat GPS jauh (> 250 m), gerbang radius berhisteresis (`IndoorRadiusGate`), **multi-overlay hibrida bersamaan** (`MergedFloorOverlay` + badge pindah fokus antar-rumah berdekatan), kapsul pemilih lantai kiri bawah (`10`, `7`, `6`), tombol cepat `Edit` & `Arahkan`, serta pin ruangan adaptif zoom (ikon `22x22` tanpa tumpang tindih pada rumah kecil di bawah zoom `21.5`).
- `manual_building_picker.dart`, `my_buildings_page.dart`, `claim_building_page.dart`, `superadmin_review.dart`: Alur klaim bangunan universal di luar kampus (taruh pin & atur kotak manual di peta OSM + `CustomBuildingStore`), Tab 2 **Kelola Gedung** (CRUD daftar bangunan diklaim, edit info/kotak, batalkan/hapus klaim/draf), pengajuan klaim wajib profil lengkap + foto bukti kuat kepemilikan (`claim-proofs`) + **picker 1-ketuk `Pilih dari draf tersimpan`** (tanpa unduh/unggah ulang PNG), serta panel **Detail Verifikasi Superadmin** (avatar pemohon, seluruh data profil verifikasi, zoom bukti kuat, peta mini kotak bangunan, dan pratinjau denah awal).
- `campus.dart`, `catalog.dart`, `location.dart`, `building_plans.dart`, `floor_view.dart`: Model gedung/lantai/ruangan (termasuk `Place.description`), `PlaceMetadataOverrideStore` (CRUD ubah/hapus nama, kategori, deskripsi ruang, & sembunyikan/pulihkan lantai bawaan), CRUD langsung `Ubah nama, titik, & kotak peta` + `Hapus bangunan` pada AppBar `BuildingPlans`, CRUD hapus lantai di `BuildingPlans`, pengeditan deskripsi ruang langsung dari bottom sheet ruang, serta tampilan navigasi turn-by-turn real-time (`initialOriginStop`/`initialDestinationStop` dari Voice AI).
- `voice_search.dart` & `android/app/src/main/kotlin/com/fauzan/navbuilding/SpeechChannelManager.kt`: **Pencarian Suara AI** dengan STT Android hardened (`androidIntentLookup` mengikuti arsitektur `csdcorp/speech_to_text`: melewati `com.google.android.as` agar bebas `ERROR_CLIENT` di Samsung OneUI/Android 14-16, memprioritaskan `com.google.android.tts`, jeda cooldown teardown Main-Looper, dan fallback dialog suara sistem `RECOGNIZE_SPEECH`), resolver 3 lapis anti-halusinasi (Edge Function `voice_search` -> `.env` `GeminiKeyPoolRouter` -> pencocokan semantik & deskripsi ruang offline Bahasa Indonesia termasuk frasa `"dari X ke Y"`), serta sheet `VoiceSearchSheet` dengan tombol langsung `Arahkan ke ruang ini`.
- `plan_architectural_renderer.dart`: Mesin render cetak biru arsitektural 2D CAD (`960px`, dinding luar/partisi, ayunan pintu, jendela, keramik/kayu, dapur, kamar mandi, tempat tidur, sofa, tangga, lift, dan mobil carport) yang selaras dengan gaya `rumah-hikari-l1.png` dan `tower2-l7.png` untuk seluruh 8 template rumah & kampus.
- `plan_templates.dart`, `plan_intro_sheet.dart`, & `plan_drafts.dart`: 8 template arsitektural (**3 template rumah & hunian** `house_floor1`, `house_upper`, `boarding_house` + 5 template kampus/kantor), layar pengantar jujur `PlanIntroSheet`, `PlanLocalDraftStore` (indeks global lintas bangunan), **`PlanDraftRepository`** (sinkronisasi draf `public.user_floor_drafts` + fallback lokal otomatis), dan `PlaceMetadataOverrideStore`.
- `plan_editor.dart`: Studio Denah 2D full-canvas mobile-first bebas crash `_dependents.isEmpty` (slot indikator tetap, `_PlanPreviewPage` terpisah, tangkap `png` & `backgroundPng` sebelum transisi rute agar bebas `debugNeedsPaint`), penerbitan cloud memakai `INSERT` murni + fallback `PATCH` khusus kolom `(name, document)` pada `23505` (patuh pada grant kolom terbatas `0003` tanpa memicu `42501`), tombol 1-ketuk `Simpan draf` di banner galat serta tombol sekunder simpan draf di `_PlanPreviewPage`, validasi judul `<= 80` karakter, ekspor PNG opsional dilipat di `ExpansionTile`, input deskripsi ruang pada pin, filter template rumah/kampus, serta gerbang wajib konfirmasi arah Utara & penyesuaian manual kotak peta.
- `plan_symbols.dart`: Perpustakaan Grafik 10 kategori (41 aset simbol eksternal open-source + simbol vektor tampak atas `bed` & `car` + jenis ruang hunian `bedroom`, `living`, `kitchen`, `garage`, `balcony`).
- `plan_alignment.dart` & `plan_geometry.dart`: Kalibrasi manual arah Utara bebas overflow di lebar `360 dp` (chip `Radius menyatu` dapat digulir, judul ringkas `Arah & posisi peta`, zoom awal `20.6` untuk rumah kecil, badge `ATAS` di luar tepi atas, peringatan sudut terbalik sebagai overlay `Positioned`), 2 mode tempel manual (`Geser & skala` dan `Atur 3 sudut`), tombol bantu OSM opsional, radius peta, dan pembacaan `description`/`widthM`/`lengthM`/`corridors`.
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
- `migrations/202612120007_user_floor_drafts.sql`: Tabel `public.user_floor_drafts` (RLS pemilik + superadmin) dan kebijakan storage `floorplan-drafts/users/<uid>/...` agar draf denah tersimpan ke database sebelum klaim disetujui dan langsung muncul 1-ketuk di halaman Klaim Bangunan.
- `migrations/202612120008_fix_indoor_plans_publish.sql`: Mengamankan trigger `arahin_private.advance_plan_revision()` dengan `SECURITY DEFINER` & `pg_catalog.gen_random_uuid()` agar `UPDATE` lantai terbit tidak pernah gagal izin skema privat.
- `functions/standardize-floorplan/index.ts`: Edge Function multi-key anti rate-limit (RPM/TPM/RPD + auto-endpoint `AQ.`/`AIza`), mendukung mode `standardize`, `recommend` (rumah & gedung publik), dan `voice_search` (resolver suara AI terikat katalog ruang).
- `check_superadmin.sql`, `seed_superadmin.sql`: Cek dan seed peran superadmin target **`otwkeeropa@gmail.com`**.
- `supabase/README.md`: Panduan lengkap urutan migrasi (`0000`..`0007`), konfigurasi Auth Redirect URL, superadmin, serta panduan penyetelan secret `GEMINI_API_KEYS` (Website Dashboard & CLI).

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

### Edit ruang di Mode Pemilik

- Gunakan `compactRoomLabel` dan `roomNumber` di `campus.dart`. ID teknis tetap menjadi identitas pin untuk rute. Nomor tampilan diambil dari kode ruang yang valid atau dari nama.
- Edit dari detail ruang tersimpan lokal per gedung, lantai, dan ID pin. `PlaceMetadataOverrideStore.applyToEditorRow` memasukkan perubahan ke Studio. `finishEditorSave` hanya membersihkan edit yang sudah masuk ke simpanan sukses untuk lantai itu. Penerbitan tetap melalui Studio. Nama bawaan template baru mengikuti perubahan nomor lantai selama sesi pembuatan.
- Pencarian suara memakai katalog aktif. `_publishedFloors` menyimpan lantai terbit selama sesi bila jaringan putus. Daftar kosong yang berhasil dimuat tetap menggantikan salinan lama. Ini belum menjamin akses ke lantai terbit setelah mulai ulang tanpa jaringan.
- Gunakan `TextFormField` untuk input sederhana di dialog. Hindari melepas controller saat `showDialog` selesai karena animasi keluar masih berjalan. Saat memperbarui `FutureBuilder`, gunakan blok di dalam `setState` agar callback tidak mengembalikan `Future`.

### Sudah Terverifikasi
- Analisis Flutter bersih (0 isu). Seluruh **143/143 tes** lulus, termasuk interaksi dialog, Studio, daftar lantai, penyegaran klaim tiruan, pencarian suara, dan pemulihan koneksi.
- [QA Mode Pemilik di Samsung Galaxy A54](QA_PEMILIK_A54.md) membedakan pemeriksaan aplikasi utama dari uji simpan dengan akun dan server tiruan.
- **APK Rilis Universal WhatsApp (Opsi 1):** `build/app/outputs/flutter-apk/ARAHIN-release.apk` dibangun ulang hanya dengan `SUPABASE_URL` & `SUPABASE_PUBLISHABLE_KEY` (terverifikasi 0 kunci Gemini tertanam di APK; folder `build/` tetap di-ignore Git).
- **Supabase Aktif (terverifikasi baca-saja via publishable key sebelumnya):**
  - `buildings` berisi 1 gedung (`its-tower-2`) hingga migrasi `0005`..`0007` dijalankan (klien sudah menampilkan 19 gedung ITS + Rumah Hikari + bangunan custom lokal).
  - `arahin_managed_buildings` mengembalikan `its-tower-2` (klaim `approved` lama sudah ada).
  - Lantai 5 Tower 2 ITS terlihat di aplikasi utama pada 12 Desember 2026. Status lama yang menyebut `indoor_plans` kosong sudah tidak berlaku. Audit ini tidak menulis ke Supabase produksi.
  - Bucket `profile-photos`, `floorplan-drafts`, `floorplan-published` sudah ada (`claim-proofs` dibuat di migrasi `0006`, `user_floor_drafts` di migrasi `0007`).

### Masih Terbuka (Butuh Eksekusi Admin di Supabase Dashboard & Uji Live)
- [ ] Jalankan migrasi `202612110004_claim_draft_and_radius.sql`, `202612110005_campus_buildings.sql`, `202612120006_profiles_and_claim_proofs.sql`, `202612120007_user_floor_drafts.sql`, dan `202612120008_fix_indoor_plans_publish.sql` berurutan di SQL Editor (`postgres`).
- [ ] Pastikan `otwkeeropa@gmail.com` terverifikasi di **Authentication -> Users**, lalu jalankan `check_superadmin.sql` dan `seed_superadmin.sql`.
- [ ] Pastikan `id.arahin.campus://auth/confirm` terdaftar di **Authentication -> URL Configuration -> Redirect URLs**.
- [ ] Pastikan secret `GEMINI_API_KEYS` tersimpan di **Edge Functions -> Secrets** dan deploy ulang [standardize-floorplan/index.ts](supabase/functions/standardize-floorplan/index.ts) (versi terbaru mendukung `standardize`, `recommend`, dan `voice_search`).
- [ ] Uji end-to-end di proyek aktif pada HP fisik: sinkronisasi draf `user_floor_drafts` antar perangkat, konfirmasi email tautan, foto profil + hapus foto, isi profil verifikasi, ajukan klaim + foto bukti kuat + draf 1-ketuk, tinjau di Panel Superadmin, serta CRUD hapus lantai terbit.

---

## 5. Jebakan Teknis yang Pernah Ditemui (Agar Tidak Terulang)

1. **`flutter test` gagal HTTP 403 WebSocket ke `127.0.0.1`:** Disebabkan variabel `http_proxy`/`https_proxy` lokal tanpa pengecualian loopback. Selalu jalankan dengan `NO_PROXY="127.0.0.1,localhost,${NO_PROXY:-}"`.
2. **SDK lokal di mesin pengembangan utama:** Jika `flutter` atau `adb` tidak ada di `PATH`, cek `.pub-cache/toolchain/flutter/bin/flutter` dan `~/Android/Sdk/platform-tools/adb`.
3. **Tes lokasi GPS ditolak `CampusLocation._receive`:** Timestamp GPS di masa depan (`DateTime.now().add(...)`) sengaja ditolak. Gunakan timestamp masa lalu (`now.subtract(...)`) pada tes.
4. **Assertion `ListTile` di dalam kartu kustom:** `ArahinSectionCard` wajib memakai `Material` (bukan `Container`) agar ink splash dan background `ListTile` valid.
5. **Finder widget test setelah overlay aktif:** Teks nomor ruang (seperti `"704"`) sekarang sah muncul di dua tempat sekaligus (pin overlay peta dan `FloorPage`), jadi gunakan `find.descendant` yang spesifik dalam tes.
6. **Stabilitas `FlutterMap` & `MarkerLayer` saat sensor aktif / offline:** Jangan pernah membungkus seluruh `FlutterMap` dengan listener sensor 50 Hz atau meletakkan `Tooltip` (`OverlayPortal`) di dalam `MarkerLayer` tanpa `ValueKey`, karena culling pin tepi dan perpindahan tab dapat memicu error berantai `rendering/object.dart` dan `framework.dart:6286 '_dependents.isEmpty'`. Selalu beri `.timeout(...)` pada seluruh panggilan Supabase agar aksi offline (Rename/Edit/Hapus) tidak macet akibat retry eksponensial `PostgrestBuilder`.
