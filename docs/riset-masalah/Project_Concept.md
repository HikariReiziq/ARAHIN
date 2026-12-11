ARAHIN: Sistem Navigasi Indoor Berbasis Computer Vision, Voice AI, dan Augmented Reality Guna Memudahkan Pengunjung Menemukan Lokasi Tujuan.

Latar belakang kenapa saya kepikiran aplikasi ini yaitu seringnya saya kesulitan menemukan ruangan atau lokasi tertentu di tempat baru. Misalnya seperti di rumah sakit, universitas, atau pusat perbelanjaan. Oleh karena itu saya ingin membuat aplikasi yang bisa membantu orang menemukan lokasi tujuan mereka dengan mudah.

Analisis Kebutuhan Aplikasi 
1. Input Lokasi Tujuan: Pengguna dapat memasukkan lokasi tujuan melalui teks atau suara. 
2. Output Navigasi: Aplikasi akan menampilkan arah navigasi menuju lokasi tujuan menggunakan augmented reality dan suara. 
3. Deteksi Lokasi: Aplikasi akan menggunakan computer vision untuk mendeteksi lokasi pengguna dan menampilkan arah navigasi yang akurat.

Computer Vision disini yang dimaksud adalah Optical Character Recognition. Koreksi kalau saya salah. Jadi aplikasi ini akan memfoto ruangan, lalu bisa mendeteksi tulisan ruangan yang ada di dinding dengan OCR, lalu bisa menentukan lokasi pengguna berdasarkan tulisan tersebut. 

Jadi nantinya alurnya seperti ini:
1. Pengguna membuka aplikasi
2. Pengguna memasukkan lokasi tujuan
3. Aplikasi menampilkan arah navigasi menggunakan augmented reality dan suara
4. Pengguna mengikuti arah navigasi
5. Pengguna sampai di lokasi tujuan

fitur lebih lanjut kedepan
6. Pemilik gedung atau orang admin atau pengurus gedung bisa membuat generate denah dari foto atau video panorama yang nantinya akan generate denah tersendiri per lantai. Lalu ngepin setiap lokasi pintu masuk ruangan yang ada di denah dan foto/video. Nanti bisa nambah lantai pada gedung tersebut tetapi perlu nyalakan lokasi GPS biar sesuai generate denah dengan posisi GPS aslinya 
7. Kedepan akan generate link yang isinya adalah denah gedung tersebut dan bisa di share kepada orang lain. Dan juga ada fitur dimana orang lain bisa menambahkan lokasi tujuan mereka dan akan ada arah navigasi menuju lokasi tersebut. 

Ini hanya ide awal saja, mungkin akan dikembangkan lebih lanjut sesuai dengan kebutuhan dan kondisi yang ada.

Untuk sekarang, yang paling penting adalah bagaimana cara menangani lokasi indoor. Saya tertarik menggunakan tech stack seperti flutter agar bisa multi platform. 

