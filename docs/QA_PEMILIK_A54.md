# QA Mode Pemilik Gedung, 12 Desember 2026

Samsung Galaxy A54 (SM-A546E), Android SDK 36, skala huruf 1,1. Pemeriksaan dibatasi pada temuan Mode Pemilik. Audit Pengunjung dan pengujian penuh Superadmin ditunda.

## Temuan dan hasil uji ulang

| Prioritas | Gejala sebelum perbaikan | Hasil setelah perbaikan |
| --- | --- | --- |
| P0 | Mengetik lalu menutup dialog edit ruang memicu layar merah. Simpan dengan keyboard terbuka gagal 3 dari 3 kali di A54 uji. Menyembunyikan keyboard lebih dulu juga gagal. | Simpan berulang dan Batal berhasil pada A54 uji. Tes widget juga mencakup tombol Kembali dan animasi penutupan. |
| P0 | Konfirmasi akun menggunakan controller yang dilepas sebelum dialog selesai menutup. | Input kini dikelola oleh kolom formulir. Identitas sesi diperiksa kembali. Alur ini tidak diuji ulang di HP atas permintaan pemilik akun. |
| P1 | Pin kelas menampilkan ID template atau angka waktu pembuatan. | Nomor ruang diambil dari kode yang valid atau nama. Pada template baru, mengubah lantai 1 ke 5 menyesuaikan nomor bawaan tanpa menimpa label manual. |
| P1 | Setelah dialog pencarian suara ditutup, peta kembali dari Lantai 5 ke 7 dalam 3 dari 3 percobaan. Keluar dari daftar lantai juga pernah memicu gejala ini. | Pencarian memakai katalog aktif. Tes menyimulasikan koneksi putus dan respons sukses dengan daftar kosong secara terpisah. |
| P1 | Nama yang diubah dari denah berbeda dari nama saat membuka Studio melalui Edit, Edit denah Lt. 5, atau Kelola. | Di A54 uji, nama 501C tetap terlihat setelah aplikasi dimulai ulang, di ketiga jalur Studio dan pencarian Direktori. Pencarian suara dengan masukan teks juga menemukan nama 501Z setelah simpan draf. |
| P1 | Draf berhasil disimpan, tetapi muncul pesan gagal saat kembali ke daftar lantai. | Log A54 menunjukkan callback `setState` mengembalikan `Future`. Setelah perbaikan, draf 501R tampil di daftar dan peta tanpa pesan gagal. Tes juga memeriksa penyegaran daftar klaim tiruan dan tombol coba lagi saat memuat denah. |
| P1 | Masuk dari Direktori dapat menawarkan penerbitan tanpa memeriksa status klaim gedung. | Tes dengan server tiruan memeriksa akses draf saat klaim masih menunggu dan izin terbit ketika klaim disetujui. |
| P2 | Kapsul lantai menutupi bagian denah dan label fasilitas Lantai 10 bertumpuk. | Kapsul ditempatkan di luar area denah. Pada lantai padat, fasilitas memakai ikon dengan nama lengkap untuk pembaca layar. Tampilan diperiksa di A54 dan tes geometri 360 dp. |

## Pemeriksaan aplikasi utama setelah pemasangan

- APK debug dipasang lewat `adb install -r`. SHA-256 paket di HP sama dengan APK hasil build. Sesi pengelola tetap aktif.
- Lantai 5 tetap dipilih setelah tiga kali buka-tutup pencarian suara dan satu kali membuka daftar lantai dari Direktori lalu kembali. Tidak ada pin berawalan `tpl_` pada denah dan peta yang diperiksa.
- Tombol Edit, Edit denah Lt. 5, dan ikon pensil di Kelola membuka Studio dengan nomor yang sama seperti denah. Data lama masih memuat Kelas 501 dan Ruang 501, sehingga dua pin berbeda menampilkan 501. Empat label lain bernomor 102 sampai 105. Tidak dilakukan penomoran ulang pada data lama.
- Peralihan Lantai 5 ke 10 lalu kembali ke 5 berhasil. Logcat yang difilter untuk proses aplikasi utama tidak menemukan galat Flutter, kegagalan pemrosesan denah, atau crash Android pada pemeriksaan tersebut.
- Dua putaran akhir tes lokal masing-masing lulus 143/143. Analisis Flutter bersih. APK debug dan rilis hanya menerima dua konfigurasi publik Supabase. Audit arsip tidak menemukan kunci Gemini. Konfigurasi Gradle saat ini menandatangani APK rilis dengan kunci debug.

## Batas bukti

- Di aplikasi utama sebelum perubahan, 20 pergantian lantai dan 20 perpindahan tab berhasil. Rute antarruang Lantai 5 bisa dibalik, dimulai, dilanjutkan, dan dihentikan. Penghitungan langkah bisa dimulai dan dihentikan.
- Pengujian mengetik, menyimpan, dan mengubah draf di HP memakai paket terpisah `id.arahin.campus.audit`, akun simulasi, lokasi uji, dan respons HTTP tiruan. Tidak ada penghapusan akun, penerbitan, atau perubahan data produksi.
- Edit ruang dari denah tersimpan di perangkat. Untuk membagikannya, pemilik dengan klaim disetujui tetap perlu menerbitkan melalui Studio. Nomor ruang yang sudah ada tidak diganti otomatis.
- Pengujian pencarian berfokus pada katalog, input teks, dan pemilihan lantai. Kualitas pengenalan ucapan, AI daring, perubahan klaim, serta sinkronisasi lintas perangkat belum diuji pada server aktif dalam putaran ini.
