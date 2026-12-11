# ARAHIN · Graphic Standard Manual (Edisi 2.0)

Dokumen ini menjadi panduan visual dan interaksi utama aplikasi **ARAHIN** (navigasi kampus luar dan dalam gedung). Arah desain memadukan kehangatan ilustrasi kertas berlapis (*warm paper-craft editorial*) dengan antarmuka peta mengambang modern yang ringan, jelas, dan nyaman dipakai satu tangan di ponsel Android.

## 1. Arah Desain dan Prinsip Visual

- **Karakter visual:** Hangat, ramah mahasiswa, terstruktur, dan tegas dalam hierarki. Permukaan kertas krem hangat memberi ruang napas bagi peta, ilustrasi maskot, dan badge ruangan agar langsung terbaca di luar maupun dalam ruangan.
- **Dial desain:** Energi 2 (hidup dan mengundang tanpa berlebihan), Ritme 2 (konsisten dengan variasi hierarki antar layar), Gerak 2 (transisi halus yang memandu fokus tanpa animasi berulang tanpa henti).
- **Motif identitas:** Lipatan kertas berlapis, garis jalur putus-putus jingga dari maskot ARAHIN, kartu putih membulat dengan tepi halus, dan kontrol peta mengambang (*floating search pill*, *floating floor switcher*, dan kartu bawah gedung).
- **Kejujuran data:** Setiap angka yang tampil (jarak GPS, akurasi meter, jumlah lantai, status klaim, atau langkah survei) berasal dari data nyata perangkat atau server. Tidak ada rating bintang fiktif, jumlah pengunjung palsu, atau label kosong.

## 2. Identitas Merek dan Maskot

Logo ARAHIN menyatukan huruf **A** dengan dua bidang miring menyerupai lipatan denah yang mengarah ke atas. Ikon peluncur Android memakai marka putih kertas di atas bidang hijau hutan `#185640`.

- [Marka SVG](brand/logo-mark.svg) · [Logo latar terang](brand/logo-full-light.svg) · [Logo latar gelap](brand/logo-full-dark.svg) · [Pratinjau logo](brand/logo-variants.png)
- [Maskot transparan](brand/maskot-peta.webp) · [Pratinjau splash Android](brand/splash-android.png)

Maskot ARAHIN adalah karakter denah lipat bertopi penunjuk arah hijau hutan dengan jalur putus-putus jingga di sisi lipatan kirinya dan sepatu jingga. Setiap tahap penting memakai adegan ilustrasi kampus kertas yang berbeda agar perjalanan pengguna terasa hidup:

- Salam pembuka & Pengunjung: [banner-welcome.webp](../assets/arahin/banner-welcome.webp)
- Pemilihan peran: [banner-roles.webp](../assets/arahin/banner-roles.webp)
- Pengelola gedung: [banner-manager.webp](../assets/arahin/banner-manager.webp)
- Persiapan sensor & izin: [banner-sensors.webp](../assets/arahin/banner-sensors.webp)
- Masuk akun: [banner-login.webp](../assets/arahin/banner-login.webp)
- Daftar akun: [banner-register.webp](../assets/arahin/banner-register.webp)
- Pengaturan: [banner-settings.webp](../assets/arahin/banner-settings.webp)

## 3. Sistem Warna (Mode Terang Warm Paper)

Palet aktif dibatasi pada 2 warna inti, 1 warna aksen terarah, dan warna fungsional posisi agar tampilan tetap tenang, kontras tinggi (WCAG AA >= 4.5:1), dan tidak penuh warna acak.

| Peran Warna | Kode Hex | Penggunaan |
| :--- | :--- | :--- |
| Kertas Hangat (*Canvas*) | `#FAF6F0` | Latar utama layar agar mata nyaman dan kartu putih terlihat menonjol |
| Permukaan Kartu (*Surface*) | `#FFFFFF` | Kartu grup Pengaturan, kartu peran, bottom sheet gedung, dan bilah mengambang |
| Garis Halus (*Outline*) | `#E5DFD5` | Pemisah tipis antar kartu dan garis tepi input agar struktur rapi tanpa bayangan berat |
| Hijau Hutan (*Primary*) | `#185640` | Logo, tombol aksi utama, status aktif/siap, pin gedung terkelola, dan switch aktif |
| Mint Lembut (*Primary Container*) | `#E4F2EB` | Wadah ikon aktif, indikator tab aktif, dan badge status siap |
| Terakota Hangat (*Accent*) | `#AE3E15` | Aksi kunci selektif, posisi manual terkonfirmasi, pin aktif, dan status butuh perhatian |
| Aprikot Lembut (*Accent Container*) | `#FEF2EB` | Wadah sorotan aksen dan badge peringatan izin yang perlu diaktifkan |
| Tinta Hutan (*Ink*) | `#132A22` | Judul layar, nomor ruangan, label utama (kontras > 12:1 di atas kertas hangat) |
| Tinta Sekunder (*Muted Ink*) | `#4E635B` | Subjudul, penjelasan singkat, metadata lantai dan jarak (kontras > 5.5:1) |
| Biru Posisi (*GPS Blue*) | `#1E60A8` | Titik dan panah GPS perangkat beserta lingkaran akurasi transparan |

## 4. Tipografi, Radius, dan Target Sentuh

- **Font:** Roboto sistem Android dengan bobot tegas untuk judul (`w700` sampai `w800`) dan keterbacaan penuh saat pengguna memperbesar ukuran huruf sistem.
- **Skala huruf inti:** Judul onboarding `26–28 sp` tebal, judul layar `20–22 sp` tebal, judul kartu `16–17 sp` semibold, isi `14–15 sp` regular, label pin denah `12–13 sp` semibold.
- **Radius bertingkat yang disengaja:**
  - `24 dp`: Bottom sheet, kartu hero, dan panel mengambang utama.
  - `20 dp`: Kartu grup Pengaturan, kartu pilihan peran, dan banner ilustrasi.
  - `14 dp`: Tombol utama/sekunder, bidang teks, dan kartu ringkas.
  - `12 dp`: Wadah ikon squircle (`38x38 dp`) pada baris Pengaturan dan cek sensor.
  - `999 dp`: Khusus pil pencarian mengambang, pil status singkat, dan switch.
- **Target sentuh:** Semua tombol, item navbar, pin gedung, dan chip aksi wajib memiliki area sentuh minimal `48x48 dp` dengan jarak antar kontrol minimal `8 dp`.

## 5. Pola Setiap Layar Utama

### A. Pembuka 3 Tahap (Onboarding)
1. **Tahap 1 (Salam Pembuka):** Menampilkan logo dan ilustrasi maskot ARAHIN, sambutan hangat tentang navigasi kampus luar-dalam gedung, indikator titik langkah, dan CTA spesifik *"Pilih peran"*.
2. **Tahap 2 (Pilih Mode):** Dua kartu visual besar yang mudah diketuk: **Pengunjung Kampus** dan **Pengelola Gedung**, masing-masing menjelaskan manfaat intinya dalam satu kalimat singkat.
3. **Tahap 3 (Ringkasan Kemampuan Mode):** Menampilkan ilustrasi dan daftar 3 kemampuan nyata sesuai mode yang dipilih. Memilih masuk ke **Pengelola Gedung** tetap memeriksa sesi login aktif agar tamu tidak dapat membuka ruang kerja pengelola tanpa autentikasi.

### B. Navigasi Bawah (Navbar Adaptif)
- **Mode Pengunjung (3 tab):**
  1. **Jelajah:** Peta kampus penuh layar dengan *floating search bar* di atas, tombol cepat GPS dan status sensor, serta kartu bawah gedung terdekat/terpilih.
  2. **Direktori:** Pencarian gedung dan ruang lintas lantai, akses cepat daftar lantai, dan pengingat posisi terakhir yang dikonfirmasi.
  3. **Pengaturan:** Pengaturan modern berbasis kartu grup.
- **Mode Pengelola Gedung (4 tab):**
  1. **Peta:** Peta kampus dengan pin status klaim gedung (*Sudah dikelola*, *Menunggu*, *Belum diklaim*) dan akses cepat klaim/kelola dari pin.
  2. **Studio:** Pusat kerja pengelola berisi status klaim gedung, tombol buat/kelola denah dan lantai, survei checkpoint, serta pintasan **Tinjau klaim gedung** khusus akun superadmin.
  3. **Direktori:** Pratinjau pencarian gedung dan ruang sebagaimana dilihat pengunjung.
  4. **Pengaturan:** Profil akun, foto profil, ganti mode, navigasi, perangkat, dan pengaturan AI perapi denah.

### C. Layar "Sebelum Membuka Denah" (Persiapan Izin & Sensor)
- Menggantikan daftar teks panjang dengan **Kartu Ringkasan Kesiapan** (ilustrasi maskot kompas + indikator jumlah akses siap dari 3 akses utama).
- **Kelompok Akses yang Bisa Diaktifkan:** 3 kartu interaktif (*Layanan Lokasi GPS*, *Izin Lokasi*, *Aktivitas Fisik*) dengan ikon squircle, pil status berwarna (*Siap* hijau atau *Perlu izin* jingga), dan aksi 1 ketuk.
- **Kelompok Perangkat Keras Sensor:** Chip ringkas untuk Kompas, Orientasi, Akselerometer, Detektor Langkah, dan Barometer dengan penjelasan ramah bila sensor tidak ada di perangkat agar pengguna tetap percaya diri membuka denah manual.

### D. Halaman Pengaturan
- Mengadaptasi kerapian kartu putih berlapis di atas latar krem hangat:
  - **Kartu Profil di atas:** Avatar bundar, email atau status tamu, pil peran nyata, dan aksi masuk ke pengelolaan akun.
  - **Dua kartu aksi cepat sejajar:** Pergantian mode tunggal (Pengunjung <-> Pengelola) dan pintasan utama sesuai peran (Cek Sensor / Studio Denah / Tinjau Klaim).
  - **Grup kartu terpisah:** *Navigasi dan peta*, *Perangkat dan izin*, serta *Studio dan AI* (khusus pengelola), setiap baris diawali badge ikon squircle `38x38 dp` dan diakhiri switch hijau atau panah chevron halus.

### E. Studio Denah 2D dan Standardisasi AI
- Terinspirasi ergonomi editor 2D ProcessOn dan Coohom yang ditata ulang untuk layar ponsel (*mobile-first*):
  - Kanvas interaktif di area utama dengan grid bantu (fungsional untuk snap-to-grid), zoom/geser dua jari, Undo/Redo, serta inspektor ukuran, rotasi, dan label elemen terpilih.
  - **Perpustakaan Grafik 10 Kategori** (bisa dicari, ditarik ke kanvas, atau ketuk-lalu-tempel) dalam bottom-sheet di layar sempit dan sidebar di layar lebar: *Dinding & Struktur*, *Pintu & Jendela*, *Dapur & Kamar Mandi*, *Dalam Ruangan*, *Bentuk Jalan*, *Lalu Lintas*, *Logo Penting*, *Plang*, *Teks*, dan *Pin Ruangan*.
  - **Wajib Minimal 1 Lantai Saat Klaim:** Pengajuan klaim gedung menyertakan minimal satu lantai denah (dibuat mandiri di studio atau diunggah lalu dirapikan AI Gemini ke elemen vektor kanvas standar ARAHIN). Superadmin dapat melihat pratinjau denah awal sebelum menyetujui klaim.
  - **Render & Ekspor:** Tombol *Render dan pratinjau* menghasilkan PNG bersih tanpa grid editor, dapat disimpan dengan nama berkas pilihan pengguna, lalu dipasang ke peta lengkap dengan radius tampil.

### F. Peta Indoor Berbasis Radius dan Pin Ruangan
- **Di luar radius gedung** (atau saat GPS mati/basi): peta luar **tidak** menampilkan hamparan denah; hanya menampilkan **Pin Gedung** agar peta tetap bersih. Mengetuk pin langsung membuka pratinjau/daftar lantai denah.
- **Di dalam radius gedung** (diatur oleh pengelola dalam satuan meter, default `25 m`, dengan histeresis `+5 m` agar tidak berkedip): denah lantai aktif **menyatu langsung ke peta luar**, menampilkan **pin ruangan interaktif berkategori** (warna dan ikon konsisten untuk Kelas, Lab, Lift, Tangga, Toilet, Keluar/Darurat, dan Fasilitas) serta **pemilih lantai mengambang** di sisi peta.
- **Layar Denah Penuh:** Menyediakan filter kategori cepat, daftar tempat aksesibel, penanda posisi manual (*Saya di ruang ini*) berwarna jingga terakota, dan penanda perkiraan GPS berwarna biru bila denah telah terpasang pada peta.
