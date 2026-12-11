import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_tabs.dart';
import '../data/building_providers.dart';
import '../data/models/building_data.dart';
import '../routing/astar_router.dart';
import '../routing/route_result.dart';
import '../routing/routing_providers.dart';
import '../sensors/sensor_providers.dart';
import '../ui/navigation/app_shell.dart';
import 'barometer_floor_detector.dart';
import 'calibration_storage.dart';
import 'positioning_math.dart';
import 'positioning_state.dart';

/// Storage provider for persisted calibration values (overridable in tests).
final calibrationStorageProvider = Provider<CalibrationStorage>(
  (ref) => const SharedPreferencesCalibrationStorage(),
);

/// Result of completing a step-length calibration session.
class StepCalibrationResult {
  const StepCalibrationResult.success({
    required this.steps,
    required this.stepLengthM,
  })  : isSuccess = true,
        errorMessage = null;

  const StepCalibrationResult.failure(this.errorMessage)
      : isSuccess = false,
        steps = 0,
        stepLengthM = null;

  final bool isSuccess;
  final int steps;
  final double? stepLengthM;
  final String? errorMessage;
}

/// Manages heading calibration, step-length calibration, anchor positioning,
/// and dead-reckoning updates.
class PositioningNotifier extends Notifier<PositioningState> {
  final BarometerFloorDetector _floorDetector = BarometerFloorDetector();

  @override
  PositioningState build() {
    Future.microtask(_loadSavedCalibration);
    return const PositioningState();
  }

  Future<void> _loadSavedCalibration() async {
    try {
      final stored = await ref.read(calibrationStorageProvider).load();
      state = state.copyWith(
        stepLengthM: stored.stepLengthM ?? state.stepLengthM,
        hasStepCalibration: stored.stepLengthM != null,
        headingOffsetDeg: stored.headingOffsetDeg ?? state.headingOffsetDeg,
        hasHeadingCalibration:
            state.hasHeadingCalibration || stored.headingOffsetDeg != null,
        headingCalibrationRequiresRecalibration: false,
        calibrationLoaded: true,
      );
    } catch (_) {
      state = state.copyWith(calibrationLoaded: true);
    }
  }

  /// Preserves saved heading and step calibrations across background/relog
  /// cycles without clearing them.
  void onHeadingSessionInterrupted() {
    // Intentionally keep saved heading & step calibration intact across relog/resume.
  }

  /// Updates latest raw yaw from `TYPE_GAME_ROTATION_VECTOR`.
  void onYawReading(double yawGameDeg) {
    if (!yawGameDeg.isFinite) return;
    state = state.copyWith(latestYawGameDeg: yawGameDeg);
  }

  /// Updates latest raw pressure from `TYPE_PRESSURE`, runs barometer floor
  /// detection, and transitions position across paired building connectors when
  /// a sustained 3-second floor change is confirmed.
  void onPressureReading(
    double hpa, {
    DateTime? timestamp,
    BuildingData? buildingOverride,
  }) {
    if (!hpa.isFinite) return;
    final sampleTime = timestamp ?? DateTime.now();

    final currentPos = state.position;
    // If the user anchored before the first pressure sample arrived, capture
    // the first valid runtime reading as the reference pressure.
    if (currentPos != null && _floorDetector.referenceHpa == null) {
      _floorDetector.updateReferenceIfNeeded(hpa);
      final capturedRef = _floorDetector.referenceHpa;
      if (capturedRef != null) {
        state = state.copyWith(
          position: currentPos.copyWith(referencePressureHpa: capturedRef),
        );
      }
    }

    final update = _floorDetector.addSample(hpa: hpa, timestamp: sampleTime);
    if (update.ignoredInvalidSample) {
      return;
    }

    state = state.copyWith(
      latestPressureHpa: hpa,
      smoothedPressureHpa: update.smoothedHpa,
      barometerDeltaHpa: update.deltaHpa,
      clearBarometerDelta: update.deltaHpa == null,
      floorHoldDuration: update.sustainedDuration,
    );

    if (update.floorChanged && state.position != null) {
      _transitionPositionToFloor(
        targetFloor: update.currentFloor,
        newReferencePressureHpa: update.referenceHpa,
        buildingOverride: buildingOverride,
      );
    }
  }

  /// Resets the barometer smoothing window & hold timer when the stream pauses
  /// or the app enters background, preventing un-sampled time from counting.
  void onBarometerStreamPaused() {
    _floorDetector.onStreamPaused();
    if (state.floorHoldDuration != Duration.zero) {
      state = state.copyWith(floorHoldDuration: Duration.zero);
    }
  }

  /// Applies manual floor correction (7 ↔ 9), usable even when barometer hardware
  /// is absent. Moves position to the paired route/nearest vertical connector and
  /// refreshes reference pressure from the actual reading if available.
  void applyManualFloorChange(
    int targetFloor, {
    BuildingData? buildingOverride,
  }) {
    final pos = state.position;
    if (pos == null) {
      ref.read(selectedFloorProvider.notifier).selectFloor(targetFloor);
      return;
    }

    final actualPressure = state.smoothedPressureHpa ?? state.latestPressureHpa;
    _floorDetector.setAnchor(
      floor: targetFloor,
      referenceHpa: actualPressure,
    );

    if (pos.floor == targetFloor) {
      state = state.copyWith(
        position: pos.copyWith(
          referencePressureHpa: actualPressure,
          clearReferencePressure: actualPressure == null,
        ),
        clearBarometerDelta: true,
        floorHoldDuration: Duration.zero,
      );
      ref.read(selectedFloorProvider.notifier).selectFloor(targetFloor);
      return;
    }

    _transitionPositionToFloor(
      targetFloor: targetFloor,
      newReferencePressureHpa: actualPressure,
      buildingOverride: buildingOverride,
    );
  }

  void _transitionPositionToFloor({
    required int targetFloor,
    required double? newReferencePressureHpa,
    BuildingData? buildingOverride,
  }) {
    final pos = state.position;
    if (pos == null) return;

    final building =
        buildingOverride ?? ref.read(buildingDataProvider).asData?.value;

    BuildingNode? pairedConnector;
    if (building != null) {
      final selection = ref.read(routeSelectionProvider);
      final destId = selection.destinationId;
      RouteStep? activeTransition;
      if (destId != null) {
        final router = buildingOverride != null
            ? AStarRouter(buildingOverride)
            : ref.read(aStarRouterProvider);
        final dest = building.nodeById(destId);
        if (router != null && dest != null) {
          final guidance = computeFinderGuidance(
            building: building,
            router: router,
            position: pos,
            headingDeg: state.headingDeg,
            hasHeadingCalibration: state.hasHeadingCalibration,
            destination: dest,
            requiredTransitionKind: selection.requiredTransitionKind,
          );
          activeTransition = guidance?.activeTransition;
        }
      }
      pairedConnector = findConnectorOnTargetFloor(
        building: building,
        currentPosition: pos,
        targetFloor: targetFloor,
        activeTransition: activeTransition,
        preferredKind: selection.requiredTransitionKind,
      );
    }

    final corridor = building?.building.corridor ??
        const CorridorBounds(xMin: 0.0, xMax: 49.6, yMin: -2.8, yMax: 2.8);
    final rawX = pairedConnector?.x ?? pos.x;
    final matched = PositioningMath.mapMatch(
      x: rawX,
      y: 0.0,
      corridor: corridor,
    );

    state = state.copyWith(
      position: UserPosition(
        x: matched.x,
        y: matched.y,
        floor: targetFloor,
        referencePressureHpa: newReferencePressureHpa,
        anchorLabel: pairedConnector?.name ??
            pairedConnector?.id ??
            'Lantai $targetFloor',
      ),
      clearBarometerDelta: newReferencePressureHpa == null,
      floorHoldDuration: Duration.zero,
    );

    ref.read(selectedFloorProvider.notifier).selectFloor(targetFloor);
  }

  /// Calibrates heading assuming the phone is flat and pointing toward Tangga 1 (+X, 90°).
  ///
  /// Returns `true` if a live yaw reading was available and calibrated.
  Future<bool> calibrateHeadingFacingEast({double? overrideYawDeg}) async {
    final yaw = overrideYawDeg ?? state.latestYawGameDeg;
    if (yaw == null || !yaw.isFinite) {
      return false;
    }
    final offset = PositioningMath.computeHeadingOffset(yaw);
    state = state.copyWith(
      latestYawGameDeg: yaw,
      headingOffsetDeg: offset,
      hasHeadingCalibration: true,
      headingCalibrationRequiresRecalibration: false,
    );
    await ref.read(calibrationStorageProvider).saveHeadingOffset(offset);
    return true;
  }

  /// Starts an 8-meter step-length calibration walk from [currentStepCount].
  void startStepCalibration(int currentStepCount) {
    state = state.copyWith(
      stepCalibration: StepCalibrationSession(
        isActive: true,
        startStepCount: currentStepCount,
      ),
    );
  }

  /// Cancels an in-progress step-length calibration walk.
  void cancelStepCalibration() {
    state = state.copyWith(
      stepCalibration: const StepCalibrationSession(),
    );
  }

  /// Finishes the 8-meter walk and persists `L = 8 / steps`.
  Future<StepCalibrationResult> finishStepCalibration(
    int currentStepCount,
  ) async {
    final session = state.stepCalibration;
    if (!session.isActive) {
      return const StepCalibrationResult.failure(
        'Kalibrasi langkah belum dimulai.',
      );
    }
    final steps = currentStepCount - session.startStepCount;
    if (steps <= 0) {
      state = state.copyWith(stepCalibration: const StepCalibrationSession());
      return const StepCalibrationResult.failure(
        'Jumlah langkah 0. Berjalan 8 meter terlebih dahulu sebelum menyimpan.',
      );
    }

    final computed = PositioningMath.computeStepLength(
      steps,
      distanceM: session.targetDistanceM,
    );
    state = state.copyWith(stepCalibration: const StepCalibrationSession());

    if (computed == null) {
      return StepCalibrationResult.failure(
        'Hasil panjang langkah dari $steps langkah tidak valid '
        '(harus antara ${PositioningMath.minValidStepLengthM}–'
        '${PositioningMath.maxValidStepLengthM} m).',
      );
    }

    state = state.copyWith(
      stepLengthM: computed,
      hasStepCalibration: true,
    );
    await ref.read(calibrationStorageProvider).saveStepLength(computed);
    return StepCalibrationResult.success(
      steps: steps,
      stepLengthM: computed,
    );
  }

  /// Resets step length back to default 0.65 m and heading offset to 0°.
  Future<void> resetCalibration() async {
    state = state.copyWith(
      stepLengthM: PositioningMath.defaultStepLengthM,
      hasStepCalibration: false,
      headingOffsetDeg: 0.0,
      hasHeadingCalibration: false,
      headingCalibrationRequiresRecalibration: false,
      stepCalibration: const StepCalibrationSession(),
    );
    await ref.read(calibrationStorageProvider).clear();
  }

  /// Sets the user's anchor position per PRD Section 8:
  /// `x` clamped to corridor, `y = 0`, `floor = active floor`,
  /// `referencePressureHpa = current pressure`.
  void setPositionAnchor({
    required double x,
    required double y,
    required int floor,
    required CorridorBounds corridor,
    String? label,
  }) {
    final matched = PositioningMath.mapMatch(
      x: x,
      y: y,
      corridor: corridor,
    );
    final refPressure = state.smoothedPressureHpa ?? state.latestPressureHpa;
    _floorDetector.setAnchor(floor: floor, referenceHpa: refPressure);
    state = state.copyWith(
      position: UserPosition(
        x: matched.x,
        y: matched.y,
        floor: floor,
        referencePressureHpa: refPressure,
        anchorLabel: label,
      ),
      clearBarometerDelta: true,
      floorHoldDuration: Duration.zero,
    );
  }

  /// Clears the current user position.
  void clearPosition() {
    _floorDetector.onStreamPaused();
    state = state.copyWith(
      clearPosition: true,
      clearBarometerDelta: true,
      floorHoldDuration: Duration.zero,
    );
  }

  /// Advances user position by one dead-reckoning step along current live heading.
  void onStepDetected(CorridorBounds corridor) {
    final pos = state.position;
    final heading = state.headingDeg;
    if (pos == null || heading == null) return;
    final next = PositioningMath.applyDeadReckoningStep(
      x: pos.x,
      y: pos.y,
      headingDeg: heading,
      stepLengthM: state.stepLengthM,
      corridor: corridor,
    );
    state = state.copyWith(
      position: pos.copyWith(x: next.x, y: next.y),
    );
  }

  /// Simulates [count] steps for debug testing, updating both step count and dead reckoning.
  void simulateSteps(int count, {CorridorBounds? corridor}) {
    if (count <= 0) return;
    final stepNotifier = ref.read(stepCountProvider.notifier);
    final bounds = corridor ??
        ref.read(buildingDataProvider).asData?.value.building.corridor;
    for (var i = 0; i < count; i++) {
      stepNotifier.increment();
      if (bounds != null) {
        onStepDetected(bounds);
      }
    }
  }
}

final positioningProvider =
    NotifierProvider<PositioningNotifier, PositioningState>(
  PositioningNotifier.new,
);

/// True when live navigation from actual user position is active.
final isLiveNavigationActiveProvider = Provider<bool>((ref) {
  final selection = ref.watch(routeSelectionProvider);
  final hasPosition = ref.watch(
    positioningProvider.select((s) => s.position != null),
  );
  return hasPosition &&
      selection.destinationId != null &&
      (selection.isLiveNavigation || selection.originId == null);
});

/// True when positioning sensors should run: Finder, Debug, or Map during
/// active live navigation — always gated on foreground app resume.
final positioningSensorsNeededProvider = Provider<bool>((ref) {
  final isResumed = ref.watch(isAppResumedProvider);
  if (!isResumed) return false;

  final tab = ref.watch(selectedTabProvider);
  if (tab == AppTab.debug || tab == AppTab.finder) {
    return true;
  }
  if (tab == AppTab.map) {
    return ref.watch(isLiveNavigationActiveProvider);
  }
  return false;
});

/// Keeps positioning fed by the shared sensor stream providers while active,
/// ensuring zero duplicate hardware listeners and zero double step counting.
final positioningSensorBridgeProvider = Provider.autoDispose<void>((ref) {
  final active = ref.watch(positioningSensorsNeededProvider);
  final notifier = ref.read(positioningProvider.notifier);

  ref.listen<bool>(isAppResumedProvider, (prev, next) {
    if (prev == true && next == false) {
      notifier.onHeadingSessionInterrupted();
    }
  });

  void pauseBarometerSafely() {
    Future.microtask(() {
      try {
        notifier.onBarometerStreamPaused();
      } catch (_) {
        // Ignore if ProviderContainer has already been disposed.
      }
    });
  }

  if (!active) {
    pauseBarometerSafely();
    return;
  }

  ref.onDispose(pauseBarometerSafely);

  ref.listen<AsyncValue<dynamic>>(gameRotationStreamProvider, (_, next) {
    next.whenData((reading) {
      ref.read(positioningProvider.notifier).onYawReading(reading.yawDeg);
    });
  });

  ref.listen<AsyncValue<dynamic>>(pressureStreamProvider, (_, next) {
    next.whenData((reading) {
      final int tsNs = reading.timestampNs as int;
      final timestamp = tsNs > 0
          ? DateTime.fromMicrosecondsSinceEpoch(tsNs ~/ 1000, isUtc: true)
          : DateTime.now();
      ref
          .read(positioningProvider.notifier)
          .onPressureReading(reading.hpa, timestamp: timestamp);
    });
  });

  ref.listen<AsyncValue<dynamic>>(stepDetectorStreamProvider, (_, next) {
    next.whenData((_) {
      final bounds =
          ref.read(buildingDataProvider).asData?.value.building.corridor;
      if (bounds != null) {
        ref.read(positioningProvider.notifier).onStepDetected(bounds);
      }
    });
  });
});

/// Snapshot of live Finder guidance computed from user position, heading, and A* route.
class FinderGuidance {
  const FinderGuidance({
    required this.destination,
    required this.route,
    required this.nextWaypoint,
    required this.arrowAngleDeg,
    required this.remainingWalkDistanceM,
    required this.remainingCorridorDistanceM,
    required this.isHeadingValid,
    required this.hasHeadingCalibration,
    required this.hasLiveYaw,
    required this.isAligned,
    required this.hasArrived,
    required this.needsFloorChange,
    this.isWaitingForFloorChange = false,
    this.activeTransition,
    this.floorChangeInstruction,
    this.doorSide,
  });

  final BuildingNode destination;
  final RouteResult route;
  final BuildingNode nextWaypoint;

  /// Relative turn angle in `[-180, 180)` degrees, or `null` when heading is
  /// uncalibrated or lacks a live yaw reading.
  final double? arrowAngleDeg;

  /// Remaining walking distance in meters (lift/stairs weights excluded).
  final double remainingWalkDistanceM;

  /// Remaining horizontal corridor distance to destination on destination floor.
  final double remainingCorridorDistanceM;

  /// True ONLY when heading was calibrated in the current session AND a live
  /// yaw sample has been received.
  final bool isHeadingValid;
  final bool hasHeadingCalibration;
  final bool hasLiveYaw;

  /// True ONLY when [isHeadingValid] is true and `|arrowAngleDeg| < 15°`.
  final bool isAligned;

  /// True when on destination floor and remaining corridor distance <= 2.0 m.
  final bool hasArrived;

  /// True when user must take lift/stairs to reach destination floor.
  final bool needsFloorChange;

  /// True when user has reached the lift/stairs connector and is waiting for
  /// barometer detection or manual floor confirmation.
  final bool isWaitingForFloorChange;

  /// The lift/stairs transition step for the cross-floor route, if any.
  final RouteStep? activeTransition;

  final String? floorChangeInstruction;
  final DoorSide? doorSide;
}

/// Computes live [FinderGuidance] from the user's current position and chosen destination.
final finderGuidanceProvider = Provider<FinderGuidance?>((ref) {
  final building = ref.watch(buildingDataProvider).asData?.value;
  final router = ref.watch(aStarRouterProvider);
  final positioning = ref.watch(positioningProvider);
  final selection = ref.watch(routeSelectionProvider);

  final pos = positioning.position;
  final destId = selection.destinationId;
  if (building == null || router == null || pos == null || destId == null) {
    return null;
  }

  final destination = building.nodeById(destId);
  if (destination == null) return null;

  return computeFinderGuidance(
    building: building,
    router: router,
    position: pos,
    headingDeg: positioning.headingDeg,
    hasHeadingCalibration: positioning.hasHeadingCalibration,
    destination: destination,
    requiredTransitionKind: selection.requiredTransitionKind,
  );
});

/// Unified route displayed on [MapScreen]:
/// - During live navigation (or when destination is set with a known user position
///   and no manual origin override), uses the exact [FinderGuidance.route] computed
///   from actual [UserPosition] so Map and Finder share identical geometry & distance.
/// - During manual route preview (both manual origin and destination chosen),
///   uses [manualPreviewRouteProvider] without altering the user's blue marker.
final activeRouteProvider = Provider<RouteResult?>((ref) {
  final isLive = ref.watch(isLiveNavigationActiveProvider);
  if (isLive) {
    return ref.watch(finderGuidanceProvider)?.route;
  }
  return ref.watch(manualPreviewRouteProvider);
});

/// Pure function computing [FinderGuidance] for a given position, heading, and destination.
FinderGuidance? computeFinderGuidance({
  required BuildingData building,
  required AStarRouter router,
  required UserPosition position,
  required double? headingDeg,
  required BuildingNode destination,
  bool hasHeadingCalibration = true,
  EdgeKind? requiredTransitionKind,
}) {
  final route = router.findRouteFromPosition(
    x: position.x,
    y: position.y,
    floor: position.floor,
    destinationId: destination.id,
    requiredTransitionKind: requiredTransitionKind,
  );
  if (route == null) return null;

  final currentFloorSegments = route.floorSegments(position.floor);
  final currentSegment = currentFloorSegments.isNotEmpty
      ? currentFloorSegments.first
      : <BuildingNode>[destination];
  final mergedWaypoints =
      PositioningMath.mergeCollinearWaypoints(currentSegment);

  // Pick the first waypoint beyond the 1.5 m reach radius, also skipping any
  // leading waypoint (including the virtual start node) that is at or behind
  // the user along the next segment.
  var targetIndex = 0;
  while (targetIndex < mergedWaypoints.length - 1) {
    final wp = mergedWaypoints[targetIndex];
    final next = mergedWaypoints[targetIndex + 1];
    final distToWp =
        PositioningMath.distance2D(position.x, position.y, wp.x, wp.y);
    final segDx = next.x - wp.x;
    final segDy = next.y - wp.y;
    final userDx = position.x - wp.x;
    final userDy = position.y - wp.y;
    final isPastWaypoint = (userDx * segDx + userDy * segDy) > 0;
    if (distToWp <= PositioningMath.waypointReachRadiusM || isPastWaypoint) {
      targetIndex++;
    } else {
      break;
    }
  }
  final nextWaypoint = mergedWaypoints[targetIndex];

  // Remaining walking distance comes directly from the virtual-start A* route
  // (already excludes lift/stairs transition weights), guaranteeing Map, Finder,
  // and navigation cards always report the exact same distance.
  final totalRemainingWalk = route.walkingDistanceM;

  final sameFloor = position.floor == destination.floor;
  final remainingCorridorDist = sameFloor
      ? (destination.x - position.x).abs()
      : (mergedWaypoints.last.x - position.x).abs();

  final hasArrived = sameFloor &&
      remainingCorridorDist <= PositioningMath.arrivalCorridorDistanceM;

  // Floor transition guidance when destination is on another floor.
  final transitions = route.floorTransitions;
  final needsFloorChange = !sameFloor && transitions.isNotEmpty;
  RouteStep? activeTransition;
  var isWaitingForFloorChange = false;
  String? floorChangeInstruction;
  if (needsFloorChange) {
    final transition = transitions.first;
    activeTransition = transition;
    final viaName = transition.from.name ?? transition.from.id;
    final verb = destination.floor > position.floor ? 'Naik' : 'Turun';
    final distToPortal = PositioningMath.distance2D(
      position.x,
      position.y,
      transition.from.x,
      transition.from.y,
    );
    if (distToPortal <= PositioningMath.arrivalCorridorDistanceM ||
        remainingCorridorDist <= PositioningMath.arrivalCorridorDistanceM) {
      isWaitingForFloorChange = true;
      floorChangeInstruction = '$verb $viaName ke lantai ${destination.floor}';
    } else {
      floorChangeInstruction =
          'Menuju $viaName untuk ke lantai ${destination.floor}';
    }
  }

  final hasLiveYaw = headingDeg != null && headingDeg.isFinite;
  final isHeadingValid = hasHeadingCalibration && hasLiveYaw;

  final double? arrowAngleDeg = isHeadingValid
      ? PositioningMath.computeArrowAngleDeg(
          fromX: position.x,
          fromY: position.y,
          toX: nextWaypoint.x,
          toY: nextWaypoint.y,
          headingDeg: headingDeg,
        )
      : null;
  final isAligned = isHeadingValid &&
      arrowAngleDeg != null &&
      arrowAngleDeg.abs() < PositioningMath.alignmentThresholdDeg;

  final travelDirX = destination.x - position.x;
  final doorSide = (hasArrived && isHeadingValid)
      ? PositioningMath.determineDoorSide(
          doorY: destination.y,
          headingDeg: headingDeg,
          fallbackTravelDirX: travelDirX,
        )
      : null;

  return FinderGuidance(
    destination: destination,
    route: route,
    nextWaypoint: nextWaypoint,
    arrowAngleDeg: arrowAngleDeg,
    remainingWalkDistanceM: totalRemainingWalk,
    remainingCorridorDistanceM: remainingCorridorDist,
    isHeadingValid: isHeadingValid,
    hasHeadingCalibration: hasHeadingCalibration,
    hasLiveYaw: hasLiveYaw,
    isAligned: isAligned,
    hasArrived: hasArrived,
    needsFloorChange: needsFloorChange,
    isWaitingForFloorChange: isWaitingForFloorChange,
    activeTransition: activeTransition,
    floorChangeInstruction: floorChangeInstruction,
    doorSide: doorSide,
  );
}

/// Finds the matching lift or stairs connector node on [targetFloor] from
/// `building.json` graph edges. Uses [activeTransition] first when available,
/// otherwise selects the vertical connector closest to [currentPosition]
/// (respecting [preferredKind] when provided).
BuildingNode? findConnectorOnTargetFloor({
  required BuildingData building,
  required UserPosition currentPosition,
  required int targetFloor,
  RouteStep? activeTransition,
  EdgeKind? preferredKind,
}) {
  if (activeTransition != null &&
      activeTransition.from.floor == currentPosition.floor &&
      activeTransition.to.floor == targetFloor) {
    return activeTransition.to;
  }

  BuildingNode? bestTarget;
  var bestDist = double.infinity;
  for (final edge in building.edges) {
    if (edge.kind != EdgeKind.lift && edge.kind != EdgeKind.stairs) {
      continue;
    }
    if (preferredKind != null && edge.kind != preferredKind) {
      continue;
    }
    final from = building.nodeById(edge.from);
    final to = building.nodeById(edge.to);
    if (from == null || to == null) continue;

    BuildingNode? currentEnd;
    BuildingNode? targetEnd;
    if (from.floor == currentPosition.floor && to.floor == targetFloor) {
      currentEnd = from;
      targetEnd = to;
    } else if (to.floor == currentPosition.floor && from.floor == targetFloor) {
      currentEnd = to;
      targetEnd = from;
    }
    if (currentEnd == null || targetEnd == null) continue;

    final d = PositioningMath.distance2D(
      currentPosition.x,
      currentPosition.y,
      currentEnd.x,
      currentEnd.y,
    );
    if (d < bestDist) {
      bestDist = d;
      bestTarget = targetEnd;
    }
  }
  return bestTarget;
}
