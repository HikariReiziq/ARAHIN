import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_tabs.dart';
import '../data/building_providers.dart';
import '../positioning/positioning_providers.dart';
import '../routing/routing_providers.dart';
import '../ui/navigation/app_shell.dart';
import 'assistant_models.dart';
import 'gemini_config.dart';
import 'gemini_key_storage.dart';
import 'gemini_rest_client.dart';
import 'navigation_tool_executor.dart';
import 'offline_navigation_fallback.dart';

/// Verification status of the user-configured Gemini API key.
enum GeminiKeyStatus {
  unset,
  savedUnverified,
  testing,
  verified,
  failed,
}

/// Runtime state of the user's Gemini API key stored via [GeminiKeyStorage].
class GeminiKeyState {
  const GeminiKeyState({
    this.apiKey = '',
    this.status = GeminiKeyStatus.unset,
    this.statusMessage,
    this.keyEpoch = 0,
    this.loaded = false,
  });

  final String apiKey;
  final GeminiKeyStatus status;
  final String? statusMessage;

  /// Incremented whenever the stored key is saved, replaced, or deleted so
  /// in-flight requests from an earlier key are safely ignored.
  final int keyEpoch;
  final bool loaded;

  bool get hasKey => apiKey.trim().isNotEmpty;

  GeminiKeyState copyWith({
    String? apiKey,
    GeminiKeyStatus? status,
    String? statusMessage,
    bool clearStatusMessage = false,
    int? keyEpoch,
    bool? loaded,
  }) {
    return GeminiKeyState(
      apiKey: apiKey ?? this.apiKey,
      status: status ?? this.status,
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
      keyEpoch: keyEpoch ?? this.keyEpoch,
      loaded: loaded ?? this.loaded,
    );
  }
}

/// Secure storage provider for the Gemini API key (overridable in tests).
final geminiKeyStorageProvider = Provider<GeminiKeyStorage>(
  (ref) => const FlutterSecureGeminiKeyStorage(),
);

/// Manages loading, saving, testing, and deleting the user's Gemini API key
/// without requiring app restart or APK rebuild.
class GeminiKeyNotifier extends Notifier<GeminiKeyState> {
  @override
  GeminiKeyState build() {
    Future.microtask(_loadSavedKey);
    return const GeminiKeyState();
  }

  Future<void> _loadSavedKey() async {
    final saved = await ref.read(geminiKeyStorageProvider).readKey();
    if (!ref.mounted) return;
    // Do not clobber if the user already saved/deleted a key before initial load finished.
    if (state.keyEpoch > 0) return;

    if (saved != null && saved.isNotEmpty) {
      state = state.copyWith(
        apiKey: saved,
        status: GeminiKeyStatus.savedUnverified,
        statusMessage: 'API key tersimpan (ketuk Simpan & Uji Koneksi untuk verifikasi).',
        loaded: true,
      );
    } else {
      state = state.copyWith(
        apiKey: '',
        status: GeminiKeyStatus.unset,
        statusMessage: 'API key belum diatur.',
        loaded: true,
      );
    }
  }

  /// Validates [rawKey], stores it securely, bumps [keyEpoch], and runs a single
  /// minimal live test request on [GeminiConfig.defaultModelName].
  Future<bool> saveAndTestKey(String rawKey) async {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        status: GeminiKeyStatus.failed,
        statusMessage: 'API key tidak boleh kosong atau hanya spasi.',
      );
      return false;
    }

    final nextEpoch = state.keyEpoch + 1;
    await ref.read(geminiKeyStorageProvider).writeKey(trimmed);
    if (!ref.mounted) return false;

    state = GeminiKeyState(
      apiKey: trimmed,
      status: GeminiKeyStatus.testing,
      statusMessage: 'Sedang menguji koneksi ke ${GeminiConfig.defaultModelName}...',
      keyEpoch: nextEpoch,
      loaded: true,
    );

    final testClient = GeminiRestClient(
      apiKey: trimmed,
      httpClient: ref.read(assistantHttpClientProvider),
    );

    try {
      await testClient.testConnection();
      if (!ref.mounted || state.keyEpoch != nextEpoch) return false;
      state = state.copyWith(
        status: GeminiKeyStatus.verified,
        statusMessage:
            'Koneksi berhasil (${GeminiConfig.defaultModelName}).',
      );
      return true;
    } on GeminiApiException catch (e) {
      if (!ref.mounted || state.keyEpoch != nextEpoch) return false;
      state = state.copyWith(
        status: GeminiKeyStatus.failed,
        statusMessage: e.userMessage,
      );
      return false;
    } catch (_) {
      if (!ref.mounted || state.keyEpoch != nextEpoch) return false;
      state = state.copyWith(
        status: GeminiKeyStatus.failed,
        statusMessage: 'Gagal menguji koneksi ke server Gemini.',
      );
      return false;
    }
  }

  /// Permanently removes the stored key and bumps [keyEpoch].
  Future<void> deleteKey() async {
    final nextEpoch = state.keyEpoch + 1;
    await ref.read(geminiKeyStorageProvider).deleteKey();
    if (!ref.mounted) return;
    state = GeminiKeyState(
      apiKey: '',
      status: GeminiKeyStatus.unset,
      statusMessage: 'API key dihapus. Pencarian lokal tetap tersedia.',
      keyEpoch: nextEpoch,
      loaded: true,
    );
  }
}

final geminiKeyProvider =
    NotifierProvider<GeminiKeyNotifier, GeminiKeyState>(
  GeminiKeyNotifier.new,
);

/// Active runtime Gemini API key (exclusively from [geminiKeyProvider]).
/// Overridable in tests; never logged or exposed.
final geminiApiKeyProvider = Provider<String>(
  (ref) => ref.watch(geminiKeyProvider.select((s) => s.apiKey)),
);

/// Injectable HTTP client for [GeminiRestClient] (overridable with MockClient in tests).
final assistantHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Automatically recreated whenever [geminiApiKeyProvider] changes without app restart.
final geminiRestClientProvider = Provider<GeminiRestClient>((ref) {
  return GeminiRestClient(
    apiKey: ref.watch(geminiApiKeyProvider),
    httpClient: ref.watch(assistantHttpClientProvider),
  );
});

/// Manages in-memory Assistant chat state, Gemini REST calls, offline fallback,
/// and route card activation. Survives tab switches inside the app session.
class AssistantChatNotifier extends Notifier<AssistantChatState> {
  int _messageSeq = 0;

  @override
  AssistantChatState build() {
    // When the API key changes or is deleted, reset raw Gemini protocol history
    // while keeping visible chat messages, position, calibration, and destination intact.
    ref.listen<int>(
      geminiKeyProvider.select((s) => s.keyEpoch),
      (prev, next) {
        if (prev != null && prev != next) {
          state = state.copyWith(
            geminiHistory: const [],
            historyKeyEpoch: next,
            isLoading: false,
            clearError: true,
          );
        }
      },
    );

    return AssistantChatState(
      messages: [
        AssistantMessage(
          id: 'welcome',
          source: AssistantSource.offlineFallback,
          text:
              'Halo! Saya asisten navigasi Tower 2 ITS. Contoh: "antar aku ke lab 904" atau "aku kebelet kencing".',
          timestamp: DateTime.now(),
        ),
      ],
      historyKeyEpoch: ref.read(geminiKeyProvider).keyEpoch,
    );
  }

  String _nextId() => 'msg_${++_messageSeq}';

  /// Stops active navigation and invalidates any in-flight route proposals.
  void stopActiveNavigation() {
    ref.read(routeSelectionProvider.notifier).clear();
    final clearedMessages =
        state.messages.map((m) => m.clearRouteProposal()).toList(growable: false);
    state = state.copyWith(
      messages: clearedMessages,
      navigationEpoch: state.navigationEpoch + 1,
    );
  }

  /// Sends a user message: tries Gemini REST when API key is configured,
  /// falling back cleanly to local alias/A* navigation on missing key/offline/API errors.
  Future<void> sendMessage(String rawInput) async {
    final text = rawInput.trim();
    if (text.isEmpty || state.isLoading) return;

    final building = ref.read(buildingDataProvider).asData?.value;
    final router = ref.read(aStarRouterProvider);
    if (building == null || router == null) {
      state = state.copyWith(
        lastError: 'Data gedung belum selesai dimuat.',
      );
      return;
    }

    final startEpoch = state.navigationEpoch;
    final startKeyEpoch = ref.read(geminiKeyProvider).keyEpoch;
    final userMessage = AssistantMessage(
      id: _nextId(),
      source: AssistantSource.user,
      text: text,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      messages: [...state.messages, userMessage],
      isLoading: true,
      clearError: true,
    );

    final executor = NavigationToolExecutor(
      building: building,
      router: router,
      getCurrentPosition: () => ref.read(positioningProvider).position,
      onStopNavigation: stopActiveNavigation,
      userInput: text,
    );
    final client = ref.read(geminiRestClientProvider);

    // If API key is not configured, run local fallback directly and guide user.
    if (!client.hasApiKey) {
      _applyOfflineFallback(
        input: text,
        executor: executor,
        building: building,
        startEpoch: startEpoch,
        notice: 'Atur API key di Debug & Kalibrasi. Pencarian lokal aktif.',
      );
      return;
    }

    try {
      // Never reuse raw protocol history/thoughtSignatures from a different model or old key.
      final compatibleHistory =
          (state.historyModelName == GeminiRestClient.modelName &&
                  state.historyKeyEpoch == startKeyEpoch)
              ? state.geminiHistory
              : const <Map<String, dynamic>>[];

      final result = await client.sendMessage(
        userMessage: text,
        history: compatibleHistory,
        executor: executor,
      );

      // Ignore stale response if the user replaced or deleted the API key mid-flight!
      if (ref.read(geminiKeyProvider).keyEpoch != startKeyEpoch) {
        state = state.copyWith(isLoading: false);
        return;
      }

      // Guard against stale response reactivating navigation stopped mid-flight.
      final isStaleNav =
          !result.stoppedNavigation && state.navigationEpoch != startEpoch;

      final assistantMsg = AssistantMessage(
        id: _nextId(),
        source: AssistantSource.gemini,
        text: result.replyText,
        timestamp: DateTime.now(),
        routeProposal: isStaleNav ? null : result.routeProposal,
      );

      state = state.copyWith(
        messages: [...state.messages, assistantMsg],
        geminiHistory: result.updatedHistory,
        historyModelName: GeminiRestClient.modelName,
        historyKeyEpoch: startKeyEpoch,
        isLoading: false,
        clearError: true,
      );
    } on GeminiApiException catch (e) {
      if (ref.read(geminiKeyProvider).keyEpoch != startKeyEpoch) {
        state = state.copyWith(isLoading: false);
        return;
      }
      if (e.shouldTriggerOfflineFallback) {
        _applyOfflineFallback(
          input: text,
          executor: executor,
          building: building,
          startEpoch: startEpoch,
          notice: e.userMessage,
        );
      } else {
        final errMsg = AssistantMessage(
          id: _nextId(),
          source: AssistantSource.systemError,
          text: e.userMessage,
          timestamp: DateTime.now(),
        );
        state = state.copyWith(
          messages: [...state.messages, errMsg],
          isLoading: false,
          lastError: e.userMessage,
        );
      }
    } catch (_) {
      if (ref.read(geminiKeyProvider).keyEpoch != startKeyEpoch) {
        state = state.copyWith(isLoading: false);
        return;
      }
      _applyOfflineFallback(
        input: text,
        executor: executor,
        building: building,
        startEpoch: startEpoch,
        notice: 'Gemini sementara tidak tersedia. Pencarian lokal aktif.',
      );
    }
  }

  void _applyOfflineFallback({
    required String input,
    required NavigationToolExecutor executor,
    required dynamic building,
    required int startEpoch,
    String? notice,
  }) {
    final fallback = OfflineNavigationFallback(
      building: building,
      executor: executor,
    );
    final res = fallback.handle(input);

    final isStaleNav =
        !res.stoppedNavigation && state.navigationEpoch != startEpoch;

    final reply = AssistantMessage(
      id: _nextId(),
      source: AssistantSource.offlineFallback,
      text: res.text,
      timestamp: DateTime.now(),
      routeProposal: isStaleNav ? null : res.routeProposal,
      clarificationOptions: res.clarificationOptions,
    );

    state = state.copyWith(
      messages: [...state.messages, reply],
      isLoading: false,
      lastError: notice,
      clearError: notice == null,
    );
  }

  /// Activates a [RouteProposal] in live navigation mode from the latest actual
  /// position (never snapping originId to a discrete corridor node) and switches
  /// to Finder. Returns `false` if position is still unset.
  bool activateRouteProposal(RouteProposal proposal) {
    final building = ref.read(buildingDataProvider).asData?.value;
    final router = ref.read(aStarRouterProvider);
    final pos = ref.read(positioningProvider).position;

    if (building == null || router == null) return false;
    final dest = building.nodeById(proposal.placeId);
    if (dest == null) return false;

    // Always set live navigation destination + connector constraint so once the
    // user anchors on Map/Scan, the route starts directly from actual position.
    ref.read(routeSelectionProvider.notifier).startLiveNavigation(
          destinationId: dest.id,
          requiredTransitionKind: proposal.requiredTransitionKind,
        );

    if (pos == null) {
      return false;
    }

    ref.read(selectedFloorProvider.notifier).selectFloor(pos.floor);
    ref.read(selectedTabProvider.notifier).select(AppTab.finder);
    return true;
  }
}

final assistantChatProvider =
    NotifierProvider<AssistantChatNotifier, AssistantChatState>(
  AssistantChatNotifier.new,
);
