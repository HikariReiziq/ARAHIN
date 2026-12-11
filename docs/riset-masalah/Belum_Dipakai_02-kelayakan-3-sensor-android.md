# Pemetaan Kelayakan 3 Sensor Android di Pasar dan Gedung Indonesia

Dokumen ini memetakan kewajiban tugas proyek akhir mata kuliah Pemrograman Mobile yaitu memanfaatkan **3 sensor yang pernah dipelajari dengan wajib menyertakan GPS sebagai salah satu dari 3 sensor tersebut** terhadap bukti pengujian sensor di institusi Indonesia rentang 2022 sampai 2026 serta realitas perangkat keras ponsel Android yang beredar di Indonesia pada 2024 hingga 2026. Tujuannya agar rancangan aplikasi memiliki fungsi yang realistis untuk pencarian lokasi spesifik di dalam gedung maupun mode darurat kebakaran, tanpa gagal saat diuji langsung di perangkat mahasiswa.

## 1. Realitas Pasar Perangkat Android di Indonesia 2024 hingga 2026

Pemilihan sensor tidak cukup melihat teori dari slide, melainkan wajib menyesuaikan spesifikasi ponsel yang benar-benar dipakai masyarakat dan mahasiswa Indonesia:

- **Dominasi Android**: StatCounter Oktober 2026 mencatat pangsa pasar seluler Indonesia sebesar **78,68 persen Android** dibanding **21,28 persen iOS**. Aplikasi yang hanya stabil di perangkat premium iOS akan gagal melayani mayoritas pengguna Indonesia.
- **Dominasi kelas pemula dan menengah**: laporan IDC Indonesia 2024 mencatat harga jual rata-rata ponsel di Indonesia sebesar 195 dolar AS atau sekitar Rp 3,1 juta. Data Omdia 2025 menempatkan lima merek teratas pada Xiaomi 19 persen, Transsion 18 persen, Samsung 17 persen, OPPO 16 persen, dan vivo 15 persen, sementara laporan Counterpoint awal 2026 mencatat segmen premium di atas 600 dolar AS tetap minoritas sekitar 8 persen.
- **Dampak langsung ke ketersediaan sensor**: audit spesifikasi 2023 hingga 2026 menunjukkan model terlaris di Indonesia seperti Samsung Galaxy A15 sampai A56 versi internasional, Xiaomi Redmi 13C, Redmi Note 13 dan 14, OPPO A60, vivo Y28, serta Infinix Note 40 dan 50 **tidak dilengkapi sensor barometer fisik** sehingga `TYPE_PRESSURE` bernilai `null`. Pengujian lokal di UKDW Yogyakarta oleh Nendya, Mahastama, dan Setiadi tahun 2023, DOI 10.1109/ICE-SMARTECH59237.2023.10461972, bahkan menemukan sebagian ponsel Android kelas bawah pengguna Indonesia tidak memiliki sensor magnetometer. Pengujian Universitas Ma Chung Malang oleh Irawan dan Yonathan tahun 2026, DOI 10.32664/95x6rf53, juga mendapati Realme 5 Pro dan Xiaomi 14T gagal mengenali ruang pada ARCore SLAM sampai peneliti terpaksa beralih ke iPhone 14.

## 2. Evaluasi Objektif Setiap Sensor Kuliah Berdasarkan Uji Lapangan Indonesia 2022 hingga 2026

| Sensor dari Materi Kuliah | Status Ketersediaan di Ponsel Android Indonesia | Temuan Uji Lapangan Indonesia 2022 hingga 2026 | Peran Realistis yang Disarankan |
| :--- | :--- | :--- | :--- |
| **GPS** melalui `LocationManager` wajib | Hampir 100 persen tersedia di seluruh ponsel Android | Penelitian di PENS Surabaya oleh Suryawati dkk. 2023, Polinema Malang oleh Khairy dkk. 2023, ITS Surabaya oleh Asmara dan Fabroyir 2023, serta STIKOM Bali oleh Liandana dkk. 2022 seluruhnya mengonfirmasi GPS melemah dan tidak akurat untuk posisi ruangan maupun lantai di dalam gedung bertingkat | **Sangat layak untuk luar gedung hingga transisi masuk**: memandu menuju gedung dan mendeteksi kedatangan otomatis pada area gedung target atau geofence untuk memuat katalog lantai dan zona secara lokal dari SQLite |
| **Accelerometer dan Step Counter atau Step Detector** | Accelerometer hampir 100 persen tersedia; Step Counter tersedia luas pada Android modern | Di Universitas Indonesia Depok, Dwijaksara dkk. 2024, DOI 10.1109/ICICYTA64807.2024.10913288, membuktikan PDR ponsel mandiri kalah akurat **55,6 persen** dibanding PDR yang direset Wi-Fi. Di ITB STIKOM Bali, Liandana dkk. 2022, DOI 10.1109/ICORIS56080.2022.10031335, menemukan sudut pegang ponsel memengaruhi akurasi deteksi langkah dan tetap butuh titik awal manual atau QR | **Sangat layak untuk estimasi jarak segmen pendek**: menghitung langkah relatif antar patokan seperti dari eskalator ke blok tujuan sejauh 15 hingga 30 meter, lalu direset pada setiap patokan agar penyimpangan tidak menumpuk |
| **Gyroscope atau Rotation Vector** | Tersedia luas pada ponsel menengah, sebagian ponsel sangat murah memakai versi virtual | Berguna mendeteksi kecepatan rotasi sumbu Z atau yaw untuk mengenali belokan kiri dan kanan secara relatif di dalam koridor sebagaimana dicatat materi kuliah sensor, tetapi tetap mengalami drift sudut jika dipakai terus-menerus tanpa reset | **Layak untuk deteksi belokan relatif dan stabilisasi arah**: membantu mengetahui saat pengguna berbelok di persimpangan lorong atau tangga tanpa bergantung penuh pada medan magnet gedung |
| **Magnetic Field atau Kompas Digital** | Mayoritas menengah punya, tetapi absen pada sebagian ponsel entry-level menurut UKDW 2023 | Rentan terganggu rangka baja gedung beton, eskalator, lift, kabel listrik, dan rak perangkat di pusat elektronik. Juga wajib menyediakan pengecekan `null` dan pesan fallback sesuai materi kuliah | **Layak jika disertai deteksi anomali magnetik**: memberi petunjuk orientasi kasar saat medan magnet stabil dan menampilkan peringatan gangguan magnetik ketika pembacaan menyimpang, bukan memaksa panah yang menyesatkan |
| **Ambient Light Sensor** | Hampir selalu tersedia | Tidak memberi posisi ruangan secara langsung, tetapi dapat membedakan transisi ruang terang luar gedung ke koridor dalam serta mendukung mode tampilan kontras tinggi saat pencahayaan redup atau berasap | **Opsional bernilai praktis**: mendukung perpindahan otomatis mode tampilan terang dan gelap serta membantu deteksi kontras ruangan redup, termasuk saat kondisi darurat mati lampu atau asap pada skenario kebakaran |
| **Proximity Sensor** | Hampir selalu tersedia | Hanya mengembalikan kondisi biner dekat dan jauh terhadap layar | Kurang relevan untuk navigasi rute; lebih tepat sebagai fitur sekunder proteksi layar saat ponsel dimasukkan ke saku |
| **Pressure atau Barometer** | **Mayoritas tidak ada** di ponsel kelas pemula dan menengah Indonesia | Tidak tersedia pada seri terlaris Android Indonesia 2023 hingga 2026 serta rentan bias perangkat dan perubahan tekanan ruangan ber-AC | **Hindari sebagai syarat inti wajib**: cukup dijadikan fitur bonus opsional apabila `getDefaultSensor` tidak bernilai `null`, dengan pilihan lantai manual sebagai jalur utama |

## 3. Batasan Infrastruktur Tambahan Berdasarkan Uji Indonesia

Untuk proyek mata kuliah, penting juga menghindari rancangan yang menuntut perangkat keras gedung mahal di luar kendali mahasiswa:

- **BLE Beacon**: uji di BINUS Jakarta oleh Riady dan Kusuma tahun 2022, DOI 10.1016/j.jksuci.2021.09.005, membutuhkan **23 unit BLE beacon** hanya untuk satu ruangan kantor berukuran 12 kali 19 meter atau 228 meter persegi demi mencapai error rata-rata 1,12 meter. Uji ITB Bandung oleh Baejah dkk. tahun 2024, DOI 10.1109/ACCESS.2024.3490608, serta Universitas Malikussaleh Aceh oleh Pujianto dkk. tahun 2026, DOI 10.1109/ABC68169.2026.11567058, menunjukkan sistem BLE efektif pada ruang terbatas seperti klinik atau panti tetapi membutuhkan pemasangan dan pemeliharaan fisik di setiap ruangan.
- **Wi-Fi RSSI Fingerprinting**: uji lantai 7 Polinema Malang oleh Noprianto dkk. tahun 2024, DOI 10.28932/jutisi.v10i1.7277, mencatat akurasi klasifikasi ruang sekitar **79 persen**, sedangkan uji ruang kantor Universitas Andalas Padang oleh Aisuwarya dkk. tahun 2023, DOI 10.1109/ICCoSITE57641.2023.10127734, mencapai 2,37 meter tetapi hanya pada gedung kantor yang titik akses Wi-Fi-nya sudah dipetakan sebelumnya.
- **AR Kamera dan Visual SLAM**: uji Universitas Ma Chung tahun 2026 gagal di Android populer, uji Polinema Malang oleh Khairy dkk. tahun 2024, DOI 10.1109/CENIM64038.2024.10882820, mengingatkan koridor bertingkat yang tampilannya seragam membingungkan visual SLAM, dan uji BINUS Jakarta tahun 2026 membuktikan mengangkat ponsel terus-menerus memicu kelelahan lengan.

## 4. Rekomendasi Kombinasi 3 Sensor yang Paling Stabil dan Jujur untuk Proyek Akhir

Agar memenuhi syarat 3 sensor kuliah termasuk wajib GPS, berjalan lancar di hampir semua ponsel Android Indonesia, dan selaras dengan dua kebutuhan utama yaitu **kemudahan mencari lokasi spesifik indoor sehari-hari** sekaligus **mode cepat penunjuk jalur keluar saat darurat kebakaran**, berikut dua opsi kombinasi paling realistis:

### Opsi Utama yang Paling Kuat: GPS + Accelerometer atau Step Counter + Gyroscope atau Magnetic Field

1. **Sensor 1 wajib GPS**: mendeteksi lokasi gedung secara otomatis saat pengguna tiba di area mal, kampus, atau perkantoran melalui radius koordinat gedung, lalu memuat data lantai, blok, tujuan spesifik, serta daftar tangga dan pintu keluar darurat dari basis data lokal `SQLite` tanpa harus bergantung pada internet di dalam basemen.
2. **Sensor 2 Accelerometer atau Step Counter**: melacak kemajuan langkah kaki pada segmen pendek antar patokan, misalnya berjalan 20 langkah dari eskalator lantai 3 menuju Blok B, serta mendukung gestur guncangan darurat atau shake jika pengguna ingin langsung memanggil mode rute tangga keluar terdekat.
3. **Sensor 3 Gyroscope atau fusi Kompas Digital dengan deteksi anomali**: memberikan panduan belokan relatif kiri dan kanan di persimpangan koridor serta menampilkan status keandalan arah magnetik agar pengguna tidak tersesat oleh gangguan logam mal elektronik.

### Opsi Alternatif Paling Ringan dan Tahan Gangguan Logam: GPS + Accelerometer atau Step Counter + Ambient Light Sensor

1. **Sensor 1 wajib GPS**: deteksi gedung otomatis dan pencatatan titik masuk gerbang utama sebagai titik acuan kembali keluar.
2. **Sensor 2 Accelerometer atau Step Counter**: penghitung jarak langkah antar patokan ruangan atau blok kios yang direset di tiap titik patokan seperti eskalator, lift, atau papan blok, serta pendeteksi guncangan untuk pintasan mode darurat.
3. **Sensor 3 Ambient Light Sensor**: mendeteksi transisi cahaya dari area terbuka luar gedung ke koridor dalam secara otomatis, sekaligus mengaktifkan tampilan kontras tinggi secara otomatis saat pencahayaan ruangan redup, listrik padam, atau jarak pandang menurun pada skenario darurat kebakaran.

## 5. Prinsip Perancangan agar Tidak Overclaim dan Tidak Gagal Demo

1. **Jangan janjikan titik biru presisi di atas denah CAD 2D**: gunakan panduan bertahap berbasis **patokan semantik** berupa lantai, zona, blok, patokan eskalator atau lift, arah belokan sederhana, serta jalur tangga keluar terdekat yang tersimpan di `SQLite` sehingga dapat diperbarui cepat melalui `AlertDialog` bila ada kios yang pindah.
2. **Terapkan disiplin lifecycle dan fallback dari materi kuliah**: daftarkan seluruh listener sensor di `onResume`, lepas di `onPause`, tutup pembaruan GPS lewat `removeUpdates`, periksa `null` pada setiap `getDefaultSensor`, dan deklarasikan fitur sensor dengan `required=false` pada manifest.
3. **Klaim manfaat secara terukur**: posisikan aplikasi untuk mempermudah pencarian lokasi spesifik indoor dan menghemat waktu pengunjung baru pada penggunaan harian, serta membantu pengenalan titik keluar darurat saat kebakaran pada gedung bertingkat yang datanya sudah tercatat di basis data lokal.

## 6. Rujukan Teknis Indonesia 2022 hingga 2026

- Aisuwarya, Ferdian, dan Yulianti, 2023, Universitas Andalas Padang, IEEE ICCoSITE 2023, DOI 10.1109/ICCoSITE57641.2023.10127734.
- Asmara dan Fabroyir, 2023, Institut Teknologi Sepuluh Nopember Surabaya, IEEE ICTS 2023, DOI 10.1109/ICTS58770.2023.10330861.
- Baejah, Ahmadi, Mulyawan, dan Adiono, 2024, Institut Teknologi Bandung, IEEE Access, DOI 10.1109/ACCESS.2024.3490608.
- Dwijaksara dkk., 2024, Universitas Indonesia Depok, IEEE ICICyTA 2024, DOI 10.1109/ICICYTA64807.2024.10913288.
- Dwijaksara dkk., 2025, Universitas Indonesia Depok, IEEE IAICT 2025, DOI 10.1109/IAICT65714.2025.11101401.
- Hidayati, Maulana, dan Sunardi, 2026, Universitas Bina Nusantara Jakarta, IEEE ICIMTech 2026, DOI 10.1109/ICIMTech202671078.2026.11699024.
- Irawan dan Yonathan, 2026, Universitas Ma Chung Malang, IC-ITECHS 2026, DOI 10.32664/95x6rf53.
- Khairy dkk., 2023, Politeknik Negeri Malang, IEEE ICTS 2023, DOI 10.1109/ICTS58770.2023.10330877.
- Khairy dkk., 2024, Politeknik Negeri Malang, IEEE CENIM 2024, DOI 10.1109/CENIM64038.2024.10882820.
- Liandana dkk., 2022, ITB STIKOM Bali, IEEE ICORIS 2022, DOI 10.1109/ICORIS56080.2022.10031335.
- Nendya, Mahastama, dan Setiadi, 2023, Universitas Kristen Duta Wacana Yogyakarta, IEEE ICE-SMARTec 2023, DOI 10.1109/ICE-SMARTECH59237.2023.10461972.
- Noprianto dkk., 2024, Politeknik Negeri Malang, JuTISI, DOI 10.28932/jutisi.v10i1.7277.
- Pujianto dkk., 2026, Universitas Malikussaleh Aceh, IEEE ABC 2026, DOI 10.1109/ABC68169.2026.11567058.
- Riady dan Kusuma, 2022, Universitas Bina Nusantara Jakarta, Journal of King Saud University Computer and Information Sciences, DOI 10.1016/j.jksuci.2021.09.005.
- Suryawati dkk., 2023, Politeknik Elektronika Negeri Surabaya, IEEE IES 2023, DOI 10.1109/IES59143.2023.10242543.
- Data pasar perangkat Android Indonesia: StatCounter Global Stats Oktober 2026, IDC Indonesia Full-Year 2024, Omdia Indonesia 2025, dan Counterpoint Research Indonesia 2025 hingga 2026.
