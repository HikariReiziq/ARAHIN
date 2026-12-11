import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

/// Exception raised when every configured key and fallback model fails or is
/// rate-limited.
class GeminiPoolException implements Exception {
  const GeminiPoolException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class GeminiKeyUsageSnapshot {
  const GeminiKeyUsageSnapshot({
    required this.keyIndex,
    required this.rpmUsed,
    required this.tpmUsed,
    required this.rpdUsed,
    required this.coolingDown,
  });

  final int keyIndex;
  final int rpmUsed;
  final int tpmUsed;
  final int rpdUsed;
  final bool coolingDown;
}

class _KeyBudget {
  final List<DateTime> minuteRequests = [];
  final List<({DateTime at, int tokens})> minuteTokens = [];
  String rpdDayKey = '';
  int rpdCount = 0;
  DateTime? cooldownUntil;

  void prune(DateTime now) {
    final cutoff = now.subtract(const Duration(seconds: 60));
    minuteRequests.removeWhere((t) => t.isBefore(cutoff));
    minuteTokens.removeWhere((e) => e.at.isBefore(cutoff));
    final today = '${now.toUtc().year}-${now.toUtc().month}-${now.toUtc().day}';
    if (rpdDayKey != today) {
      rpdDayKey = today;
      rpdCount = 0;
    }
    if (cooldownUntil != null && !now.isBefore(cooldownUntil!)) {
      cooldownUntil = null;
    }
  }

  int get rpm => minuteRequests.length;
  int get tpm => minuteTokens.fold<int>(0, (sum, e) => sum + e.tokens);

  void recordAttempt(DateTime now, int estimatedTokens) {
    prune(now);
    minuteRequests.add(now);
    minuteTokens.add((at: now, tokens: estimatedTokens));
    rpdCount++;
  }

  void adjustLastTokens(int actualTotalTokens) {
    if (minuteTokens.isEmpty || actualTotalTokens <= 0) return;
    final last = minuteTokens.removeLast();
    minuteTokens.add((at: last.at, tokens: actualTotalTokens));
  }
}

/// Multi-key Gemini / Vertex AI Express router with sliding-window RPM, TPM,
/// and RPD tracking, least-loaded round-robin selection, reactive 429/503
/// failover, and model-tier fallback.
///
/// Keys are supplied exclusively via environment (`--dart-define-from-file=.env`
/// for local R&D) or server-side Supabase Edge Function Secrets, never
/// hardcoded into source code or requested from end users.
class GeminiKeyPoolRouter {
  GeminiKeyPoolRouter({
    List<String>? keys,
    http.Client? httpClient,
    DateTime Function()? clock,
    this.models = const ['gemini-2.5-flash', 'gemini-2.5-flash-lite'],
    this.maxRpmPerKey = 10,
    this.maxTpmPerKey = 200000,
    this.maxRpdPerKey = 250,
    this.timeout = const Duration(seconds: 35),
  }) : _keys = (keys ?? loadEnvKeys())
           .map((k) => k.trim())
           .where((k) => k.isNotEmpty)
           .toList(growable: false),
       _http = httpClient ?? http.Client(),
       _clock = clock ?? DateTime.now {
    _budgets = List.generate(_keys.length, (_) => _KeyBudget());
  }

  static const String _envPool = String.fromEnvironment('GEMINI_API_KEYS');
  static const String _envPrimary = String.fromEnvironment('GEMINI_API_KEY');
  static const String _envBackup = String.fromEnvironment(
    'GEMINI_API_KEY_BACKUP',
  );

  static List<String> loadEnvKeys() {
    final out = <String>[];
    void addRaw(String raw) {
      for (final part in raw.split(RegExp(r'[,;\s]+'))) {
        final k = part.trim();
        if (k.isNotEmpty && !out.contains(k)) out.add(k);
      }
    }

    addRaw(_envPool);
    addRaw(_envPrimary);
    addRaw(_envBackup);
    return out;
  }

  final List<String> _keys;
  final http.Client _http;
  final DateTime Function() _clock;
  final List<String> models;
  final int maxRpmPerKey;
  final int maxTpmPerKey;
  final int maxRpdPerKey;
  final Duration timeout;
  late final List<_KeyBudget> _budgets;
  int _rrCursor = 0;

  bool get hasKeys => _keys.isNotEmpty;
  int get keyCount => _keys.length;

  /// Auto-detects the right Google endpoint based on API key format:
  /// - `AQ.` prefix -> Vertex AI Express Mode (`aiplatform.googleapis.com`)
  /// - `AIza` / other -> Gemini Developer API (`generativelanguage.googleapis.com`)
  static Uri endpointForKey(String apiKey, String model) {
    final trimmed = apiKey.trim();
    if (trimmed.startsWith('AQ.')) {
      return Uri.parse(
        'https://aiplatform.googleapis.com/v1/publishers/google/models/$model:generateContent',
      );
    }
    return Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );
  }

  List<GeminiKeyUsageSnapshot> usageSnapshots() {
    final now = _clock();
    return [
      for (var i = 0; i < _budgets.length; i++)
        () {
          final b = _budgets[i]..prune(now);
          return GeminiKeyUsageSnapshot(
            keyIndex: i,
            rpmUsed: b.rpm,
            tpmUsed: b.tpm,
            rpdUsed: b.rpdCount,
            coolingDown: b.cooldownUntil != null,
          );
        }(),
    ];
  }

  /// Picks healthy key indexes ordered by lowest normalized load across
  /// (RPM, TPM, RPD), breaking ties with a rotating round-robin cursor.
  List<int> _candidateKeyOrder(DateTime now, int estimatedTokens) {
    final scored = <({int idx, double load, int rrOffset})>[];
    final n = _keys.length;
    for (var step = 0; step < n; step++) {
      final idx = (_rrCursor + step) % n;
      final b = _budgets[idx]..prune(now);
      if (b.cooldownUntil != null) continue;
      if (b.rpm >= maxRpmPerKey) continue;
      if (b.tpm + estimatedTokens > maxTpmPerKey) continue;
      if (b.rpdCount >= maxRpdPerKey) continue;
      final rpmRatio = b.rpm / math.max(1, maxRpmPerKey);
      final tpmRatio = (b.tpm + estimatedTokens) / math.max(1, maxTpmPerKey);
      final rpdRatio = b.rpdCount / math.max(1, maxRpdPerKey);
      final load = math.max(rpmRatio, math.max(tpmRatio, rpdRatio));
      scored.add((idx: idx, load: load, rrOffset: step));
    }
    scored.sort((a, b) {
      final c = a.load.compareTo(b.load);
      return c != 0 ? c : a.rrOffset.compareTo(b.rrOffset);
    });
    return [for (final s in scored) s.idx];
  }

  Future<({Map<String, dynamic> body, String model, int keyIndex})>
  generateContent({
    required Map<String, dynamic> requestBody,
    int estimatedTokens = 1600,
  }) async {
    if (_keys.isEmpty) {
      throw const GeminiPoolException(
        'Layanan AI belum dikonfigurasi pada server maupun .env lokal.',
      );
    }

    int? lastStatus;
    String? lastError;

    for (final model in models) {
      final now = _clock();
      final order = _candidateKeyOrder(now, estimatedTokens);
      if (order.isEmpty) {
        lastStatus = 429;
        lastError =
            'Seluruh kuota RPM/TPM/RPD AI sedang penuh. Tunggu beberapa detik lalu coba lagi.';
        continue;
      }

      for (final idx in order) {
        final key = _keys[idx];
        final budget = _budgets[idx];
        final attemptTime = _clock();
        budget.recordAttempt(attemptTime, estimatedTokens);
        _rrCursor = (idx + 1) % _keys.length;

        final uri = endpointForKey(key, model);
        http.Response res;
        try {
          res = await _http
              .post(
                uri,
                headers: {
                  'Content-Type': 'application/json',
                  'x-goog-api-key': key,
                },
                body: jsonEncode(requestBody),
              )
              .timeout(timeout);
        } on TimeoutException {
          budget.cooldownUntil = attemptTime.add(const Duration(seconds: 15));
          lastStatus = 504;
          lastError = 'Permintaan AI melebihi batas waktu.';
          continue;
        } catch (_) {
          lastStatus = 503;
          lastError = 'Gagal terhubung ke layanan AI. Periksa koneksi internet.';
          continue;
        }

        if (res.statusCode >= 200 && res.statusCode < 300) {
          final decoded = jsonDecode(res.body) as Map<String, dynamic>;
          final usage = decoded['usageMetadata'];
          if (usage is Map && usage['totalTokenCount'] is num) {
            budget.adjustLastTokens((usage['totalTokenCount'] as num).round());
          }
          return (body: decoded, model: model, keyIndex: idx);
        }

        lastStatus = res.statusCode;
        if (res.statusCode == 429 || res.statusCode == 503) {
          final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
          final isDaily = res.body.toLowerCase().contains('per day') ||
              res.body.toLowerCase().contains('daily');
          budget.cooldownUntil = isDaily
              ? DateTime.utc(
                  attemptTime.toUtc().year,
                  attemptTime.toUtc().month,
                  attemptTime.toUtc().day + 1,
                )
              : attemptTime.add(
                  Duration(seconds: (retryAfter ?? 60).clamp(15, 300)),
                );
          lastError = 'Kuota AI sementara penuh (HTTP ${res.statusCode}).';
          continue;
        }

        if (res.statusCode == 401 || res.statusCode == 403) {
          budget.cooldownUntil = attemptTime.add(const Duration(minutes: 15));
          lastError = 'Kunci AI ditolak oleh server (HTTP ${res.statusCode}).';
          continue;
        }

        // Non-retryable payload/model issue: try next model tier if available.
        lastError = 'Layanan AI mengembalikan HTTP ${res.statusCode}.';
        break;
      }
    }

    throw GeminiPoolException(
      lastError ?? 'Layanan AI sementara tidak tersedia.',
      statusCode: lastStatus,
    );
  }
}
