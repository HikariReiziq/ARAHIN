# ARAHIN: Panduan & Aturan Kerja untuk Semua AI Agent

Dokumen ini adalah sumber kebenaran aturan proyek **ARAHIN** untuk semua AI coding agent (Antigravity, Codex, Cursor, Windsurf, GitHub Copilot, Claude Code, Gemini CLI, dan lainnya) serta rekan tim developer.

## 1. Protokol Wajib di Awal Setiap Sesi Baru

Sebelum membaca banyak file atau menulis kode, lakukan urutan berikut:
1. Baca [`docs/MEMORY.md`](docs/MEMORY.md) untuk memahami arsitektur aktif, peta file, status Supabase, jebakan teknis, dan pekerjaan yang masih terbuka.
2. Baca [`docs/HISTORY.md`](docs/HISTORY.md) jika perlu memahami alasan di balik keputusan produk/teknis terdahulu agar tidak mengulang bug atau membatalkan fitur yang sudah disepakati.
3. Rujuk [`docs/GSM.md`](docs/GSM.md) sebelum mengubah UI, warna, tipografi, ilustrasi, atau tata letak layar.
4. Selalu jadikan kode aktual di workspace sebagai sumber kebenaran jika ada dokumentasi lama (seperti sebagian `docs/PRD.md`) yang tertinggal.

## 2. Batas Arsitektur & Kontinuitas Produk

- **Entry point aktif:** `lib/main.dart` menjalankan `ArahinApp` dari `lib/arahin/app.dart`. Jangan menaruh fitur baru ARAHIN pada kode prototipe NavBuilding lama.
- **Pertahankan alur offline:** Denah bawaan **Tower 2 ITS Lantai 7** (`assets/arahin/tower2.json` dan `assets/arahin/tower2-l7.png`), pencarian **Kelas 704**, serta tombol **Saya di ruang ini** wajib tetap berjalan meski perangkat tanpa internet atau tanpa `.env`.
- **Batas peran & autentikasi:** Tamu dan sesi kedaluwarsa tidak boleh masuk ke mode pengelola. Hak mengedit dan menerbitkan denah ditentukan oleh klaim berstatus `approved` pada gedung terkait.
- **Lifecycle sensor:** Jangan membiarkan sensor gerak/orientasi aktif di latar belakang tanpa kebutuhan. Jika perangkat tidak memiliki sensor tertentu (misalnya barometer) atau izin ditolak, selalu sediakan akses denah manual dengan status yang jujur.

## 3. Standar Desain & Kode

- **Mode tema aktif:** Fokus **Mode Terang (Warm Paper)** sesuai [`docs/GSM.md`](docs/GSM.md) Edisi 2.0 (Canvas `#FAF6F0`, Card `#FFFFFF`, Forest Primary `#185640`, Terracotta Accent `#AE3E15`, Ink `#132A22`). Semua pasangan warna teks/tombol wajib lulus kontras **WCAG AA** (minimal 4.5:1 untuk teks normal).
- **Minimalis & bersih:** Buat perubahan terkecil yang lengkap tanpa boilerplate, wrapper, atau abstraksi yang tidak diminta. Jangan menghapus validasi, keamanan, aksesibilitas, atau penanganan error.
- **Copy UI & dokumentasi:** Gunakan Bahasa Indonesia yang natural dan jelas. Hindari karakter em dash (`—`) pada teks UI maupun dokumentasi (gunakan koma, titik dua, titik, atau kurung).
- **Kualitas kode & tes:** Setelah mengubah kode Dart/Flutter, wajib jalankan analisis statis dan pengujian unit/widget. Jika memperbaiki bug regresi, tambahkan tes yang menangkap bug tersebut.

## 4. Keamanan & Larangan Keras

- **Rahasia & kredensial:** Jangan pernah mencetak, mencatat ke log, memasukkan ke kode/SQL/prompt/artefak, atau meng-commit isi `.env`, password akun, `service_role` key, maupun Gemini API key.
- **Batas sistem operasi:** Jangan membuat, mengubah, atau menghapus file sistem di luar workspace proyek (khususnya direktori OS seperti `/etc`, `/usr`, `/boot`, `/sys`, `/proc`, `/var`, `/lib`, `/bin`, `/sbin`).
- **Tindakan eksternal & destruktif:** Jangan mengirim email, mengubah data produksi Supabase aktif, atau menjalankan operasi destruktif tanpa izin eksplisit pengguna.
- **Kejujuran bukti:** Selalu bedakan hasil dari tes lokal/mock, pengujian perangkat fisik, dan status server Supabase aktif. Jangan mengklaim migrasi atau deploy server selesai jika baru selesai di file kode lokal.

## 5. Aturan Git & Commit

- Gunakan format **Conventional Commits** yang jelas dan informatif (contoh: `feat(map): ...`, `fix(editor): ...`, `docs(memory): ...`).
- **Kepemilikan kontribusi:** Author dan Committer wajib murni milik akun developer manusia yang mengerjakan (tidak boleh ada trailer `Co-Authored-By:` atau atribusi AI/Claude/Gemini/Copilot dalam pesan commit).
- Jangan pernah menambahkan `.env`, `android/local.properties`, `build/`, atau cache IDE/Gradle ke Git.

## 6. Perintah Verifikasi Standar

```bash
# 1. Unduh dependensi
flutter pub get

# 2. Analisis statis
flutter analyze

# 3. Tes unit & widget
# Catatan: jika berada di balik proxy lokal yang memblokir loopback 127.0.0.1, tambahkan NO_PROXY:
NO_PROXY="127.0.0.1,localhost,${NO_PROXY:-}" no_proxy="127.0.0.1,localhost,${no_proxy:-}" flutter test

# 4. Jalankan atau build APK debug dengan konfigurasi Supabase lokal
flutter run --dart-define-from-file=.env
flutter build apk --debug --dart-define-from-file=.env
```

## 7. Protokol Pembaruan Memori (Wajib Setelah Milestone)

Setiap kali sebuah fitur besar, bugfix penting, perubahan desain, migrasi database, atau perubahan setup selesai diverifikasi:
1. Perbarui bagian yang relevan di [`docs/MEMORY.md`](docs/MEMORY.md) (tetap ringkas, akurat, tanpa info basi).
2. Tambahkan entri kronologis singkat di bagian atas/bawah [`docs/HISTORY.md`](docs/HISTORY.md) berisi tanggal, perubahan utama, file terdampak, dan bukti pengujian.
3. Jangan pernah menuliskan rahasia atau API key ke dalam file memori maupun riwayat.
