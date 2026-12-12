<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-full-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/brand/logo-full-light.svg">
  <img alt="ARAHIN Logo" src="docs/brand/logo-full-light.svg" width="320">
</picture>

### Navigasi Luar dan Dalam Gedung (Indoor Wayfinding) Terpadu untuk Kampus, Gedung Publik, dan Hunian di Indonesia

[![Unduh ARAHIN APK](https://img.shields.io/badge/UNDUH_ARAHIN_APK_(ANDROID_v1.0.0)-185640?style=for-the-badge&logo=android&logoColor=white)](https://github.com/HikariReiziq/ARAHIN/releases/latest/download/ARAHIN-release.apk)
[![Halaman Rilis](https://img.shields.io/badge/HALAMAN_RILIS_GITHUB-AE3E15?style=for-the-badge&logo=github&logoColor=white)](https://github.com/HikariReiziq/ARAHIN/releases)

[![Flutter](https://img.shields.io/badge/Flutter-3.50.2-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14.2-0175C2?style=flat-square&logo=dart&logoColor=white)](https://dart.dev)
[![Android](https://img.shields.io/badge/Android-API_37_(JDK_17)-3DDC84?style=flat-square&logo=android&logoColor=black)](https://developer.android.com)
[![Supabase](https://img.shields.io/badge/Supabase-Postgres_%2B_RLS_%2B_Edge-3ECF8E?style=flat-square&logo=supabase&logoColor=black)](https://supabase.com)
[![Gemini AI](https://img.shields.io/badge/Gemini_AI-Multi--Key_Router-4285F4?style=flat-square&logo=google&logoColor=white)](https://ai.google.dev)
[![Tests](https://img.shields.io/badge/Tests-143_Passed-185640?style=flat-square&logo=checkmarx&logoColor=white)](#pengujian-dan-status-verifikasi)

[Unduh APK](#unduh-dan-pasang-apk-android) · [Latar Belakang](#1-latar-belakang) · [Masalah](#2-rumusan-masalah) · [Solusi](#3-solusi-arahin) · [Tech Stack](#4-tech-stack-dan-arsitektur) · [Cara Kerja](#5-cara-kerja-sistem) · [Screenshot](#7-lampiran-screenshot-aplikasi) · [Roadmap](#10-rancangan-ke-depan-roadmap)

</div>

---

## Unduh dan Pasang APK (Android)

> **Tautan cepat:** [**Unduh `ARAHIN-release.apk` (Universal Android · ~94,8 MB)**](https://github.com/HikariReiziq/ARAHIN/releases/latest/download/ARAHIN-release.apk) atau buka [**Halaman GitHub Releases**](https://github.com/HikariReiziq/ARAHIN/releases).

1. Unduh berkas `ARAHIN-release.apk` pada perangkat Android Anda (mendukung arsitektur ARM64, ARMv7, dan x86_64).
2. Buka berkas APK dan izinkan pemasangan dari sumber tidak dikenal (*Install unknown apps*) pada browser atau File Manager.
3. Jalankan **ARAHIN**. Mode offline untuk **Tower 2 ITS (Lantai 6, 7, dan 10)** serta contoh hunian **Rumah Hikari (Lantai 1)** langsung siap dicoba tanpa akun maupun koneksi internet.
4. **Keamanan APK Rilis:** Berkas rilis publik dibangun dengan prinsip *zero embedded AI secrets* (hanya memuat konfigurasi publik Supabase, tanpa kunci Gemini AI tertanam di dalam APK).

---

## Daftar Isi

1. [Latar Belakang](#1-latar-belakang)
2. [Rumusan Masalah](#2-rumusan-masalah)
3. [Solusi ARAHIN](#3-solusi-arahin)
4. [Tech Stack dan Arsitektur](#4-tech-stack-dan-arsitektur)
5. [Cara Kerja Sistem](#5-cara-kerja-sistem)
6. [Fitur Utama yang Sudah Terimplementasi](#6-fitur-utama-yang-sudah-terimplementasi)
7. [Lampiran Screenshot Aplikasi](#7-lampiran-screenshot-aplikasi)
8. [Instalasi, Konfigurasi Supabase, dan Pengembangan Lokal](#8-instalasi-konfigurasi-supabase-dan-pengembangan-lokal)
9. [Struktur Repositori](#9-struktur-repositori)
10. [Rancangan ke Depan (Roadmap)](#10-rancangan-ke-depan-roadmap)
11. [Referensi Riset dan Dokumentasi Proyek](#11-referensi-riset-dan-dokumentasi-proyek)

---

## 1. Latar Belakang

Hampir setiap orang pernah mengalami kebingungan saat mencari ruangan tertentu di bangunan baru yang bertingkat, seperti ruang kuliah atau ruang dosen di kampus, ruang rapat di gedung perkantoran, poli di rumah sakit, hingga kios servis di pusat perbelanjaan. Panduan GPS dan aplikasi peta global seperti Google Maps bekerja sangat baik di jalan raya hingga gerbang atau area parkir, lalu terputus begitu pengunjung melangkah masuk ke dalam gedung.

Riset lapangan navigasi indoor khusus Indonesia rentang publikasi **2022 hingga 2026** (lihat dokumen lengkap [01-riset-lapangan-navigasi-indoor.md](docs/riset-masalah/01-riset-lapangan-navigasi-indoor.md)) memperlihatkan celah cakupan yang nyata:

- **Cakupan peta indoor global di Indonesia masih sangat terbatas:** Google Indoor Live View yang meluas di luar negeri sejak 2023 hingga 2026 belum diumumkan untuk Indonesia, dan portal unggah mandiri Google Indoor Maps tidak lagi dibuka untuk pengelola gedung umum. Sementara itu, Apple Maps Indoor mencatat **0 bandara di Indonesia**, padahal pangsa pasar seluler Indonesia didominasi **Android sebesar 78,68%** (StatCounter, 2026).
- **Skala bangunan bertingkat Indonesia sangat besar:** Indonesia memiliki lebih dari **400 pusat perbelanjaan** (APPBI), sekitar **3.270 hingga 3.327 rumah sakit aktif** (Kemenkes & BPS), sekitar **3.841 perguruan tinggi** (PDDikti & BPS), serta jutaan meter persegi ruang perkantoran bertingkat.
- **Pin peta konvensional hanya berhenti di titik luar bangunan:** Pada gedung multi-lantai dan pusat elektronik strata-title (misalnya ratusan kios di lorong seragam), nomor lantai dan ruang hanya berupa teks bebas alamat tanpa graf rute koridor antar-ruangan.
- **Nilai keselamatan saat kondisi darurat:** Pengenalan struktur lantai, koridor, dan posisi tangga terdekat tidak hanya mempermudah pencarian ruang sehari-hari, tetapi juga krusial pada skenario darurat kebakaran dan evakuasi di gedung bertingkat padat.

Berangkat dari celah nyata tersebut dan konsep awal di [Project_Concept.md](docs/riset-masalah/Project_Concept.md), **ARAHIN** dibangun sebagai jembatan mulus antara peta luar ruangan (*outdoor*) dan denah lantai dalam gedung (*indoor*) yang ringan, ramah perangkat Android kelas menengah, tetap berguna saat sinyal lemah/offline, serta memberdayakan pengelola gedung untuk membuat dan memperbarui denah mereka sendiri.

---

## 2. Rumusan Masalah

| No | Masalah Utama | Bukti Lapangan dan Dampak Terukur (Indonesia 2022-2026) |
| :-: | :--- | :--- |
| **1** | **Terputusnya navigasi luar ke dalam gedung** | GPS melemah dan memantul di dalam gedung bertingkat sehingga peta luar hanya menampilkan pin di tengah bangunan. Studi Manado Town Square (Sampul dkk., 2025, `DOI 10.37905/jjoa.v7i1.33241`) mencatat pengunjung pertama kali memerlukan waktu rata-rata **8 hingga 12 menit lebih lama** untuk menemukan tujuan. |
| **2** | **Keterbatasan papan petunjuk statis dan stres ruang** | Penelitian di kampus PENS, Polinema, dan USK (2022-2023) serta audit rumah sakit di Bandung, Jakarta, Makassar, dan Medan (2023-2026) menemukan penumpukan tanda dan keterbacaan rendah memicu kebingungan. Survei pada 49 penyandang disabilitas non-kasat mata (Harahap dkk., 2026, `DOI 10.22441/sinergi.2026.3.010`) mencatat **61,1%** menunjuk ketiadaan penunjuk arah sebagai pemicu utama stres ruang dan **58,3%** merasa tidak tenang di interior publik. |
| **3** | **Risiko salah jalur saat darurat kebakaran** | Simulasi evakuasi nyata 70 peserta di pusat perbelanjaan Bandung (Syarlianti dkk., 2023, `DOI 10.1080/13467581.2022.2145213`) membuktikan keakraban dengan struktur jalur sirkulasi sangat menentukan ketepatan memilih pintu keluar darurat. |
| **4** | **Ketidakcocokan aplikasi AR berat pada Android populer Indonesia** | Uji perangkat di Universitas Ma Chung (Irawan & Yonathan, 2026, `DOI 10.32664/95x6rf53`) menemukan ponsel populer gagal mengenali ruang pada ARCore SLAM, sedangkan uji BINUS Jakarta (Hidayati dkk., 2026) mencatat kamera AR terus-menerus memicu kelelahan lengan dan beban kognitif tinggi (NASA-TLX 51,48). |
| **5** | **Tidak tersedianya alat pemetaan denah mandiri bagi pengelola gedung** | Pengelola kampus, rumah sakit, perkantoran, hingga pemilik ruko/hunian kesulitan menerbitkan denah lantai yang terpasang akurat di atas peta luar tanpa biaya infrastruktur beacon mahal atau ketergantungan pada portal tertutup. |

---

## 3. Solusi ARAHIN

ARAHIN menjawab kelima masalah di atas melalui pendekatan **peta 2D georeferensi + sensor ringan + AI terikat katalog + studio denah mandiri**:

1. **Integrasi Peta Luar dan Denah Indoor Otomatis Berbasis Radius:**
   Di luar radius bangunan, peta OpenStreetMap hanya menampilkan pin bangunan yang rapi. Saat pengguna masuk ke dalam radius yang ditentukan pengelola (dengan gerbang histeresis anti-kedip `IndoorRadiusGate`), denah lantai langsung menyatu menimpa siluet gedung asli di peta OSM. Untuk bangunan berdekatan (misalnya dua rumah berdampingan), sistem **multi-overlay hibrida** menampilkan seluruh denah dalam radius bersamaan dengan 1 fokus pin aktif agar tidak bertumpuk.
2. **Navigasi Koridor A\* dan Panduan Belok Real-Time Ringan (Tanpa Beban AR Terus-Menerus):**
   Menghitung rute koridor intra-lantai maupun lintas-lantai (melalui lift atau tangga) dengan algoritma A\*, lalu memandu langkah pengguna secara real-time memakai fusi ringan **kompas + sensor langkah (`StepSession`) + proyeksi GPS live**. Instruksi otomatis berganti saat pengguna berbelok (`Belok kiri` -> `Lurus` -> `Sebentar lagi belok` -> `Anda tiba`) tanpa teks mata angin yang membingungkan dan tanpa memaksa pengguna mengangkat kamera terus-menerus.
3. **Pencarian Suara AI (Speech-to-Text Hardened + Anti-Halusinasi):**
   Pengguna cukup menekan ikon mikrofon dan berbicara natural dalam Bahasa Indonesia (contoh: *"saya mau cari ruang dosen Pak Irzal ada dimana"* atau *"arahkan dari kelas 704 ke kelas 701"*). Mesin STT Kotlin native mengadopsi strategi `androidIntentLookup` untuk melewati layanan sistem yang kerap bermasalah di Android 14-16 / Samsung OneUI, sementara resolver 3 lapis mencocokkan nama ruang, nomor ruang, dan deskripsi ruang secara ketat terhadap katalog nyata (menolak ID ruang fiktif / halusinasi AI) dan langsung membuka navigasi melalui tombol **Arahkan ke ruang ini**.
4. **Studio Denah 2D CAD, Template Arsitektural, dan Standardisasi Foto AI:**
   Pengelola atau pemilik bangunan mana pun (kampus, kantor, kost, ruko, maupun rumah tinggal) dapat menaruh pin dan kotak bangunan manual di peta OSM, lalu menyusun denah lewat **Perpustakaan 10 Kategori Simbol** (41 aset vektor/PNG), **8 Template Cetak Biru Arsitektural 2D CAD** (`ArchitecturalFloorplateRenderer`), atau mengunggah foto denah kertas untuk dirapikan **Gemini Vision** dengan router multi-key anti rate-limit (RPM, TPM, RPD). Sebelum simpan, sistem mewajibkan kalibrasi arah Utara dan penyesuaian posisi langsung di atas peta asli.
5. **Integrasi Draf Database ke Klaim 1-Ketuk dan Tata Kelola Superadmin:**
   Denah yang dibuat di Studio langsung tersimpan pada draf akun (`public.user_floor_drafts` + cadangan lokal) dan dapat dilampirkan 1-ketuk di formulir **Ajukan Klaim Bangunan** tanpa repot mengunduh lalu mengunggah ulang berkas PNG. Klaim mensyaratkan kelengkapan profil verifikasi privat, foto bukti kepemilikan/otorisasi, dan minimal 1 denah awal yang ditinjau oleh **Panel Superadmin** sebelum hak penerbitan resmi diberikan.
6. **Arsitektur Offline-First yang Jujur:**
   Denah bawaan **Tower 2 ITS (Lantai 6, 7, dan 10)**, **Rumah Hikari (Lantai 1)**, pencarian ruang (termasuk tombol konfirmasi posisi **Saya di ruang ini**), dan pencocokan suara semantik tetap berjalan penuh tanpa sinyal internet. Jika sensor tertentu (seperti barometer) tidak tersedia pada HP, aplikasi melaporkannya dengan jujur dan tetap menyediakan kendali manual.

---

## 4. Tech Stack dan Arsitektur

### Daftar Teknologi Utama

| Lapisan | Teknologi / Paket | Versi / Spesifikasi | Peran dalam ARAHIN |
| :--- | :--- | :--- | :--- |
| **Framework Mobile** | Flutter & Dart | Flutter `3.50.2` (stable), Dart `^3.14.2` | UI lintas-platform, tema **Warm Paper (GSM 2.0)** lulus kontras WCAG AA |
| **Android Native** | Kotlin + Android SDK | `compileSdk = 37`, JDK `17` | `MainActivity.kt` (SAF PNG export, lifecycle) & `SpeechChannelManager.kt` (STT hardened + fallback `RECOGNIZE_SPEECH`) |
| **Peta & Geospasial** | `flutter_map`, `latlong2`, OpenStreetMap, Overpass API | `flutter_map ^8.4.0`, `latlong2 ^0.10.1` | Peta luar OSM, `RotatedOverlayImage`, ekstraksi poligon bangunan (ENU metric + Convex Hull + Rotating Calipers OBB) |
| **Sensor & Lokasi** | `geolocator`, `permission_handler`, Sensor Native Android | `geolocator ^14.2.0`, `permission_handler ^13.1.1` | GPS presisi, kompas/magnetometer, akselerometer/step counter, barometer (opsional), dan kalibrasi panjang langkah |
| **Backend & Database** | Supabase (`supabase_flutter`) | PostgreSQL + RLS + Auth + Storage + Deno Edge Functions (`^2.18.4`) | Katalog bangunan, klaim & bukti kepemilikan privat, profil verifikasi privat, draf pra-klaim (`user_floor_drafts`), denah terbit (`indoor_plans`), dan RBAC superadmin |
| **Kecerdasan Buatan** | Google Gemini API (AI Studio & Vertex Express) + Offline Fallback | Edge Function `standardize-floorplan` + `GeminiKeyPoolRouter` | Standardisasi foto denah ke JSON geometri, rekomendasi tata letak sesuai siluet bangunan, serta resolver Pencarian Suara AI anti-halusinasi dengan proteksi sliding-window RPM/TPM/RPD |
| **Penyimpanan Lokal** | `shared_preferences`, `flutter_secure_storage` | `^2.5.6`, `^11.2.0` | Cache katalog offline, draf denah perangkat (`PlanLocalDraftStore`), CRUD deskripsi ruang (`PlaceMetadataOverrideStore`), dan simpanan terenkripsi Android Keystore |
| **Komputer Visi (Fondasi)** | `camera`, `google_mlkit_text_recognition`, `image_picker` | `^0.12.2`, `^1.0.3`, `^1.2.4` | Unggah foto bukti/denah, foto profil privat, serta fondasi modul OCR papan ruang untuk fase lanjutan |
| **Pengujian Otomatis** | `flutter_test`, `http/testing` (`MockClient`) | 143 tes unit & widget | Verifikasi routing A\*, navigasi belok, multi-key router, regresi overflow/crash, stabilitas offline, penerbitan `indoor_plans`, CRUD draf, multi-overlay, dan voice AI |

### Diagram Arsitektur Sistem

```mermaid
flowchart LR
  subgraph Client["Aplikasi Android ARAHIN (Flutter 3.50.2 + Kotlin)"]
    UI["Layar Warm Paper (GSM 2.0)<br/>Peta OSM · Direktori · Studio CAD · Voice AI"]
    NavEngine["Mesin Navigasi & Geometri<br/>A* Corridor · Turn Tracker · OBB Footprint"]
    NativeBridge["Kotlin Platform Channels<br/>SpeechChannelManager · SAF Export · Sensors"]
    LocalStore["Penyimpanan Offline-First<br/>Bundled Assets · SharedPreferences · Keystore"]
  end

  subgraph Cloud["Backend Supabase (PostgreSQL + Storage + Edge)"]
    Auth["Supabase Auth<br/>Deep Link Email Confirm"]
    DB["PostgreSQL + Row Level Security<br/>buildings · building_claims · user_profiles<br/>user_floor_drafts · indoor_plans"]
    Buckets["Private & Public Storage<br/>profile-photos · claim-proofs<br/>floorplan-drafts · floorplan-published"]
    EdgeFn["Edge Function: standardize-floorplan<br/>Mode: standardize · recommend · voice_search"]
  end

  subgraph External["Layanan Eksternal"]
    OSM["OpenStreetMap Tiles & Overpass API"]
    Gemini["Gemini API Multi-Key Pool<br/>(RPM / TPM / RPD Failover)"]
  end

  UI --> NavEngine
  UI --> NativeBridge
  UI <--> LocalStore
  NavEngine <--> OSM
  UI <--> Auth
  UI <--> DB
  UI <--> Buckets
  UI --> EdgeFn
  EdgeFn --> Gemini
```

---

## 5. Cara Kerja Sistem

### A. Alur Pengunjung (Pencarian Ruang hingga Tiba di Tujuan)

```mermaid
flowchart TD
  Start(["Buka ARAHIN"]) --> Mode{"Pilih Mode"}
  Mode -->|"Pengunjung (3 Tab)"| Map["Peta OSM Sekitar"]
  Map --> CheckRad{"Masuk Radius Bangunan?"}
  CheckRad -->|"Di luar radius"| PinOnly["Tampil Pin Bangunan<br/>Ketuk pin untuk buka denah"]
  CheckRad -->|"Di dalam radius"| Merge["Denah Menyatu di Atas OSM<br/>(Multi-Overlay Bersamaan + Pill Lantai)"]
  Merge --> Search{"Cara Cari Tujuan"}
  PinOnly --> Search
  Search -->|"Pencarian Suara AI"| Voice["Rekam Suara (STT Hardened)<br/>Resolver 3 Lapis (Edge -> Pool -> Offline)"]
  Search -->|"Direktori / Ketuk Pin"| Floor["Detail Denah Lantai"]
  Voice -->|"Arahkan ke ruang ini"| Floor
  Floor --> Anchor["Tentukan Posisi Awal<br/>(Saya di ruang ini / GPS Proyeksi)"]
  Anchor --> Route["A* Corridor Router<br/>(Intra-lantai / Lintas-lantai via Lift & Tangga)"]
  Route --> LiveNav["Navigasi Belok Real-Time<br/>Kompas + Langkah + GPS<br/>Belok kiri -> Lurus -> Tiba"]
```

### B. Alur Pengelola Gedung, Studio Denah CAD, dan Verifikasi Superadmin

```mermaid
flowchart TD
  Mgr(["Mode Pengelola (4 Tab)"]) --> Pick["Pilih Gedung Kampus atau<br/>Taruh Pin & Kotak Manual di Peta OSM"]
  Pick --> Studio["Studio Denah 2D"]
  Studio --> Source{"Sumber Denah"}
  Source -->|"Template Arsitektural"| CAD["Render Cetak Biru 2D CAD (8 Template)<br/>Sesuai Dimensi Kotak Peta (m x m)"]
  Source -->|"Foto Denah Kertas"| AI["Standardisasi Gemini Vision<br/>(Multi-Key Anti Rate-Limit)"]
  Source -->|"Gambar Manual"| Manual["Drag & Drop 10 Kategori Simbol<br/>+ Multi-Select + Pin & Deskripsi Ruang"]
  CAD --> Align
  AI --> Align
  Manual --> Align
  Align["Wajib Kalibrasi Arah Utara &<br/>Tempel Manual di Atas Kotak Peta + Radius"] --> SaveDraft["Simpan Draf ke Database & Perangkat<br/>(user_floor_drafts -> Langsung Tampil di Peta)"]
  SaveDraft --> Claim["Ajukan Klaim Bangunan<br/>Profil Lengkap + Bukti Kuat + Pilih Draf 1-Ketuk"]
  Claim --> Review{"Tinjauan Panel Superadmin"}
  Review -->|"Disetujui (approved)"| Publish["Terbit ke indoor_plans<br/>Tampil ke Seluruh Pengunjung"]
  Review -->|"Perlu Perbaikan"| SaveDraft
```

### C. Bagaimana Mesin Inti Bekerja di Balik Layar

- **Ekstraksi Bentuk Bangunan (`building_footprint.dart`):** Poligon bangunan dari OSM/Overpass diproyeksikan ke koordinat metrik lokal ENU, dihitung *Convex Hull* dan *Rotating Calipers Oriented Bounding Box (OBB)* untuk memperoleh ukuran riil (`widthM x lengthM`) serta 3 titik jangkar (`topLeft`, `topRight`, `bottomLeft`) agar `RotatedOverlayImage` menempel presisi mengikuti kemiringan gedung asli di peta.
- **Pelacak Belok Real-Time (`indoor_navigation_tracker.dart`):** Membandingkan *heading* kompas ponsel dengan *azimuth* segmen koridor aktif (`±25°` dianggap sejajar/lurus), memajukan progres segmen lewat jumlah langkah (`StepSession`) dan proyeksi GPS jika akurasi memadai, lalu otomatis beralih ke instruksi berikutnya saat mendekati tikungan.
- **Pencarian Suara Anti-Bug & Anti-Halusinasi (`SpeechChannelManager.kt` & `voice_search.dart`):** Pada Android 14-16 (terverifikasi pada Samsung Galaxy A54), layanan default `com.google.android.as` sering menolak aplikasi pihak ketiga dengan `ERROR_CLIENT (5)`. `SpeechChannelManager.kt` secara eksplisit memindai `RecognitionService` terpasang, melewati `com.google.android.as`, memprioritaskan `com.google.android.tts`, menerapkan jeda *cooldown* 220 ms pada *Main Looper* saat teardown, serta menyediakan cadangan otomatis dialog suara sistem `RecognizerIntent.ACTION_RECOGNIZE_SPEECH`. Setiap jawaban AI diverifikasi ketat terhadap katalog ruangan yang ada sehingga mustahil mengarahkan pengguna ke ruang fiktif.

---

## 6. Fitur Utama yang Sudah Terimplementasi

### Mode Pengunjung (Navbar 3 Tab: `Jelajah`, `Direktori`, `Pengaturan`)
- **Onboarding 3 Tahap Adaptif:** Membedakan pengalaman Pengunjung dan Pengelola dengan pagar autentikasi ketat (tamu tidak dapat masuk mode pengelola).
- **Peta Kampus & Bangunan Universal:** Overlay menyatu otomatis saat memasuki radius bangunan, multi-overlay bersamaan untuk bangunan berdekatan, kapsul pemilih lantai vertikal (`10`, `7`, `6`), dan pin ruangan adaptif zoom.
- **Data Bawaan Siap Offline:** **Tower 2 ITS** (Lantai 6 `601-605`, Lantai 7 `701-705` dengan deskripsi *Ruang co-working space dosen* pada 701, Lantai 10 `1001-1020` + koridor & fasilitas), katalog **19 gedung ITS**, serta contoh hunian **Rumah Hikari Lantai 1**.
- **Pencarian Suara AI & Direktori Terpadu:** Mendukung pencarian berbasis nama ruang, fasilitas, deskripsi manual (misalnya nama dosen penghuni ruang), dan rute langsung `"dari X ke Y"`.
- **Navigasi Koridor A\* & Turn-by-Turn:** Pilihan titik awal `Saya di ruang ini` atau proyeksi GPS, dukungan pindah lantai melalui lift/tangga, dan panduan belok real-time.
- **Pemeriksaan Sensor Transparan (`sensor_check.dart`):** Menampilkan status izin lokasi, aktivitas fisik, kompas, akselerometer, dan barometer secara jujur dengan jalur manual penuh.

### Mode Pengelola & Superadmin (Navbar 4 Tab: `Peta`, `Gedung`, `Direktori`, `Pengaturan`)
- **Klaim Bangunan Universal di Luar Kampus:** Taruh pin manual dan atur kotak bangunan (rumah, kost, ruko, gedung publik) langsung di atas peta OSM.
- **CRUD Lengkap Bangunan, Lantai, & Deskripsi Ruang:** Ubah nama/titik/kotak peta dan hapus bangunan langsung dari AppBar `BuildingPlans`, edit/hapus lantai, serta edit deskripsi ruang secara langsung dari kartu ruang.
- **Studio Denah 2D CAD & AI:** 10 kategori simbol (41 aset + simbol tampak atas tempat tidur & mobil), *drag-and-drop*, *snap-to-grid*, *multi-select*, *undo/redo*, 8 template cetak biru CAD rumah & kampus, unggah foto denah + standardisasi Gemini AI multi-key, ekspor PNG opsional (via Android SAF), serta kalibrasi wajib arah Utara dan posisi peta.
- **Integrasi Draf Database ke Klaim 1-Ketuk:** Draf denah tersimpan otomatis di `user_floor_drafts` + perangkat dan muncul langsung di pemilih draf pada formulir klaim.
- **Profil Verifikasi Privat & Panel Superadmin:** Foto profil privat (`profile-photos`), data verifikasi identitas pemilik (no. KTP 16 digit tersamar default), unggah bukti kuat kepemilikan (`claim-proofs`), serta halaman peninjauan terperinci khusus Superadmin.

---

## 7. Lampiran Screenshot Aplikasi

Seluruh tangkapan layar berikut diambil langsung dari perangkat fisik **Samsung Galaxy A54 (`SM-A546E`)** menjalankan build terbaru ARAHIN dengan sistem desain **Warm Paper (GSM 2.0)**.

### A. Pengalaman Pengunjung, Peta Menyatu, dan Navigasi Indoor

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/01-onboarding-visitor.png" alt="Onboarding Mode Pengunjung" width="240" /><br/>
      <sub><b>1. Onboarding 3 Tahap</b><br/>Pengenalan ramah dengan identitas maskot kertas lipat ARAHIN.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/02-multi-overlay-map.png" alt="Multi-Overlay Peta OSM" width="240" /><br/>
      <sub><b>2. Multi-Overlay Dinamis OSM</b><br/>Dua denah berdekatan menyatu bersamaan dengan tombol suara AI.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/03-indoor-navigation.png" alt="Navigasi Koridor Tower 2 ITS" width="240" /><br/>
      <sub><b>3. Navigasi Koridor & Kapsul Lantai</b><br/>Rute A* Lantai 7 Tower 2 ITS, pemilih lantai 10/7, dan HUD arah.</sub>
    </td>
  </tr>
</table>

### B. Pencarian Suara AI, Direktori Gedung, dan Denah Hunian

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/04-voice-search-ai.png" alt="Pencarian Suara AI" width="240" /><br/>
      <sub><b>4. Pencarian Suara AI</b><br/>Mencocokkan deskripsi "co-working space dosen" ke Kelas 701 + tombol rute.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/05-directory-campus.png" alt="Direktori Gedung Kampus ITS" width="240" /><br/>
      <sub><b>5. Direktori Bangunan</b><br/>Daftar 19 gedung kampus ITS dan bangunan tersimpan dengan pencarian cepat.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/09-house-floor-view.png" alt="Denah Hunian Rumah Hikari" width="240" /><br/>
      <sub><b>6. Denah Indoor Universal</b><br/>Tampilan detail lantai hunian dengan pin ruangan dan filter kategori.</sub>
    </td>
  </tr>
</table>

### C. Studio Denah 2D CAD, Kalibrasi Peta, dan Klaim Bangunan 1-Ketuk

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/06-studio-architectural-cad.png" alt="Studio Denah Arsitektural CAD" width="240" /><br/>
      <sub><b>7. Studio Denah 2D CAD</b><br/>Template cetak biru arsitektural (dapur, KM keramik, kamar, carport, teras).</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/07-map-alignment.png" alt="Kalibrasi Arah dan Posisi Peta" width="240" /><br/>
      <sub><b>8. Arah & Posisi Peta</b><br/>Kalibrasi arah Utara, ukuran meter, radius menyatu, dan penempelan manual.</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/08-claim-draft-picker.png" alt="Klaim Bangunan dengan Draf 1-Ketuk" width="240" /><br/>
      <sub><b>9. Klaim Bangunan & Draf 1-Ketuk</b><br/>Bukti kepemilikan + draf tersimpan langsung siap dilampirkan tanpa unggah ulang.</sub>
    </td>
  </tr>
</table>

---

## 8. Instalasi, Konfigurasi Supabase, dan Pengembangan Lokal

### Prasyarat Lingkungan

- **Flutter SDK:** `>= 3.50.2` (stable) dengan **Dart `>= 3.14.2`**
- **Java JDK:** **JDK 17**
- **Android SDK:** `compileSdk = 37`, Platform Tools (`adb`) untuk pengujian perangkat fisik

### Langkah Menjalankan Secara Lokal

```bash
# 1. Clone repositori
git clone https://github.com/HikariReiziq/ARAHIN.git
cd ARAHIN

# 2. Unduh dependensi Flutter
flutter pub get

# 3. Buat file .env di root proyek (diabaikan oleh Git, jangan pernah di-commit)
cat << 'EOF' > .env
SUPABASE_URL=https://PROJECT_REF.supabase.co
SUPABASE_PUBLISHABLE_KEY=sb_publishable_your_key_here
# Opsional khusus R&D lokal (jangan ditanam di APK rilis publik):
# GEMINI_API_KEYS=KEY_UTAMA,KEY_CADANGAN
EOF

# 4. Jalankan di emulator atau perangkat Android
flutter run --dart-define-from-file=.env
```

> **Catatan Mode Offline:** Anda tetap dapat menjalankan `flutter run` tanpa file `.env`. Seluruh fitur peta OSM, denah bawaan Tower 2 ITS (Lantai 6, 7, 10), Rumah Hikari, Studio Denah lokal, dan Pencarian Suara semantik offline tetap berfungsi.

### Konfigurasi Backend Supabase

Panduan teknis lengkap tersedia di [supabase/README.md](supabase/README.md). Ringkasnya:

1. Jalankan 8 berkas migrasi di folder [supabase/migrations/](supabase/migrations/) secara berurutan pada **SQL Editor** Supabase (`0000` hingga `0007`, mencakup katalog gedung, klaim & superadmin, foto profil privat, `indoor_plans`, bukti kepemilikan `claim-proofs`, dan `user_floor_drafts`).
2. Daftarkan Redirect URL `id.arahin.campus://auth/confirm` pada **Authentication -> URL Configuration**.
3. Simpan secret `GEMINI_API_KEYS` (pisahkan multi-key dengan koma) pada **Edge Functions -> Secrets**, lalu deploy [supabase/functions/standardize-floorplan/index.ts](supabase/functions/standardize-floorplan/index.ts).

### Membangun APK Rilis Publik (Aman Tanpa Kunci Gemini)

```bash
# Muat hanya URL & publishable key Supabase dari .env
set -a && . ./.env && set +a

flutter build apk --release \
  --dart-define="SUPABASE_URL=${SUPABASE_URL}" \
  --dart-define="SUPABASE_PUBLISHABLE_KEY=${SUPABASE_PUBLISHABLE_KEY}"

# Hasil universal APK berada di:
# build/app/outputs/flutter-apk/app-release.apk
```

### Pengujian dan Status Verifikasi

```bash
# Analisis statis
flutter analyze

# Pengujian unit dan widget (gunakan NO_PROXY bila ada proxy lokal yang memblokir loopback)
NO_PROXY="127.0.0.1,localhost,${NO_PROXY:-}" no_proxy="127.0.0.1,localhost,${no_proxy:-}" flutter test
```

| Lingkup Pengujian | Status | Ringkasan Bukti |
| :--- | :---: | :--- |
| **Analisis Statis (`flutter analyze`)** | Lulus | `0 issues found` |
| **Tes Otomatis (`flutter test`)** | Lulus | **143/143 tes lulus** (routing A\*, turn-by-turn tracker, footprint OBB, key pool, regresi dialog edit ruang, label pin, pilihan lantai, stabilitas offline & sesi kedaluwarsa, penerbitan `indoor_plans`, CRUD draf, multi-overlay, dan voice AI anti-halusinasi) |
| **Perangkat Fisik Samsung Galaxy A54** | Terverifikasi | [QA Mode Pemilik](docs/QA_PEMILIK_A54.md) mencakup Lantai 5, pencarian suara, dan tiga jalur Studio di aplikasi utama. Uji simpan memakai data tiruan terpisah. |
| **Build APK Rilis Universal (Opsi 1)** | Selesai | `ARAHIN-release.apk` (~94,8 MB), terverifikasi 0 kunci Gemini tertanam |
| **Migrasi `0006` & `0007` + Deploy Edge Function di Server Aktif** | Menunggu Eksekusi Admin | Berkas SQL & Edge Function siap di repositori; perlu dieksekusi di Dashboard Supabase untuk sinkronisasi draf cloud & AI server-side penuh |

---

## 9. Struktur Repositori

```text
ARAHIN/
├── android/
│   └── app/src/main/kotlin/com/fauzan/navbuilding/
│       ├── MainActivity.kt               # Ekspor SAF PNG & wiring channel native
│       └── SpeechChannelManager.kt       # STT Android hardened (androidIntentLookup + fallback dialog)
├── assets/
│   └── arahin/
│       ├── tower2.json                   # Denah & graf koridor Tower 2 ITS (Lt. 6, 7, 10)
│       ├── tower2-l7.png, tower2-l10.png # Peta dasar lantai Tower 2 ITS
│       ├── rumah_hikari.json             # Contoh denah hunian Lantai 1
│       ├── campus_buildings.json         # Katalog 19 gedung ITS berbasis poligon OSM
│       ├── symbols/                      # 41 aset simbol grafis eksternal + LICENSES.md
│       └── banner-*.webp, splash.webp    # Ilustrasi identitas Warm Paper GSM 2.0
├── docs/
│   ├── GSM.md                            # Graphic Standards Manual Edisi 2.0
│   ├── MEMORY.md                         # Konteks arsitektur aktif lintas sesi
│   ├── HISTORY.md                        # Log kronologis keputusan & perubahan (Fase 1-9)
│   ├── brand/                            # Logo SVG (light/dark) & maskot resmi
│   ├── riset-masalah/                    # Riset lapangan Indonesia 2022-2026 & Project Concept
│   └── screenshots/                      # Lampiran tangkapan layar aplikasi (Galaxy A54)
├── lib/
│   ├── main.dart                         # Entry point -> ArahinApp
│   └── arahin/
│       ├── app.dart                      # Shell aplikasi, navbar adaptif, multi-overlay
│       ├── campus_map.dart               # Peta OSM, radius gate, multi-overlay hibrida
│       ├── floor_view.dart               # Tampilan lantai, edit deskripsi ruang, turn-by-turn UI
│       ├── indoor_routing.dart           # Mesin rute koridor A* intra & lintas lantai
│       ├── indoor_navigation_tracker.dart# Pelacak belok real-time (kompas + langkah + GPS)
│       ├── voice_search.dart             # Pencarian Suara AI 3 lapis + VoiceSearchSheet
│       ├── plan_editor.dart              # Studio Denah 2D mobile-first
│       ├── plan_architectural_renderer.dart # Mesin cetak biru arsitektural 2D CAD
│       ├── plan_alignment.dart           # Kalibrasi arah Utara & posisi peta manual
│       ├── plan_templates.dart           # 8 template rumah/kost/kampus adaptif siluet
│       ├── plan_symbols.dart             # Perpustakaan 10 kategori simbol denah
│       ├── plan_drafts.dart              # PlanDraftRepository (DB + lokal) & override ruang
│       ├── plan_ai_standardizer.dart     # Pipeline Gemini Vision standardize & recommend
│       ├── gemini_key_pool.dart          # Router multi-key anti rate-limit (RPM/TPM/RPD)
│       ├── building_footprint.dart       # Geometri poligon OSM, ENU, Convex Hull, OBB
│       ├── manual_building_picker.dart   # Pemilih pin & kotak bangunan universal di OSM
│       ├── my_buildings_page.dart        # Tab Kelola Gedung & CRUD klaim/draf
│       ├── building_plans.dart           # Daftar lantai, CRUD bangunan/lantai, survei
│       ├── claim_building_page.dart      # Formulir klaim + bukti kuat + picker draf 1-ketuk
│       ├── superadmin_review.dart        # Panel verifikasi detail Superadmin
│       ├── user_profile.dart             # Profil verifikasi privat & hapus akun
│       ├── profile_photo.dart            # Avatar privat sinkron & cache
│       ├── management.dart               # Autentikasi email deep link & kontrol sesi
│       ├── onboarding.dart               # Onboarding 3 tahap
│       ├── sensor_check.dart             # Diagnostik sensor & izin transparan
│       ├── settings_page.dart            # Pengaturan kartu grup modern
│       └── brand.dart                    # Palet warna Warm Paper GSM 2.0 & komponen UI
├── supabase/
│   ├── migrations/                       # Migrasi SQL 202612110000 s.d. 202612120007
│   ├── functions/standardize-floorplan/  # Edge Function AI (standardize, recommend, voice_search)
│   └── README.md                         # Panduan setup & deploy backend Supabase
└── test/                                 # 143 tes otomatis unit & widget
```

---

## 10. Rancangan ke Depan (Roadmap)

Pengembangan ARAHIN selanjutnya disusun bertahap berdasarkan kombinasi konsep visi awal ([Project_Concept.md](docs/riset-masalah/Project_Concept.md)), temuan riset lapangan Indonesia, dan kesiapan arsitektur aktif:

### Tahap 1: Jangka Pendek (Stabilitas Produksi & Ekspansi Kampus)
- [ ] **Aktivasi Penuh Backend Cloud:** Menjalankan migrasi `0006` & `0007` serta deploy ulang Edge Function `standardize-floorplan` di server Supabase produksi untuk sinkronisasi draf lintas perangkat dan layanan Voice AI server-side penuh bagi pengguna APK rilis.
- [ ] **Pemetaan Multi-Gedung Kampus & Kalibrasi Langkah Adaptif:** Memperluas denah resmi terverifikasi ke lebih banyak gedung ITS dan melakukan kalibrasi panjang langkah otomatis berbasis survei checkpoint lapangan.
- [ ] **Mode Gelap GSM 2.0 & Dukungan iOS:** Menghadirkan tema gelap kontras WCAG AA setelah pematangan Mode Terang (Warm Paper), serta membangun kompilasi iOS (*Flutter multi-platform*).

### Tahap 2: Jangka Menengah (Computer Vision OCR, Berbagi Tautan, & Evakuasi Darurat)
- [ ] **Auto-Anchor Posisi via Computer Vision OCR (`google_mlkit_text_recognition`):** Memindai papan nama atau nomor ruangan di dinding menggunakan kamera singkat (bukan AR terus-menerus) untuk langsung mengunci posisi awal pengguna secara otomatis pada denah.
- [ ] **Tautan Berbagi Denah & Tujuan (*Shareable Deep Links*):** Menghasilkan tautan singkat berisi gedung, lantai, dan ruang tujuan yang dapat dibagikan lewat **WhatsApp** (menjawab realitas 90,8% penetrasi pengguna WhatsApp Indonesia) sehingga penerima langsung mendapat rute begitu membuka tautan.
- [ ] **Mode Evakuasi Darurat Kebakaran:** Tombol cepat 1-ketuk yang menghitung rute koridor tercepat menuju tangga darurat, pintu keluar gedung, dan titik kumpul terdekat tanpa bergantung pada lift, mendukung kesiapsiagaan bencana di gedung bertingkat.

### Tahap 3: Jangka Panjang (Rekonstruksi Panorama, Aksesibilitas Audio, & Ekosistem Mitra)
- [ ] **Generasi Denah dari Foto/Video Panorama 360°:** Membantu pengelola gedung menghasilkan draf denah lantai sekaligus penandaan pintu masuk ruangan secara semi-otomatis dari rekaman panorama ruangan yang dikaitkan dengan koordinat GPS.
- [ ] **Panduan Suara Turn-by-Turn & Mode Aksesibilitas Disabilitas:** Menambahkan keluaran suara (*Text-to-Speech*) bertahap untuk pengguna tunanetra serta opsi preferensi rute bebas tangga (prioritas lift dan jalur landai/ram) bagi pengguna kursi roda dan lansia.
- [ ] **Panduan AR Ringan Opsional & Portal Analitik Pengelola:** Menyediakan lapisan AR opsional (hanya saat diminta di persimpangan rumit agar hemat baterai dan bebas kelelahan lengan) serta dasbor web bagi pengelola mal, rumah sakit, dan kampus untuk memantau ruangan yang paling sering dicari.

---

## 11. Referensi Riset dan Dokumentasi Proyek

- **Riset Lapangan & Daftar DOI Lengkap (2022-2026):** [docs/riset-masalah/01-riset-lapangan-navigasi-indoor.md](docs/riset-masalah/01-riset-lapangan-navigasi-indoor.md)
- **Konsep Awal Proyek:** [docs/riset-masalah/Project_Concept.md](docs/riset-masalah/Project_Concept.md)
- **Graphic Standards Manual (GSM 2.0):** [docs/GSM.md](docs/GSM.md)
- **Memori Arsitektur Proyek:** [docs/MEMORY.md](docs/MEMORY.md)
- **Riwayat Pengembangan Kronologis:** [docs/HISTORY.md](docs/HISTORY.md)
- **Panduan Backend Supabase:** [supabase/README.md](supabase/README.md)
- **Lisensi Aset Simbol Open-Source:** [assets/arahin/symbols/LICENSES.md](assets/arahin/symbols/LICENSES.md)
