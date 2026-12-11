import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ProfilePhoto extends StatefulWidget {
  const ProfilePhoto({super.key, required this.client, required this.userId});

  final SupabaseClient client;
  final String userId;

  @override
  State<ProfilePhoto> createState() => _ProfilePhotoState();
}

class _ProfilePhotoState extends State<ProfilePhoto> {
  Uint8List? photo;
  bool busy = true;
  String? message;
  StorageFileApi get bucket => widget.client.storage.from('profile-photos');
  String get path => '${widget.userId}/avatar.png';

  @override
  void initState() {
    super.initState();
    load();
  }

  static bool _looksLikeImage(Uint8List b) =>
      b.length >= 8 &&
      ((b[0] == 137 && b[1] == 80 && b[2] == 78 && b[3] == 71) ||
          (b[0] == 0xFF && b[1] == 0xD8) ||
          (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46));

  Future<void> load() async {
    try {
      final bytes = await bucket.download(path);
      if (mounted && _looksLikeImage(bytes)) setState(() => photo = bytes);
    } on StorageException catch (e) {
      if (e.statusCode != '404' &&
          e.error != 'not_found' &&
          e.message.toLowerCase() != 'object not found') {
        message = 'Foto profil gagal dimuat.';
      }
    } catch (_) {
      message = 'Foto profil gagal dimuat.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final selected = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 320,
        maxHeight: 320,
        requestFullMetadata: false,
      );
      if (selected == null || !mounted) return;
      if (await selected.length() > 5 * 1024 * 1024) {
        throw const FormatException();
      }
      final bytes = await selected.readAsBytes();
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (width, height) => width >= height
            ? ui.TargetImageSize(width: width.clamp(1, 320))
            : ui.TargetImageSize(height: height.clamp(1, 320)),
      );
      late Uint8List png;
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw const FormatException();
          png = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
      if (!mounted || widget.client.auth.currentUser?.id != widget.userId) {
        return;
      }
      await bucket.uploadBinary(
        path,
        png,
        fileOptions: const FileOptions(
          upsert: true,
          contentType: 'image/png',
          cacheControl: '0',
        ),
      );
      if (mounted) setState(() => photo = png);
    } on FormatException {
      message = 'Pilih gambar yang dapat dibuka dengan ukuran maksimal 5 MB.';
    } catch (_) {
      message = 'Foto belum tersimpan. Periksa koneksi lalu coba lagi.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          foregroundImage: photo == null ? null : MemoryImage(photo!),
          onForegroundImageError: photo == null ? null : (_, _) {},
          child: const Icon(Icons.person_outline),
        ),
        title: Text(photo == null ? 'Tambah foto profil' : 'Ganti foto profil'),
        trailing: const Icon(Icons.photo_library_outlined),
        enabled: !busy,
        onTap: change,
      ),
      if (busy) const LinearProgressIndicator(),
      if (message != null) Text(message!),
    ],
  );
}
