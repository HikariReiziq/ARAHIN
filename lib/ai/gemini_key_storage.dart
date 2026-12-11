import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persistence contract for storing the user's Gemini API key securely on-device.
///
/// Overridable with an in-memory mock in unit and widget tests.
abstract class GeminiKeyStorage {
  const GeminiKeyStorage();

  Future<String?> readKey();
  Future<void> writeKey(String apiKey);
  Future<void> deleteKey();
}

/// [GeminiKeyStorage] backed by `flutter_secure_storage` (Android Keystore).
class FlutterSecureGeminiKeyStorage extends GeminiKeyStorage {
  const FlutterSecureGeminiKeyStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String apiKeyStorageKey = 'navbuilding.gemini.api_key';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readKey() async {
    try {
      final raw = await _storage.read(key: apiKeyStorageKey);
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeKey(String apiKey) async {
    await _storage.write(key: apiKeyStorageKey, value: apiKey.trim());
  }

  @override
  Future<void> deleteKey() async {
    try {
      await _storage.delete(key: apiKeyStorageKey);
    } catch (_) {}
  }
}
