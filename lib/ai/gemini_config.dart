/// Centralized Gemini model configuration for NavBuilding.
///
/// The Gemini API key is configured at runtime by the user inside
/// Debug & Kalibrasi and stored securely on-device via `flutter_secure_storage`
/// (no hardcoded demo key or compile-time `env.json` required).
abstract final class GeminiConfig {
  /// Default Gemini model verified with HTTP 200 for text & function calling
  /// (including `id` and `thoughtSignature` round-trip).
  static const String defaultModelName = 'gemini-3.5-flash-lite';
}
