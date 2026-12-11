import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/building_providers.dart';
import '../data/models/building_data.dart';
import 'astar_router.dart';
import 'route_result.dart';

/// Currently selected floor shown on the Map screen.
class SelectedFloorNotifier extends Notifier<int> {
  @override
  int build() => 7;

  void selectFloor(int floor) {
    state = floor;
  }
}

final selectedFloorProvider = NotifierProvider<SelectedFloorNotifier, int>(
  SelectedFloorNotifier.new,
);

/// Mode of the current route selection.
enum RouteMode {
  /// Manual route preview between two chosen places (`originId` -> `destinationId`).
  manualPreview,

  /// Live navigation from the user's actual [UserPosition] to `destinationId`.
  liveNavigation,
}

/// Selected origin, destination, mode, and optional vertical connector constraint.
class RouteSelection {
  const RouteSelection({
    this.originId,
    this.destinationId,
    this.mode = RouteMode.manualPreview,
    this.requiredTransitionKind,
  });

  final String? originId;
  final String? destinationId;
  final RouteMode mode;

  /// Optional constraint for floor transitions (e.g. [EdgeKind.lift] when user
  /// explicitly requested traveling via lift).
  final EdgeKind? requiredTransitionKind;

  bool get isLiveNavigation => mode == RouteMode.liveNavigation;
  bool get hasBoth => originId != null && destinationId != null;
  bool get hasManualBoth =>
      mode == RouteMode.manualPreview &&
      originId != null &&
      destinationId != null;
  bool get hasAny => originId != null || destinationId != null;

  RouteSelection copyWith({
    String? originId,
    bool clearOrigin = false,
    String? destinationId,
    bool clearDestination = false,
    RouteMode? mode,
    EdgeKind? requiredTransitionKind,
    bool clearRequiredTransitionKind = false,
  }) {
    return RouteSelection(
      originId: clearOrigin ? null : (originId ?? this.originId),
      destinationId: clearDestination
          ? null
          : (destinationId ?? this.destinationId),
      mode: mode ?? this.mode,
      requiredTransitionKind: clearRequiredTransitionKind
          ? null
          : (requiredTransitionKind ?? this.requiredTransitionKind),
    );
  }
}

class RouteSelectionNotifier extends Notifier<RouteSelection> {
  @override
  RouteSelection build() => const RouteSelection();

  /// Sets a manual origin for route preview without moving the user's position marker.
  void setOrigin(String? nodeId) {
    state = RouteSelection(
      originId: nodeId,
      destinationId: state.destinationId,
      mode: RouteMode.manualPreview,
      requiredTransitionKind: null,
    );
  }

  /// Sets the destination node. Preserves live navigation mode if already active.
  void setDestination(String? nodeId, {EdgeKind? requiredTransitionKind}) {
    state = RouteSelection(
      originId: state.mode == RouteMode.liveNavigation ? null : state.originId,
      destinationId: nodeId,
      mode: state.mode,
      requiredTransitionKind: requiredTransitionKind,
    );
  }

  /// Starts live navigation from the user's actual position to [destinationId].
  void startLiveNavigation({
    required String destinationId,
    EdgeKind? requiredTransitionKind,
  }) {
    state = RouteSelection(
      originId: null,
      destinationId: destinationId,
      mode: RouteMode.liveNavigation,
      requiredTransitionKind: requiredTransitionKind,
    );
  }

  /// Switches origin to live user position while preserving destination if set.
  void useCurrentPositionAsOrigin() {
    state = RouteSelection(
      originId: null,
      destinationId: state.destinationId,
      mode: RouteMode.liveNavigation,
      requiredTransitionKind: state.requiredTransitionKind,
    );
  }

  void swap() {
    if (state.isLiveNavigation) return;
    state = RouteSelection(
      originId: state.destinationId,
      destinationId: state.originId,
      mode: RouteMode.manualPreview,
      requiredTransitionKind: null,
    );
  }

  void clear() {
    state = const RouteSelection();
  }
}

final routeSelectionProvider =
    NotifierProvider<RouteSelectionNotifier, RouteSelection>(
      RouteSelectionNotifier.new,
    );

/// Provides an [AStarRouter] once [buildingDataProvider] has loaded.
final aStarRouterProvider = Provider<AStarRouter?>((ref) {
  final buildingAsync = ref.watch(buildingDataProvider);
  return buildingAsync.whenData(AStarRouter.new).value;
});

/// Computes the manual preview [RouteResult] between two chosen places.
final manualPreviewRouteProvider = Provider<RouteResult?>((ref) {
  final router = ref.watch(aStarRouterProvider);
  final selection = ref.watch(routeSelectionProvider);
  if (router == null || !selection.hasManualBoth) {
    return null;
  }
  return router.findRoute(
    selection.originId!,
    selection.destinationId!,
    requiredTransitionKind: selection.requiredTransitionKind,
  );
});
