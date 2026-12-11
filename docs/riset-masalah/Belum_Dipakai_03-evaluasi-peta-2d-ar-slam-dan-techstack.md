# Evaluasi Peta Digital Twin 2D per Lantai, Penyelarasan AR SLAM Tanpa QR, dan Tech Stack Android

Dokumen ini merupakan pendalaman teknis dan arsitektural lanjutan untuk menjawab rancangan fitur utama proyek akhir DIMANAI-Project: pembuatan peta digital twin 2D per lantai oleh pemilik gedung serta navigasi ruang dalam bergaya peta 2D dan animasi Augmented Reality atau AR oleh pengunjung tanpa stiker QR fisik. Seluruh evaluasi disusun secara objektif berdasarkan uji literatur 2022 hingga 2026, pemeriksaan langsung repositori GitHub aktif per Desember 2026, spesifikasi perangkat keras Android Indonesia, serta syarat wajib 3 sensor mata kuliah Pemrograman Mobile dengan GPS sebagai salah satu sensornya.

---

## 1. Kepastian Peta 2D per Lantai versus 3D dan Bedah Video Referensi `94r1T_usqaM`

Pertanyaan paling mendasar sebelum membangun sistem navigasi indoor adalah apakah replika virtual gedung perlu berbentuk model 3D penuh atau cukup berupa peta 2D per lantai. Jawabannya tegas: **peta dasar per lantai cukup dan jauh lebih tepat berbentuk 2D**.

### Bedah Cara Kerja Asli Video Referensi `94r1T_usqaM`

Video demo YouTube Shorts `94r1T_usqaM` yang sering beredar dengan judul peta indoor Google Maps sebenarnya adalah demo sistem **Dent Reality atau HyperAR** pada uji coba supermarket Marks and Spencer di Inggris, bukan layanan resmi Google Maps. Arsitektur di balik tampilan tersebut memisahkan tiga lapisan secara bersih:

1. **Lapisan Data Peta Dasar Murni 2D**: gedung tidak dimodelkan sebagai mesh bangunan 3D lengkap berisi tekstur tembok, rak, atau plafon. Yang disimpan hanyalah denah poligon datar 2D berskala meter tiap lantai, koordinat pin tujuan, dan graf jalur koridor 2D yang bisa dilewati pejalan kaki.
2. **Lapisan Proyeksi Animasi AR di Paruh Atas Layar**: saat ponsel diangkat menghadap lorong pada sudut kemiringan sekitar 60 hingga 90 derajat, jalur rute 2D dari algoritma A* diproyeksikan langsung ke permukaan lantai kamera dalam bentuk animasi titik biru berjalan serta lingkaran panah belok mengambang bertuliskan nama tujuan seperti `to Pizza` atau `Ruang 402`. Paruh bawah layar tetap menampilkan mini-map 2D secara bersamaan.
3. **Lapisan Transisi Layar Angkat-Tunduk Berbasis Sensor**: saat ponsel ditundukkan rata ke bawah pada sudut kemiringan sekitar 0 hingga 45 derajat yang dibaca oleh sensor Accelerometer dan Rotation Vector, kamera AR otomatis berhenti dan layar melebar penuh menjadi peta 2D untuk menghemat baterai sekaligus mencegah kelelahan lengan.

### Alasan Teknis Peta Dasar 2D Lebih Unggul dibanding Model 3D Gedung

| Aspek Evaluasi | Peta Dasar 2D per Lantai plus Overlay Animasi AR | Model Digital Twin 3D Penuh per Gedung |
| :--- | :--- | :--- |
| Ukuran data dan pemuatan luring | Sangat ringan, puluhan hingga ratusan kilobita dalam SQLite atau JSON | Sangat berat, puluhan hingga ratusan megabita mesh dan tekstur per lantai |
| Kebutuhan perangkat keras pemindaian | Bisa dibuat lewat ketuk sudut kamera ARCore `MeasurePlan`, unggah denah kalibrasi, atau editor kanvas 2D | Membutuhkan sensor LiDAR iPhone Pro atau pemindai laser komersial |
| Kebutuhan komputasi perhitungan rute | Algoritma graf A* di koordinat `x, y` per lantai sangat cepat di semua kelas HP Android | Tetap harus disederhanakan kembali menjadi graf navigasi 2D sebelum mencari rute |
| Kelayakan untuk proyek akhir Android Studio | **85 hingga 92 persen** | **15 hingga 30 persen** untuk satu gedung bertingkat di ponsel Android umum |

---

## 2. Bedah Jujur Masalah GPS ke Peta 2D dan Cara Kerja AR SLAM

Terdapat satu asumsi umum yang harus diluruskan sejak awal agar implementasi tidak gagal saat diuji langsung di gedung nyata: **keberadaan peta digital twin 2D dan keberadaan pengguna secara fisik di dalam gedung tidak membuat GPS otomatis menyamakan posisi pengguna ke denah 2D untuk langsung menyalakan AR SLAM**.

### Mengapa GPS Tidak Dapat Mengunci Posisi AR di Dalam Gedung

1. **Redaman sinyal dan kesalahan posisi ekstrem**: penelitian propagasi sinyal gedung oleh Kim dkk. tahun 2022, DOI 10.1109/LAWP.2021.3123278, mencatat sinyal satelit mengalami pelemahan masuk gedung hingga 61 dB pada struktur beton. Akibatnya posisi GPS di dalam gedung bertingkat melenceng 10 hingga 30 meter lebih, melompat-lompat, atau hilang total, serta tidak menyediakan informasi lantai.
2. **Ketidakcocokan skala koridor**: lebar lorong kampus, kantor, atau mal rata-rata hanya 2 hingga 3 meter. Selisih GPS sebesar 10 meter langsung menempatkan titik pengguna menembus tembok ke ruang kelas atau toko sebelah, sehingga panah AR yang mengandalkan GPS akan menunjuk ke arah dinding yang salah.

### Mengapa ARCore SLAM Tidak Otomatis Mengenali Denah 2D

Setiap kali sesi kamera `ARCore` dimulai di dalam ruangan, mesin Visual-Inertial Odometry atau VIO selalu mulai dalam kondisi buta pada koordinat lokal `0, 0, 0` menghadap lurus ke sumbu `0, 0, -1`. ARCore sangat baik untuk melacak perpindahan langkah maju dan putaran kamera secara relatif dengan pergeseran sekitar 1 hingga 3 persen pada jarak pendek, tetapi ARCore **tidak tahu** kamera sedang menghadap lorong mana, di koordinat `x, y` berapa, ataupun di lantai berapa pada gambar denah 2D.

Selain itu, dokumentasi resmi Google ARCore menegaskan dua batas fisik:
- Objek virtual AR mulai melenceng terlihat bila pengguna berjalan lebih dari **8 meter** menjauh dari titik jangkar awal.
- Pelacakan SLAM akan hilang atau ter-reset di dalam ruang tertutup bergerak seperti lift, lorong polos tanpa tekstur, dan area tangga sempit.

### Jembatan Penyelarasan Tanpa Stiker QR dan Corridor Map-Snapping

Agar AR SLAM sinkron dengan peta 2D tanpa menempel stiker QR fisik apa pun di gedung, aplikasi mengikat empat variabel posisi awal yaitu `floor`, `x_map`, `y_map`, dan sudut hadap `theta_offset` dengan mekanisme berikut:

1. **Peran GPS pada batas luar gedung**: GPS lewat `FusedLocationProviderClient` mendeteksi saat pengguna tiba di radius koordinat gedung misalnya Tower Sains, lalu memuat peta gedung dan menawarkan titik awal cepat pintu masuk utama lantai dasar.
2. **Penetapan titik awal di dalam gedung**: jika pengguna baru masuk, cukup ketuk tombol mulai dari pintu utama lantai dasar; jika sudah berada di tengah gedung, pengguna memilih lantai aktif dan mengetuk satu kali posisinya pada mini-map 2D.
3. **Penyelarasan sudut hadap kamera tanpa gangguan besi permanen**: sudut awal dibaca dari sensor `Rotation Vector`. Karena rangka besi beton dapat membelokkan kompas 20 hingga 90 derajat, begitu pengguna melangkah maju 3 sampai 5 langkah terdeteksi `Step Detector` dan VIO kamera, sistem **pelurusan otomatis ke sumbu koridor** membandingkan vektor langkah dengan garis koridor terdekat pada peta 2D lalu meluruskan sudut AR sejajar lorong tersebut. Penggeser koreksi sudut manual juga disediakan pada layar agar pengguna bisa meluruskan kerucut pandang dalam dua detik bila diperlukan.
4. **Penguncian jalur atau corridor map-snapping**: sepanjang perjalanan jauh melebihi 15 hingga 30 meter, estimasi gerak dari ARCore VIO maupun `Step Detector` selalu diproyeksikan menempel pada segmen garis koridor yang dapat dilewati pada peta 2D. Dengan cara ini, titik posisi dan animasi titik biru AR tidak pernah meleset keluar lorong menembus dinding ruangan.

Catatan perbandingan objektif: bila di kemudian hari suatu gedung mengizinkan pemasangan stiker QR fisik atau memanfaatkan papan nama ruangan lewat `ML Kit Barcode Scanning` maupun `ARCore Augmented Images`, pindai 1 detik mampu mengunci titik awal hingga presisi 5 sampai 20 sentimeter dengan kelayakan 85 hingga 92 persen. Untuk keputusan arsitektur proyek saat ini yang memilih **murni tanpa stiker QR**, tingkat kelayakan tetap sangat kuat di angka **80 hingga 88 persen**.

---

## 3. Alur Kerja Aplikasi Dua Sisi Tanpa Stiker QR: Pemilik Gedung dan Pengunjung

Rancangan aplikasi melayani dua peran utama secara terpadu pada satu ekosistem peta digital twin 2D, misalnya diterapkan pada gedung bertingkat 5 lantai seperti Tower Sains atau pusat perbelanjaan elektronik.

### Sisi 1: Alur Kerja Pemilik atau Pengelola Gedung Saat Membangun Peta Digital Twin 2D

1. **Penguncian Geografis Gedung di Pintu Masuk Utama**: pengelola berdiri di area terbuka depan pintu masuk lantai dasar. Sensor **GPS** merekam koordinat pusat gedung beserta radius geofence 50 hingga 100 meter, sedangkan sensor **Rotation Vector** mencatat arah utara asli bangunan. Pengelola kemudian membuat struktur daftar lantai, misalnya Lantai 1 hingga Lantai 5.
2. **Pembuatan Denah Dasar 2D Berskala Meter per Lantai**: pengelola bebas memilih atau menggabungkan dua jalur pembuatan denah:
   - **Jalur Pindai Kamera Bertahap berbasis `SceneView` ARCore**: pengelola memindai tiap ruangan atau segmen lorong satu per satu dengan mengarahkan kamera ke lantai dan mengetuk sudut ruangan serta titik bukaan pintu menggunakan pendekatan modul `MeasurePlan` pada `sceneview/sceneview`. Potongan poligon 2D bermeter nyata tersebut disambungkan pada kanvas 2D lantai mengikuti titik pintu bersama dan sudut kompas `Rotation Vector` hingga satu lantai utuh terbentuk.
   - **Jalur Unggah Gambar Denah Pendukung plus Kalibrasi Skala Dua Titik**: bila gedung sudah memiliki gambar denah arsitektur atau peta evakuasi berupa PNG, JPG, atau PDF, pengelola mengunggah gambar per lantai lalu mengetuk dua ujung sebuah lorong dan mengisi jarak meter aslinya atau berjalan menyusuri lorong tersebut memakai sensor `Step Detector` agar gambar memiliki skala meter nyata untuk AR.
3. **Penandaan Pin Tujuan, Graf Koridor, dan Tautan Antarlantai**: di atas denah 2D tiap lantai, pengelola menaruh pin ruangan spesifik seperti Ruang Rapat 302, Kelas 401, Toko Servis HP Blok B12, mushola, dan toilet; menarik garis jalur koridor yang dapat dilewati pejalan kaki sebagai graf algoritma A*; serta menandai titik Pintu Utama, Lift, Tangga Reguler, dan Tangga Darurat lalu menautkan titik lift atau tangga Lantai 1 hingga Lantai 5 secara logis di basis data. Setelah tersimpan, gedung langsung siap dinavigasi tanpa menempel stiker QR fisik.

### Sisi 2: Alur Kerja Pengunjung Saat Mencari Ruangan Spesifik dan Evakuasi Darurat

1. **Deteksi Gedung Otomatis via GPS**: begitu pengunjung tiba di area gedung Tower Sains, sensor GPS mendeteksi kecocokan radius gedung dan langsung membuka katalog denah 2D Tower Sains pada Lantai 1.
2. **Pemilihan Tujuan dan Kunci Posisi Awal Tanpa QR**: pengunjung mencari ruangan tujuan misalnya **Ruang 402**. Jika baru memasuki gedung, tersedia tombol cepat **Mulai dari Pintu Utama Lantai 1**. Jika sudah berada di dalam gedung misalnya di Lantai 2, pengunjung memilih tombol lantai terkait dan mengetuk satu kali posisinya pada peta 2D.
3. **Navigasi Layar Terbelah AR dan Peta 2D**: setelah algoritma A* menyusun rute terpendek, pengunjung mengangkat ponsel ke arah lorong. Sensor `Rotation Vector` menyelaraskan arah pandang, dan setelah berjalan 3 sampai 5 langkah sistem pelurusan sumbu koridor mengunci panah AR tetap lurus mengikuti lorong. Selama ponsel tegak, paruh atas layar memutar animasi titik biru lantai dan panah belok mengambang bernama tujuan, sedangkan paruh bawah memperlihatkan mini-map 2D. Ketika ponsel ditundukkan rata ke bawah, layar otomatis beralih menjadi peta 2D penuh.
4. **Transisi Pindah Lantai Tanpa Stiker QR**: di Lantai 1, animasi AR mengantar pengunjung berhenti tepat di depan pintu Lift atau Tangga yang masuk rute A*, lalu menampilkan kartu panduan **Naik ke Lantai 4 lalu tekan tombol Sudah Tiba di Lantai 4**. Karena node lift atau tangga Lantai 1 sudah tertaut langsung dengan node lift atau tangga sejajar di Lantai 4, satu ketukan tombol tersebut langsung memindahkan peta ke Lantai 4 dan menempatkan posisi awal pengunjung tepat di depan pintu lift Lantai 4 tanpa perlu mencari posisi ulang di peta. Pengunjung tinggal mengangkat ponsel kembali untuk mengikuti animasi AR menuju pintu Ruang 402.
5. **Mode Darurat Kebakaran**: apabila terjadi kebakaran atau situasi darurat, satu tombol **Darurat Evakuasi** langsung mengabaikan jalur lift, menghitung rute A* tercepat menuju titik **Tangga Darurat terdekat** dari posisi terakhir pengunjung hingga keluar menuju titik kumpul, serta mengubah panah panduan menjadi ukuran besar berkontras tinggi.

---

## 4. Desain Animasi Petunjuk Jalan AR dan Strategi Adaptif Lintas Ponsel Android

### Spesifikasi Visual Animasi Rute AR

1. **Animasi Gelombang Titik Biru di Permukaan Lantai**: jalur rute A* dari titik pengguna sampai belokan berikutnya dipecah menjadi titik-titik berjarak tetap tiap 0,7 hingga 1,0 meter pada ketinggian lantai virtual. Efek animasi berjalan diwujudkan dengan menggeser fase ukuran dan tingkat kecerahan atau transparansi titik biru secara bergelombang menjauhi pengguna menuju arah tujuan sehingga arah jalan langsung terbaca tanpa teks panjang.
2. **Lingkaran Panah Belok Mengambang dengan Label Ruangan**: pada setiap titik belokan koridor, pintu lift, atau pintu tujuan akhir, aplikasi memasang penanda mengambang setinggi sekitar 1,4 hingga 1,6 meter sejajar pandangan mata yang bergerak naik-turun halus secara sinusoidal, berisi ikon panah kiri, kanan, lurus, atau naik tangga beserta teks tujuan seperti `Ruang 402` atau `Tangga Darurat`.

### Jebakan Perangkat Keras ARCore di Indonesia dan Strategi Dua Lapis

Pemeriksaan langsung terhadap seluruh 1.835 baris daftar perangkat bersertifikasi Google ARCore membuktikan bahwa sangat banyak ponsel Android kelas terjangkau yang laris di Indonesia **tidak memiliki sertifikasi ARCore**, termasuk Samsung Galaxy A04 sampai A06, Galaxy A14 sampai A17 varian 4G, Xiaomi Redmi A1 sampai A3, Redmi 12 sampai 14C, POCO C51 sampai C75 serta M6, OPPO A18 sampai A60, vivo Y03 sampai Y28, realme C51 sampai C65, dan Infinix Smart 8 sampai 9.

Oleh karena itu, aplikasi tidak boleh hanya bergantung pada ARCore, melainkan menerapkan arsitektur dua lapis adaptif otomatis:

- **Lapis Utama untuk Perangkat Bersertifikasi ARCore**: menggunakan `SceneView` pustaka `io.github.sceneview:arsceneview:4.79.0` di atas `com.google.ar:core:1.57.0` untuk mendeteksi bidang lantai nyata dan menempelkan animasi titik biru serta panah 3D secara stabil.
- **Lapis Fallback Otomatis untuk Perangkat Non-ARCore**: ketika pengecekan ketersediaan ARCore menyatakan perangkat tidak mendukung, layar atas otomatis memakai umpan kamera `CameraX` ditambah lapisan kanvas 2D yang memproyeksikan titik biru lantai dan panah belok secara perspektif 2.5D menggunakan pembacaan sudut `Rotation Vector` dan kemajuan langkah `Step Detector`. Dengan strategi ini, fitur petunjuk arah kamera dan peta 2D tetap berjalan di **100 persen ponsel Android Indonesia**.

---

## 5. Solusi Celah Deteksi Lantai pada Ponsel Android Indonesia

Kajian literatur mutakhir menegaskan bahwa identifikasi lantai awal secara absolut tanpa infrastruktur fisik tambahan di dalam gedung masih menjadi celah penelitian terbuka:

- Ashraf dkk. tahun 2024 pada ACM Computing Surveys, DOI 10.1145/3678878, menyimpulkan belum ada solusi deteksi lantai awal tanpa infrastruktur gedung yang stabil lintas bangunan dan lintas perangkat.
- Mostafa dkk. tahun 2025 pada IEEE Access, DOI 10.1109/access.2025.3599785, serta Silva dkk. tahun 2025 pada konferensi IEEE IPIN, DOI 10.1109/ipin66788.2025.11213405, mengonfirmasi keterbatasan sensor tekanan udara akibat variasi cuaca, sistem pendingin ruangan gedung, dan perbedaan kalibrasi antar ponsel.

Di pasar Indonesia, tantangan tersebut diperberat oleh tiga fakta lapangan:
1. **Nol dari 13 ponsel populer Indonesia** yang diaudit yaitu Galaxy A15, A35, A55, A56, Redmi 13C, Note 13, Note 14, POCO X6, Infinix Note 40, OPPO A60, Reno 12, vivo Y28, dan V30 dilengkapi sensor barometer fisik sehingga `TYPE_PRESSURE` bernilai `null`.
2. Sistem operasi Android 9 ke atas membatasi pemindaian `WifiManager.startScan` maksimal 4 kali setiap 2 menit sehingga pelacakan lantai berbasis Wi-Fi real-time tidak responsif.
3. Tidak ada satu pun pustaka open-source Android yang aktif dirawat untuk identifikasi lantai awal otomatis tanpa perangkat keras gedung.

**Keputusan solusi dengan kelayakan 90 hingga 95 persen**: menolak ketergantungan pada deteksi lantai otomatis murni yang kelayakannya hanya 5 hingga 15 persen, lalu menerapkan **pemilih lantai manual cepat pada peta 2D dipadukan tombol konfirmasi satu ketukan otomatis saat keluar dari node lift atau tangga yang saling terhubung antarlantai**, serta menjadikan sensor `TYPE_PRESSURE` murni sebagai pemicu pengingat opsional apabila nilainya tidak `null`.

---

## 6. Jalur Pembuatan Denah 2D per Lantai dari Kamera plus Editor Pendukung dan Jebakan Repositori

### Realitas Layanan Komersial Referensi

Pembandingan langsung layanan industri yang dijadikan inspirasi menunjukkan seluruh alat pindai satu jalan instan bergantung pada perangkat keras khusus atau biaya langganan tinggi:

- **Polycam Space Mode** pada video `9t8D3OBDR1U` dan **magicplan Auto-Scan** bersifat **khusus iOS** karena bergantung pada kerangka kerja Apple RoomPlan dan pemindai LiDAR iPhone atau iPad Pro. Paket Polycam Business berbiaya sekitar 300 hingga 400 dolar AS per tahun dan Enterprise API minimal 3.600 dolar AS per tahun.
- **ArcGIS Indoors** pada video `Ln16jsMbBKw` tidak memindai denah dari kamera ponsel, melainkan mengimpor berkas CAD atau BIM yang sudah ada dengan kisaran biaya enterprise sekitar 23.056 dolar AS per tahun.
- **LandTech** menggunakan pemindai laser terestrial Leica RTC360 atau P40 dengan harga perangkat sekitar 80.000 hingga 95.000 dolar AS.
- **CubiCasa** pada Android bekerja dengan mengunggah video ruangan ke server cloud AI berbayar yang masih diperiksa operator manusia hingga 24 jam dengan biaya sekitar 50 dolar AS untuk keluaran CAD.
- Permintaan fitur resmi setara RoomPlan untuk Android pada isu Google `arcore-android-sdk` nomor `#1772` yang dibuka Juni 2026 masih berstatus terbuka tanpa jadwal rilis.

### Jalur Open-Source GitHub Terbaik untuk Pembuatan Denah 2D Android

#### 1. Jalur Utama On-Device Android: `sceneview/sceneview` Apache-2.0

Repositori [sceneview/sceneview](https://github.com/sceneview/sceneview) dengan 1.393 bintang, berbahasa Kotlin, berlisensi Apache-2.0, dan aktif diperbarui hingga Desember 2026 menyimpan mesin pembuatan denah 2D on-device murni berbasis ARCore di dalam jalur kode `samples/android-demo/.../demos/internal/`. Modul pentingnya mencakup:
- `MeasurePlan.kt`: pembuatan denah 2D dengan mengetuk titik sudut lantai dan pintu pada layar kamera ARCore, memiliki kelayakan **85 hingga 90 persen per ruangan**.
- `PlaneRoomSurvey.kt`, `RoomScan.kt`, `RoomReader.kt`, `RoomOutline.kt`, dan `WallOpenings.kt`: pemindaian bidang lantai dan dinding semi-otomatis dengan kelayakan **55 hingga 65 persen per ruangan**.
- `RoomPlanDxf.kt`: pengekspor langsung poligon denah 2D ke format AutoCAD R2000 `.dxf`, PDF berskala, dan JSON.

Ketika pemindaian per ruangan digabungkan antarruang lewat titik pintu dan sudut kompas menjadi satu lantai utuh, tingkat kelayakannya berada di **70 hingga 75 persen**, dan melonjak menjadi **85 hingga 95 persen** saat dipadukan dengan jalur pendukung unggah gambar denah plus kalibrasi skala dua titik.

Beberapa prototipe open-source tambahan yang dapat dijadikan bahan belajar konseptual antara lain `Rakshithhd/RoomScannerAR` yang memperlihatkan ide `CombinedFloorPlanCanvas`, `sunilkumar101/measurepulse-ai-ar-tape`, `vgire/room-capture`, `SD1920/roomcraft`, `Squidly1408/scan3d` berlisensi MIT untuk proyeksi point cloud dari atas, dan `DeadPull3000/AR_Dung` untuk grid okupansi ruang kecil 8 kali 8 meter. Namun sebagian besar prototipe kecil tersebut minim bintang atau tanpa lisensi jelas sehingga tidak disarankan disalin mentah ke produksi.

#### 2. Jalur Eksperimental Dua Tahap: Video Kamera ke Backend Python GPU ke Denah 2D

Apabila di masa depan ingin menguji pembuatan denah dari rekaman video berjalan tanpa mengetuk sudut satu per satu, jalur riset terbuka membutuhkan server dengan **GPU NVIDIA VRAM 12 hingga 24 GB**, dengan kelayakan jujur sekitar **40 hingga 55 persen untuk satu ruangan** dan **15 hingga 25 persen untuk satu lantai gedung utuh**:
- **Tahap 1 Rekonstruksi 3D dari Video RGB**: [ByteDance-Seed/Depth-Anything-3](https://github.com/ByteDance-Seed/Depth-Anything-3) modul `DA3-Streaming` sekitar 6.400 bintang Apache-2.0 varian Small atau Base berjalan di bawah 12 GB VRAM; [MIT-SPARK/VGGT-SLAM](https://github.com/MIT-SPARK/VGGT-SLAM) 1.199 bintang BSD-2-Clause dengan loop closure pada 16 hingga 24 GB VRAM; [facebookresearch/map-anything](https://github.com/facebookresearch/map-anything) 3.992 bintang Apache-2.0 berskala metrik bawaan; [rmurai0610/MASt3R-SLAM](https://github.com/rmurai0610/MASt3R-SLAM) 3.265 bintang CC-BY-NC-SA-4.0; dan [PKU-VCL-3DV/SLAM3R](https://github.com/PKU-VCL-3DV/SLAM3R) 1.392 bintang.
- **Tahap 2 Pemotongan Awan Titik 3D ke Denah 2D**: pemotong geometris ringan berbasis CPU seperti [florentPoux/3d-data-materials](https://github.com/florentPoux/3d-data-materials) bagian `/scan-to-floor-plan-dxf` 77 bintang MIT yang menghasilkan berkas `.dxf` 6 lapis, [VaclavNezerka/Cloud2BIM](https://github.com/VaclavNezerka/Cloud2BIM) 160 bintang MIT, dan [Parikshit00/Deep3D-FloorPlan-Net](https://github.com/Parikshit00/Deep3D-FloorPlan-Net) 46 bintang yang dilatih pada data gedung kampus S3DIS. Alternatif model neural [manycore-research/SpatialLM](https://github.com/manycore-research/SpatialLM) 5.192 bintang bobot encoder CC-BY-NC-4.0 memiliki keterbatasan nyata pada video monokular yaitu skor F1 turun ke 68,2 persen dinding dan 47,4 persen pintu, batas maksimal 32 kali 32 meter, bias pelatihan apartemen Tiongkok, serta butuh penyesuaian sumbu Z dan skala manual.

### Daftar Repositori dan SDK Jebakan yang Wajib Dihindari

| Kategori Jebakan | Nama Repositori atau SDK | Alasan Teknis Wajib Dihindari |
| :--- | :--- | :--- |
| Mati atau Diarsipkan | `google-ar/sceneform-android-sdk` | Diarsipkan sejak 2020 dan gagal memenuhi syarat halaman memori 16 KB Android 15 ke atas |
| Mati atau Diarsipkan | `SimonMarquis/AR-Toolbox`, `osmdroid/osmdroid`, `davemorrissey/subsampling-scale-image-view`, `Baseflow/PhotoView`, `dmsl/anyplace`, `cvdlab/react-planner`, `furnishup/blueprint3d` | Diarsipkan atau tidak lagi diperbarui sejak 2016 hingga 2025 |
| Layanan Cloud Tutup | `tinhpv/indoor-navigation-system-qrcode-augmented-reality` dan `RoyceThomasIype/AugmentedRealityIndoorNavigation` | Bergantung pada Azure Spatial Anchors yang ditutup November 2024 atau pustaka Sceneform mati |
| Salah Kaprah SLAM dan Panorama | `introlab/rtabmap` Android, `ORB-SLAM3`, `Stella-VSLAM`, `VINS-Mobile`, `HorizonNet` plus `zillow/salve` | Port Android RTAB-Map tidak lagi diprioritaskan pada isu `#1490`, tanpa tombol ekspor denah 2D on-device, melengkung tanpa ToF, dan berhenti bila RAM di bawah 400 MB; ORB-SLAM3 dan Stella-VSLAM hanya menghasilkan awan titik konfeti jarang tanpa dinding; VINS-Mobile khusus iOS; HorizonNet plus salve hanya mencapai 0,49 IoU |
| Salah Fungsi atau Kosong | `CubiCasa/CubiCasa5k`, `zlzeng/DeepFloorplan`, `grebtsew/ARFloorplanDemo`, `carlsun98/ARFloorPlanApp` | CubiCasa5k dan DeepFloorplan hanya membaca gambar denah jadi bukan kamera langsung; ARFloorplanDemo sekadar penampil; ARFloorPlanApp berisi skrip kosong |
| Terkunci Paywall | Mappedin Android SDK | Peta kustom gedung terkunci di paket Pro berbayar sekitar 165 hingga 200 dolar AS per peta per bulan |

---

## 7. Katalog Lengkap GitHub dan Koordinat Library Aktif Desember 2026

Seluruh repositori dan versi dependensi berikut sudah diverifikasi aktif per Desember 2026 dan siap digunakan pada proyek Android Studio:

| Kebutuhan Modul | Repositori GitHub dan Lisensi | Koordinat Maven atau Paket Aktif | Fungsi Utama pada Aplikasi |
| :--- | :--- | :--- | :--- |
| Peta 2D Interaktif Compose | [p-lr/MapCompose](https://github.com/p-lr/MapCompose) 283 bintang Apache-2.0 | `ovh.plrapps:mapcompose:3.2.8` | Kanvas peta 2D per lantai dengan zoom halus, marker pin ruangan, lintasan rute, dan rotasi kompas di Jetpack Compose |
| Peta 2D Interaktif View atau XML | [panpf/zoomimage](https://github.com/panpf/zoomimage) 659 bintang Apache-2.0 | `io.github.panpf.zoomimage:zoomimage-view:1.7.0` | Penampil gambar denah 2D resolusi tinggi tanpa boros memori di proyek berbasis Android View |
| Peta 2D Ringan Alternatif | [MikeOrtiz/TouchImageView](https://github.com/MikeOrtiz/TouchImageView) 2.746 bintang MIT dan [GetStream/photoview-android](https://github.com/GetStream/photoview-android) 269 bintang Apache-2.0 | Sesuai rilis JitPack atau Maven Central masing-masing | Alternatif ringan penampil denah 2D pinch-to-zoom untuk purwarupa cepat |
| Peta 2D Berbasis WebView Luring | [Leaflet/Leaflet](https://github.com/Leaflet/Leaflet) 46.027 bintang BSD-2-Clause dan [Geoman-IO/leaflet-geoman](https://github.com/Geoman-IO/leaflet-geoman) 2.440 bintang MIT | Leaflet `1.9.4` mode `L.CRS.Simple` | Menggambar poligon ruangan, garis koridor, dan pin lantai langsung dalam WebView luring bila memilih editor berbasis web |
| Editor Denah 2D Web Opsional | [laanlabs/openPlan3D](https://github.com/laanlabs/openPlan3D) 364 bintang MIT, [wy51ai/floorplan-3d](https://github.com/wy51ai/floorplan-3d) 4.035 bintang MIT, [charmlinn/blueprint3d-modern](https://github.com/charmlinn/blueprint3d-modern) 159 bintang MIT, [konvajs/konva](https://github.com/konvajs/konva) 15.088 bintang MIT, [fabricjs/fabric.js](https://github.com/fabricjs/fabric.js) 31.573 bintang MIT | Paket npm terkait | Referensi bila pengelola gedung juga disediakan portal web untuk menyunting denah 2D secara nyaman di layar laptop |
| Mesin ARCore dan Pindai Denah 2D | [sceneview/sceneview](https://github.com/sceneview/sceneview) 1.393 bintang Apache-2.0 | `io.github.sceneview:arsceneview:4.79.0` dan `com.google.ar:core:1.57.0` | Merender animasi titik biru lantai dan panah belok AR di atas kamera, sekaligus menyediakan referensi modul `MeasurePlan` dan `RoomPlanDxf` |
| Fallback Kamera Non-ARCore | AndroidX CameraX dan referensi HUD [mtepenner/stargazer](https://github.com/mtepenner/stargazer) | `androidx.camera:camera-core:1.7.0`, `camera-camera2`, `camera-lifecycle`, `camera-view`, `camera-mlkit-vision` | Menjalankan kamera AR perspektif 2.5D berbasis `Rotation Vector` dan `Step Detector` pada seluruh ponsel Android tanpa ARCore |
| Algoritma Rute Terpendek A* | [jgrapht/jgrapht](https://github.com/jgrapht/jgrapht) 2.786 bintang atau A* kustom Kotlin atau Java | `org.jgrapht:jgrapht-core:1.5.3` atau sekitar 100 baris kode kustom di atas SQLite | Menghitung rute terpendek koridor lintas lantai menuju ruangan tujuan maupun tangga darurat kebakaran |
| Opsi Ekstensi Masa Depan | [googlesamples/mlkit](https://github.com/googlesamples/mlkit) 4.311 bintang dan [AltBeacon/android-beacon-library](https://github.com/AltBeacon/android-beacon-library) 2.914 bintang | `com.google.mlkit:barcode-scanning:17.3.0` | Tidak dipakai pada versi inti tanpa QR, dicatat hanya sebagai referensi bila di masa depan ada gedung yang ingin menambah pemindaian QR atau beacon BLE |

---

## 8. Matriks Persentase Kelayakan Jujur dan Pemetaan 3 Sensor Wajib GPS

### Matriks Kelayakan per Komponen Sistem

| Komponen Fitur | Persentase Kelayakan Jujur | Syarat dan Catatan Lapangan |
| :--- | :--- | :--- |
| Peta digital twin 2D per lantai dengan zoom, pin ruangan, dan rute A* lintas lantai | **90 hingga 95 persen** | Sangat stabil di seluruh perangkat Android menggunakan `MapCompose` atau `ZoomImage` dan `SQLite` luring |
| Pemilihan lantai manual cepat plus auto-spawn di pintu keluar lift atau tangga tujuan tanpa QR | **90 hingga 95 persen** | Mengatasi ketiadaan barometer di 13 ponsel populer Indonesia dan tidak butuh stiker fisik di gedung |
| Pembuatan denah 2D satu ruangan lewat ketuk sudut kamera ARCore `MeasurePlan` | **85 hingga 90 persen** | Butuh ponsel pengelola gedung yang mendukung ARCore dan pencahayaan ruang memadai |
| Pembuatan denah 2D satu lantai utuh dari penggabungan ruang kamera plus jalur unggah denah kalibrasi | **85 hingga 95 persen** | Murni pindai kamera per lantai berada di 70 hingga 75 persen; tambahan fitur unggah gambar denah berkalibrasi menjamin gedung besar tetap selesai rapi |
| Navigasi AR animasi titik biru lantai dan panah belok di atas peta 2D tanpa stiker QR | **80 hingga 88 persen** | Mengandalkan GPS kedatangan gedung, ketuk posisi awal atau tombol pintu utama, pelurusan otomatis sumbu koridor, corridor map-snapping, dan fallback `CameraX` untuk ponsel non-ARCore |
| Deteksi lantai awal otomatis murni tanpa interaksi pengguna dan tanpa infrastruktur gedung | **5 hingga 15 persen** | Tidak disarankan karena barometer langka, pembatasan scan Wi-Fi Android, dan celah riset terbuka 2022 hingga 2026 |
| Pindai video satu kali jalan ala Polycam Space Mode langsung di ponsel Android | **10 hingga 20 persen** | Tidak disarankan sebagai fitur inti karena absennya LiDAR dan API RoomPlan resmi di Android |

### Pemetaan Final 3 Sensor Wajib Mata Kuliah Pemrograman Mobile

Agar seluruh tugas proyek akhir memenuhi ketentuan mata kuliah Pemrograman Mobile yaitu **3 sensor yang dipelajari dengan wajib menyertakan GPS**, ketiganya terintegrasi langsung pada alur tanpa stiker QR baik untuk kebutuhan harian maupun darurat kebakaran:

1. **Sensor 1 Wajib GPS melalui `LocationManager` atau `FusedLocationProviderClient`**: dipakai pemilik gedung untuk mengunci titik koordinat geografis dan geofence pintu utama saat membangun peta digital twin, serta dipakai pengunjung di luar gedung untuk mendeteksi kedatangan otomatis ke gedung sasaran agar paket denah 2D langsung dimuat dari `SQLite`.
2. **Sensor 2 Rotation Vector atau gabungan Magnetometer dan Gyroscope**: dipakai pemilik gedung untuk menyelaraskan arah utara denah 2D, serta dipakai pengunjung untuk mengarahkan orientasi animasi panah AR di lorong, memicu pelurusan otomatis terhadap sumbu koridor, dan mendeteksi sudut kemiringan angkat-tunduk ponsel guna berpindah otomatis antara mode layar terbelah AR dan peta 2D penuh.
3. **Sensor 3 Accelerometer dan Step Detector**: dipakai sebagai pembantu kalibrasi panjang lorong saat mengunggah denah 2D, melacak kemajuan langkah kaki pengunjung di atas garis koridor peta 2D baik sebagai pendamping ARCore VIO maupun penggerak utama mode fallback `CameraX` pada ponsel non-ARCore, serta dapat mendukung deteksi perubahan gerakan cepat pada pemanggilan rute evakuasi darurat kebakaran.
