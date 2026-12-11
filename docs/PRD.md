# ARAHIN · PRD versi 1

**Sasaran demo** — Pengunjung yang baru keluar dari lift Tower 2 ITS bisa membuka denah lantai 7, mengenali letak kelas 704 terhadap lorong dan lift, lalu menandai tempat ia berdiri. Alur ini harus bisa diselesaikan saat internet mati dan izin lokasi ditolak.

**Pengguna dan perangkat** — Mahasiswa atau tamu yang mengenal nomor ruang tetapi belum mengenal gedung. Perangkat penerimaan adalah Samsung Galaxy A54 Android. Pilihan lantai dilakukan pengguna. Tinggi lantai, barometer, dan LiDAR tidak diperlukan untuk alur ini.

## Tujuh tujuan dan kriteria penerimaan

| Tujuan | Yang dilihat atau dilakukan pengguna | Cara memeriksa |
|---|---|---|
| Tema | Petunjuk ruang kampus dengan nomor kelas dan nama sisi lift yang sama dengan sketsa | Minta pengunjung menunjuk lift Statistika dan 704 |
| GSM | Arti simbol, warna, tipografi, dan tampilan saat sinyal buruk konsisten | Cocokkan layar dengan [GSM](GSM.md) |
| PRD | Ruang lingkup, sumber ukuran, keputusan peta, dan skenario gagal dapat ditelusuri | Tinjau tabel ini dan lembar uji di bawah |
| Layar utama | Splash Android, Beranda, Peta, Pengaturan dan Cek sensor. Denah terbuka dari Beranda maupun Peta | Mulai dari pemasangan baru dan ulangi dengan mode pesawat |
| Peta dan pin | Peta kampus memakai OpenStreetMap. Denah lokal bisa diperbesar, tempat dapat diketuk atau dipilih dari daftar. Pemilih lantai mengikuti data yang tersedia | Pilih 704, tekan **Saya di ruang ini**, lalu kembali ke Beranda. Pin yang dipilih tetap tercatat selama sesi |
| GPS | Lokasi perangkat memiliki radius ketelitian dalam meter dan umur bacaan. Pengguna bisa mengaktifkan lokasi dari aplikasi | Tolak izin, coba izin perkiraan, kemudian presisi. Denah tetap bisa dibuka pada ketiga keadaan |
| Kompas | Arah hadap HP ketika diam, delapan mata angin, indikator gangguan dan panah pada peta saat data memadai | Hadapkan sisi atas HP ke empat arah yang diketahui. Ulangi dekat lift. Bandingkan dengan orientasi acuan |

Sensor ketiga yang disepakati adalah akselerometer. **Cek sensor** menunjukkan kemiringan HP terhadap permukaan datar. Magnetometer dipakai bersama orientasi Android untuk arah hadap. Posisi luar gedung berasal dari penyedia lokasi Android yang dapat menggabungkan beberapa sumber. Data penerimaan satelit ditampilkan terpisah melalui GNSS Android. [Sensor posisi Android](https://developer.android.com/develop/sensors-and-location/sensors/sensors_position) · [GnssStatus](https://developer.android.com/reference/android/location/GnssStatus)

## Keputusan peta dan data

Flutter menampilkan peta kampus dengan `flutter_map`, posisi dengan `geolocator`, dan sensor Android melalui kanal Kotlin yang sudah ada pada proyek. Repositori awal dipakai kembali atas izin yang disampaikan pemilik proyek kepada mahasiswa. Data dan alur ARAHIN ada di `assets/arahin` dan `lib/arahin`. Data ukuran dan lantai pada prototipe teman disimpan terpisah. [Repositori rujukan](https://github.com/imdfauzan/Fordig-FP)

| Pilihan | Pertimbangan untuk demo |
|---|---|
| **OSM + flutter_map, dipilih** | Memakai peta kampus, gambar denah dan pin terpisah di Flutter. Lantai dapat dibundel dalam APK. Peta luar memakai tile HTTPS dengan identitas aplikasi, atribusi, dan cache bawaan klien. Layanan publik bersifat best effort dan melarang unduhan massal. [Lapisan gambar](https://docs.fleaflet.dev/layers/overlay-image-layer) · [Kebijakan tile](https://operations.osmfoundation.org/policies/tiles/) |
| Google Maps | Ground overlay juga dapat menaruh gambar di atas peta. SDK memerlukan konfigurasi proyek Google Maps Platform. [Ground overlay](https://developers.google.com/maps/documentation/android-sdk/groundoverlay) |
| Mapbox | Image source dan raster layer juga mendukung gambar pada koordinat peta. Perlu token untuk layanan peta Mapbox. [Dokumentasi Flutter Mapbox](https://docs.mapbox.com/flutter/maps/guides/) |

**Cara mempertahankan skala.** Satu ubin berukuran 0,60 m. Sisi 703 menghasilkan 7,57 m, sisi 705 menghasilkan 7,80 m, dan lorong 4,50 m. Total lebar 19,87 m. Panjang lorong 0,13 + 1,00 + 38,40 + 0,15 = 39,68 m. Bidang gambar dibulatkan menjadi **20 × 40 m**, luas 800 m². Pengukuran citra pengguna sekitar 20,06 × 40,05 m dengan poligon 800,96 m². Tinggi 3 m adalah asumsi per lantai. Susunan ruang mengikuti sketsa pengguna. Panjang masing-masing fasilitas dan titik pintu masih memerlukan survei.

**Cara menambah lantai.** Tambahkan gambar ke aset dan satu entri pada `floors` di `assets/arahin/tower2.json`. Isikan nomor, ukuran dalam meter, jalur berkas dan daftar tempat. `xM` diukur ke kanan dari pojok kiri atas sketsa, `yM` ke bawah. ID tempat unik dalam satu lantai. Pemilih lantai dan daftar tempat terbentuk dari berkas tersebut. Pilihan lantai untuk dilihat dan posisi yang pernah dikonfirmasi pengguna memiliki state terpisah. Data demo mencakup lantai 7 dengan 11 tempat.

**Cara memasang overlay.** Titik tengah dari [catatan penyelarasan proyek awal](PunyaTemanSaya_map-alignment.md) dipakai untuk pin gedung dan perkiraan jarak. Untuk mengaktifkan overlay lantai, identifikasi sekurangnya dua titik acuan terpisah pada denah dan di lapangan, turunkan orientasi/skala, lalu periksa sudut atau pintu ketiga yang independen. Catat titik dan selisihnya. Periksa juga sisi Elektro/Statistika untuk menghindari pencerminan. Isi `alignment` dengan koordinat WGS84 `topLeft`, `topRight`, `bottomLeft` dalam urutan [lintang, bujur] dan `verified: true` setelah lolos pemeriksaan. Gambar dan pin memakai transformasi yang sama. Selama `alignment` kosong, peta luar memiliki pin Tower 2 dan denah lokal tersedia penuh. Orientasi atas pada sketsa belum ditetapkan sebagai utara.

## Perilaku saat kondisi berubah

| Kejadian | Respons yang dapat diuji |
|---|---|
| Dekat gedung | Saat Beranda/Peta aktif, izin presisi dan pengaturan otomatis aktif, buka denah setelah dua bacaan berbeda berturut-turut dengan jarak pusat + radius ketelitian ≤ 30 m. Umur tiap bacaan dan jeda antarbacaan maksimal 10 detik |
| Pengguna menekan Kembali | Satu pembukaan per kunjungan. Aktifkan lagi setelah dua bacaan berturut-turut dengan jarak pusat − radius ketelitian > 45 m. Sampel duplikat tidak dihitung. Tombol manual selalu tersedia |
| Ada gedung sebelah atau posisi meloncat | Ambang membatasi pemicu, tetapi kedekatan geografis tidak membuktikan pengguna ada di dalam gedung. Uji positif palsu dari sisi luar. Ambang 30/45 m adalah hipotesis lapangan untuk aplikasi aktif |
| GPS mati, izin ditolak atau selalu ditolak | Tampilkan status dan akses pengaturan. Buka denah manual. Izin lokasi diminta ketika pengguna mengaktifkannya. Pengguna boleh memberi lokasi perkiraan |
| Posisi lama atau terlalu kasar | Tampilkan umur dan radius. Titik lama hilang dari peta setelah 10 detik. Kategori tampilan awal: baik ≤ 10 m, sedang ≤ 30 m, rendah > 30 m. Izin perkiraan diberi label sendiri |
| Kompas terganggu atau sensor tak tersedia | Beri keterangan, sembunyikan panah. Diagnostik memakai utara magnetik. Panah peta memakai koreksi deklinasi Android untuk utara geografis. Arah di denah juga memerlukan orientasi denah terverifikasi |
| Internet putus saat pertama membuka aplikasi | Denah dan direktori dibaca dari APK. Peta kampus dapat kosong sebagian. Tombol denah tetap dapat diketuk |
| Aplikasi masuk latar belakang | Hentikan langganan posisi dan sensor. Pemeriksaan GNSS rinci aktif ketika halaman Cek sensor terbuka dengan izin presisi. Tidak ada pemantauan kedatangan di latar belakang |

Radius merupakan estimasi ketelitian horizontal. Jumlah satelit yang terlihat/dipakai dan C/N₀ rata-rata yang dilaporkan perangkat menggambarkan penerimaan sinyal. Membuka denah offline atau menggunakan masukan manual menyelesaikan tugas pengguna saat sinyal lemah. Keduanya tidak menambah daya sinyal pada antena. [Android Location](https://developer.android.com/reference/android/location/Location#getAccuracy()) · [Android GnssStatus](https://developer.android.com/reference/android/location/GnssStatus#getCn0DbHz(int))

## Dasar pemilihan implementasi

| Sumber yang diperiksa pada 11 Desember 2026 | Dasar pemakaian |
|---|---|
| [flutter_map](https://github.com/fleaflet/flutter_map) · sekitar 3 ribu bintang, 922 fork | Versi terkunci 8.4.0. Mendukung marker, lingkaran meter dan gambar tiga sudut |
| [flutter-geolocator](https://github.com/Baseflow/flutter-geolocator) · sekitar 1,3 ribu bintang, 829 fork | Versi terkunci 14.2.0. Stream posisi, izin presisi dan status layanan sesuai kebutuhan |
| [GPSTest](https://github.com/barbeau/gpstest) · sekitar 2,5 ribu bintang, 433 fork | Pembanding independen untuk uji A54. Catat jumlah satelit dan bacaan sinyal pada tempat/waktu yang berdekatan |

Popularitas adalah indikator pemakaian. Penerimaan proyek ditentukan oleh hasil build, tes, dan perilaku pada A54. Tinjauan Naser dkk. membandingkan beragam pendekatan lokalisasi indoor dan keterbatasannya. Studi Putri dan Sardjono mendukung pengujian petunjuk lokasi terhadap penanda yang benar-benar dilihat pengunjung. Hasil kedua studi belum mengukur Tower 2. [Tinjauan lokalisasi berbasis ponsel](https://doi.org/10.3390/electronics12081814) · [Studi wayfinding Indonesia](https://doi.org/10.24252/nature.v12i2a3)

## Uji perangkat · 11 Desember 2026

Pada Galaxy A54 (SM-A546E, Android API 36), APK terbuka dari keadaan dingin. Saat izin lokasi belum diberikan, pengguna dapat membuka denah L7, memilih pin Kelas 704, menekan **Saya di ruang ini**, dan melihat “Kelas 704 · Lantai 7” di Beranda. Peta kampus memuat tile OSM beserta pin Tower 2 dan atribusinya.

Saat lokasi presisi tersedia, satu cuplikan diagnostik menunjukkan estimasi ±8 m, kemiringan 1°, 24 satelit terpantau dan 18 dipakai, dengan C/N₀ rata-rata 28,9 dB-Hz. Kompas sempat menandai arah sebagai kurang andal. Pada build akhir, layar diagnostik menampilkan **Barat daya · 238°** terhadap utara magnetik, kemiringan 0°, estimasi lokasi ±11 m dan 16 dari 25 satelit dipakai. Nilai tersebut adalah contoh pembacaan A54 selama uji. Uji ketelitian arah terhadap acuan dan uji radius sambil berjalan masih memerlukan survei di gedung.

Versi ini lulus 84 tes Flutter dan 3 tes Kotlin untuk matematika orientasi. Analisis statis terhadap kode dan tes selesai tanpa temuan. Pengujian otomatis mencakup dua sampel GPS untuk membuka denah, penolakan izin, pergantian lantai uji, dan label arah saat kompas kurang andal.

## Penerimaan lapangan

1. Coba A54 di pelataran, dekat pintu, lorong 704, dan depan lift. Catat izin, radius/umur posisi, jumlah satelit terpantau/dipakai, C/N₀, dan apakah denah terbuka. Ulangi satu lintasan mendekat, kembali, menjauh, dan mendekat lagi.
2. Putar HP saat diam, layar menghadap atas. Catat arah acuan, arah aplikasi dan perubahan ketika mendekati logam. Datar lalu miringkan untuk memeriksa akselerometer.
3. Minta tiga pengunjung secara bergiliran menemukan 704 dari lift Statistika dalam mode pesawat. Catat keberhasilan menemukan ruang sebenarnya, waktu, salah pilih lantai/ruang, serta bantuan yang diminta. Target demo awal: ketiganya dapat mengenali 704 dan mengonfirmasi posisinya tanpa bantuan.
4. Cocokkan semua nama ruang dan sisi lorong dengan papan asli. Ukur lokasi pintu, lift, tangga serta titik acuan overlay. Catat penyimpangan sebelum menetapkan orientasi. Kolom hasil lapangan menunggu pelaksanaan di Tower 2.

Tahap berikutnya dapat memakai QR/OCR pada papan sebagai titik awal, lalu graf jalur per lantai setelah posisi pintu lengkap. Suara, AR, pembuatan denah panorama, dan tautan berbagi merupakan pengembangan terpisah. Katalog gedung dan klaim memakai Supabase. Denah bawaan, kalibrasi langkah, dan riwayat survei pengelola berada di perangkat. Permintaan tile peta luar dikirim ke penyedia untuk area yang sedang dilihat.

## Menjalankan proyek

Di Android Studio pada Linux, buka akar proyek dan pilih **ARAHIN Android** pada daftar konfigurasi, lalu tekan **Run**. Konfigurasi Shell Script bawaan menjalankan Flutter dari `flutter.sdk` di `android/local.properties`, atau dari PATH. Jika ada beberapa perangkat, pilih Samsung di terminal.

Untuk menjalankan dari terminal, gunakan Flutter 3.50.2 dan Android SDK dengan platform 37. Jalankan dari akar proyek.

```sh
flutter pub get
flutter analyze lib test
flutter test
flutter run --dart-define-from-file=.env
```

Konfigurasi cloud dan aktivasi superadmin dijelaskan dalam [panduan Supabase](../supabase/README.md).

Perintah `flutter build apk --debug --dart-define-from-file=.env` menghasilkan `build/app/outputs/flutter-apk/app-debug.apk`. ID aplikasi demo adalah `id.arahin.campus`.
