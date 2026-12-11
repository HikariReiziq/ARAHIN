import '../data/models/building_data.dart';

/// Origin of a chat message shown in the Assistant screen.
enum AssistantSource {
  user,
  gemini,
  offlineFallback,
  systemError,
}

/// Actionable route card proposed by either Gemini `start_navigation` or offline fallback.
///
/// Distance is ALWAYS computed by local A* routing (excluding lift/stairs weights),
/// or `null` when the user's current position has not been anchored yet.
class RouteProposal {
  const RouteProposal({
    required this.placeId,
    required this.placeName,
    required this.destinationFloor,
    this.walkingDistanceM,
    this.viaConnectorName,
    this.originFloor,
    this.requiresPosition = false,
    this.requiredTransitionKind,
  });

  final String placeId;
  final String placeName;
  final int destinationFloor;
  final double? walkingDistanceM;
  final String? viaConnectorName;
  final int? originFloor;
  final bool requiresPosition;
  final EdgeKind? requiredTransitionKind;
}

/// A single chat bubble displayed in the Assistant conversation list.
class AssistantMessage {
  AssistantMessage({
    required this.id,
    required this.source,
    required this.text,
    required this.timestamp,
    this.routeProposal,
    List<BuildingNode> clarificationOptions = const [],
  }) : clarificationOptions = List.unmodifiable(clarificationOptions);

  final String id;
  final AssistantSource source;
  final String text;
  final DateTime timestamp;
  final RouteProposal? routeProposal;
  final List<BuildingNode> clarificationOptions;

  AssistantMessage clearRouteProposal() {
    return AssistantMessage(
      id: id,
      source: source,
      text: text,
      timestamp: timestamp,
      routeProposal: null,
      clarificationOptions: clarificationOptions,
    );
  }
}

/// Full state of the Assistant tab (persisted across tab switches in memory).
class AssistantChatState {
  AssistantChatState({
    List<AssistantMessage> messages = const [],
    List<Map<String, dynamic>> geminiHistory = const [],
    this.historyModelName,
    this.historyKeyEpoch = 0,
    this.isLoading = false,
    this.lastError,
    this.navigationEpoch = 0,
  })  : messages = List.unmodifiable(messages),
        geminiHistory = List.unmodifiable(geminiHistory);

  final List<AssistantMessage> messages;

  /// Raw intact `contents` turns for Gemini REST `generateContent`, preserving
  /// original `parts` ordering and `thoughtSignature` fields verbatim.
  final List<Map<String, dynamic>> geminiHistory;

  /// Model name that produced [geminiHistory], so switching models resets
  /// protocol history without discarding visible UI messages.
  final String? historyModelName;

  /// Key epoch that produced [geminiHistory], so replacing/deleting the API key
  /// resets protocol history without discarding visible UI messages.
  final int historyKeyEpoch;

  final bool isLoading;
  final String? lastError;

  /// Monotonic counter incremented when navigation is stopped so stale
  /// in-flight responses cannot re-activate a stopped route.
  final int navigationEpoch;

  AssistantChatState copyWith({
    List<AssistantMessage>? messages,
    List<Map<String, dynamic>>? geminiHistory,
    String? historyModelName,
    int? historyKeyEpoch,
    bool? isLoading,
    String? lastError,
    bool clearError = false,
    int? navigationEpoch,
  }) {
    return AssistantChatState(
      messages: messages ?? this.messages,
      geminiHistory: geminiHistory ?? this.geminiHistory,
      historyModelName: historyModelName ?? this.historyModelName,
      historyKeyEpoch: historyKeyEpoch ?? this.historyKeyEpoch,
      isLoading: isLoading ?? this.isLoading,
      lastError: clearError ? null : (lastError ?? this.lastError),
      navigationEpoch: navigationEpoch ?? this.navigationEpoch,
    );
  }
}
