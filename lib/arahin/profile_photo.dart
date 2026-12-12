import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shared in-memory avatar cache so Settings, Profile, and Superadmin views
/// stay instantly synchronized when a user uploads or deletes their photo.
class ProfileAvatarCache extends ChangeNotifier {
  ProfileAvatarCache._();
  static final ProfileAvatarCache instance = ProfileAvatarCache._();

  final Map<String, Uint8List?> _photos = {};
  final Set<String> _loaded = {};
  final Set<String> _loading = {};

  static bool looksLikeImage(Uint8List b) =>
      b.length >= 8 &&
      ((b[0] == 137 && b[1] == 80 && b[2] == 78 && b[3] == 71) ||
          (b[0] == 0xFF && b[1] == 0xD8) ||
          (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46));

  Uint8List? peek(String userId) => _photos[userId];
  bool isLoaded(String userId) => _loaded.contains(userId);

  Future<Uint8List?> fetch(
    SupabaseClient client,
    String userId, {
    bool force = false,
  }) async {
    if (!force && _loaded.contains(userId)) return _photos[userId];
    if (_loading.contains(userId)) return _photos[userId];
    _loading.add(userId);
    try {
      final bytes = await client.storage
          .from('profile-photos')
          .download('$userId/avatar.png')
          .timeout(const Duration(seconds: 5));
      final valid = looksLikeImage(bytes) ? bytes : null;
      _photos[userId] = valid;
      _loaded.add(userId);
      notifyListeners();
      return valid;
    } on StorageException catch (e) {
      if (e.statusCode == '404' ||
          e.error == 'not_found' ||
          e.message.toLowerCase().contains('not found')) {
        _photos[userId] = null;
        _loaded.add(userId);
        notifyListeners();
      }
      rethrow;
    } finally {
      _loading.remove(userId);
    }
  }

  void setBytes(String userId, Uint8List? bytes) {
    _photos[userId] = bytes;
    _loaded.add(userId);
    notifyListeners();
  }

  void clearUser(String userId) {
    _photos.remove(userId);
    _loaded.remove(userId);
    notifyListeners();
  }

  void resetAll() {
    _photos.clear();
    _loaded.clear();
    _loading.clear();
    notifyListeners();
  }
}

/// Reusable circular avatar that automatically downloads and syncs a user's
/// uploaded profile photo from `profile-photos`.
class ArahinUserAvatar extends StatefulWidget {
  const ArahinUserAvatar({
    super.key,
    required this.client,
    required this.userId,
    this.radius = 26,
    this.backgroundColor,
    this.foregroundColor,
    this.fallbackIcon = Icons.person_outline_rounded,
  });

  final SupabaseClient? client;
  final String? userId;
  final double radius;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final IconData fallbackIcon;

  @override
  State<ArahinUserAvatar> createState() => _ArahinUserAvatarState();
}

class _ArahinUserAvatarState extends State<ArahinUserAvatar> {
  @override
  void initState() {
    super.initState();
    _ensureLoaded();
  }

  @override
  void didUpdateWidget(ArahinUserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId || oldWidget.client != widget.client) {
      _ensureLoaded();
    }
  }

  void _ensureLoaded() {
    final c = widget.client;
    final id = widget.userId;
    if (c == null || id == null || id.isEmpty) return;
    if (!ProfileAvatarCache.instance.isLoaded(id)) {
      ProfileAvatarCache.instance.fetch(c, id).catchError((Object _) => null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.userId;
    return ListenableBuilder(
      listenable: ProfileAvatarCache.instance,
      builder: (context, _) {
        final bytes = id == null ? null : ProfileAvatarCache.instance.peek(id);
        return CircleAvatar(
          radius: widget.radius,
          backgroundColor: widget.backgroundColor,
          foregroundImage: bytes == null ? null : MemoryImage(bytes),
          onForegroundImageError: bytes == null ? null : (_, _) {},
          child: bytes == null
              ? Icon(
                  widget.fallbackIcon,
                  color: widget.foregroundColor,
                  size: widget.radius * 0.96,
                )
              : null,
        );
      },
    );
  }
}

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
    photo = ProfileAvatarCache.instance.peek(widget.userId);
    load();
  }

  Future<void> load() async {
    try {
      final bytes = await ProfileAvatarCache.instance.fetch(
        widget.client,
        widget.userId,
        force: true,
      );
      if (mounted) setState(() => photo = bytes);
    } on StorageException catch (e) {
      if (e.statusCode != '404' &&
          e.error != 'not_found' &&
          !e.message.toLowerCase().contains('not found')) {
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
      ProfileAvatarCache.instance.setBytes(widget.userId, png);
      if (mounted) {
        setState(() {
          photo = png;
          message = 'Foto profil diperbarui.';
        });
      }
    } on FormatException {
      message = 'Pilih gambar yang dapat dibuka dengan ukuran maksimal 5 MB.';
    } catch (_) {
      message = 'Foto belum tersimpan. Periksa koneksi lalu coba lagi.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> removePhoto() async {
    if (busy || photo == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus foto profil?'),
        content: const Text(
          'Foto profil akan dihapus dari akun dan kembali ke ikon bawaan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await bucket.remove([path]);
      ProfileAvatarCache.instance.setBytes(widget.userId, null);
      if (mounted) {
        setState(() {
          photo = null;
          message = 'Foto profil dihapus.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Foto belum dapat dihapus dari server. Periksa koneksi lalu coba lagi.',
        );
      }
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
          radius: 24,
          foregroundImage: photo == null ? null : MemoryImage(photo!),
          onForegroundImageError: photo == null ? null : (_, _) {},
          child: photo == null ? const Icon(Icons.person_outline) : null,
        ),
        title: Text(photo == null ? 'Tambah foto profil' : 'Ganti foto profil'),
        subtitle: photo == null
            ? const Text('Disarankan agar mudah diverifikasi admin')
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photo != null)
              IconButton(
                tooltip: 'Hapus foto profil',
                onPressed: busy ? null : removePhoto,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            const Icon(Icons.photo_library_outlined),
          ],
        ),
        enabled: !busy,
        onTap: change,
      ),
      if (busy) const LinearProgressIndicator(),
      if (message != null) ...[
        const SizedBox(height: 4),
        Text(message!, style: Theme.of(context).textTheme.bodySmall),
      ],
    ],
  );
}
