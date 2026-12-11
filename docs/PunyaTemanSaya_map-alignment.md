# Penyelarasan Georeferensi Denah Tower 2 ITS

Dokumen ini mencatat sumber geometri OpenStreetMap (OSM), metode penentuan origin dan bearing sumbu, perbandingan dimensi survei vs footprint OSM, serta keterbatasan akurasi untuk overlay denah pada `assets/building.json`.

## 1. Sumber Geometri OSM

- **Objek OSM:** `way/1392707940` — **Tower 2 ITS** (`building=university`, `name=Tower 2 ITS`)
- **Tautan OSM:** https://www.openstreetmap.org/way/1392707940
- **API Verifikasi:** Official OSM API v0.6 (`GET /api/0.6/map.json?bbox=112.7938,-7.2868,112.7970,-7.2838`)
- **Simpul Poligon Footprint (4 sudut):**
  - Barat Laut (`node/12892199895`): `-7.2850924, 112.7951212`
  - Timur Laut (`node/12892199896`): `-7.2851029, 112.7955706`
  - Tenggara (`node/12892199897`): `-7.2853988, 112.7955635`
  - Barat Daya (`node/12892199898`): `-7.2853883, 112.7951142`

## 2. Metode Penentuan Origin & Bearing

1. Dihitung centroid poligon footprint OSM (`-7.2852456, 112.7953424`) dan vektor sisi rata-rata Barat→Timur (`+X`) serta Selatan→Utara (`+Y`).
2. Diperoleh orientasi sisi panjang bangunan terhadap Utara sejati:
   - `x_bearing_deg = 91.35°` (1,35° searah jarum jam dari Timur sejati)
   - `y_bearing_deg = 1.35°` (1,35° searah jarum jam dari Utara sejati, ortogonal terhadap `+X`)
3. Pusat denah hasil survei `(x = 24.8 m, y = 0.0 m)` ditempatkan tepat pada centroid footprint OSM sehingga titik asal lokal `(0, 0)` (depan Tangga 2 di sisi Barat) jatuh pada titik tengah sisi Barat footprint:
   - `origin.lat = -7.2852404`
   - `origin.lon = 112.7951178`

## 3. Perbandingan Parameter Lama vs Baru

| Parameter | Nilai Lama | Nilai Baru | Perubahan |
| --- | --- | --- | --- |
| `origin.lat` | `-7.285` | `-7.2852404` | Bergeser `26,76 m` ke Selatan |
| `origin.lon` | `112.795278` | `112.7951178` | Bergeser `17,68 m` ke Barat |
| `axis.x_bearing_deg` | `90°` | `91.35°` | Rotasi `+1,35°` searah jarum jam |
| `axis.y_bearing_deg` | `0°` | `1.35°` | Rotasi `+1,35°` searah jarum jam |

## 4. Perbandingan Dimensi (Tanpa Peregangan)

Denah survei **tidak diregangkan** agar seluruh jarak koridor, node, dan rute A* tetap setia pada pengukuran lapangan:

| Sumbu | Footprint OSM (`way/1392707940`) | Denah Survei (`building.json`) | Selisih |
| --- | --- | --- | --- |
| Panjang Barat–Timur (`X`) | `49,63 m` | `49,60 m` | `0,03 m` (sangat cocok) |
| Lebar Selatan–Utara (`Y`) | `32,95 m` | `23,20 m` (`±11,6 m`) | `9,75 m` (~4,88 m per sisi) |

Selisih lebar ~4,88 m per sisi kemungkinan berasal dari elemen fasad/podium/balkon atau kedalaman ruangan total pada citra satelit OSM yang lebih besar dari estimasi `room_depth_m = 8.8 m` di survei.

## 5. Transformasi Koordinat & Arah Marker

`CoordinateConverter` (`lib/core/geo/coordinate_converter.dart`) memakai `x_bearing_deg` dan `y_bearing_deg` secara seragam untuk batas gedung, koridor, penanda ruangan, rute, dan posisi pengguna:

- **Lokal → Geografis:**
  - `east_m = x·sin(xBearing) + y·sin(yBearing)`
  - `north_m = x·cos(xBearing) + y·cos(yBearing)`
  - `lat = lat0 + north_m / 111320`
  - `lon = lon0 + east_m / (111320·cos(lat0))`
- **Geografis → Lokal:** invers linear 2×2 eksak dari matriks rotasi di atas, sehingga ketukan **Set posisi sekarang** di peta kembali ke koordinat lokal `(x, y)` secara akurat.
- **Arah Marker Pengguna di Peta:** `mapBearingDeg = normalize360(localHeadingDeg + y_bearing_deg)` agar arah ikon di peta Utara-atas selaras dengan koridor yang diputar, tanpa mengubah matematika positioning/Finder lokal.

## 6. Keterbatasan Akurasi

- Geometri footprint OSM bergantung pada ketelitian digitasi citra satelit (umumnya ±1–2 m).
- Aproksimasi equirectangular lokal (`111320 m/deg`) akurat untuk skala satu gedung (~50 m), bukan untuk jarak lintas kota.
- Ukuran lebar ruangan tidak disurvei per dinding, sehingga overlay menampilkan koridor, batas gedung survei, dan titik pintu saja.
