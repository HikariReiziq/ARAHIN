import 'positioning_math.dart';

/// Current anchored/dead-reckoned position of the user inside the building.
class UserPosition {
  const UserPosition({
    required this.x,
    required this.y,
    required this.floor,
    this.referencePressureHpa,
    this.anchorLabel,
  });

  final double x;
  final double y;
  final int floor;

  /// Barometer pressure recorded at the moment of anchoring (used in Prompt 4).
  final double? referencePressureHpa;

  /// Human-readable label of the anchor point (e.g., "Kelas 701" or "Titik Peta").
  final String? anchorLabel;

  UserPosition copyWith({
    double? x,
    double? y,
    int? floor,
    double? referencePressureHpa,
    bool clearReferencePressure = false,
    String? anchorLabel,
  }) {
    return UserPosition(
      x: x ?? this.x,
      y: y ?? this.y,
      floor: floor ?? this.floor,
      referencePressureHpa: clearReferencePressure
          ? null
          : (referencePressureHpa ?? this.referencePressureHpa),
      anchorLabel: anchorLabel ?? this.anchorLabel,
    );
  }
}

/// Active 8-meter walk calibration session state.
class StepCalibrationSession {
  const StepCalibrationSession({
    this.isActive = false,
    this.startStepCount = 0,
    this.targetDistanceM = PositioningMath.calibrationDistanceM,
  });

  final bool isActive;
  final int startStepCount;
  final double targetDistanceM;
}

/// Complete positioning and calibration state.
class PositioningState {
  const PositioningState({
    this.position,
    this.headingOffsetDeg = 0.0,
    this.hasHeadingCalibration = false,
    this.headingCalibrationRequiresRecalibration = false,
    this.stepLengthM = PositioningMath.defaultStepLengthM,
    this.hasStepCalibration = false,
    this.latestYawGameDeg,
    this.latestPressureHpa,
    this.smoothedPressureHpa,
    this.barometerDeltaHpa,
    this.floorHoldDuration = Duration.zero,
    this.stepCalibration = const StepCalibrationSession(),
    this.calibrationLoaded = false,
  });

  final UserPosition? position;
  final double headingOffsetDeg;
  final bool hasHeadingCalibration;

  /// True when an earlier session had a saved heading offset or the app was
  /// backgrounded, so the Game Rotation Vector reference may have changed and
  /// heading must be recalibrated before trusting alignment.
  final bool headingCalibrationRequiresRecalibration;
  final double stepLengthM;
  final bool hasStepCalibration;
  final double? latestYawGameDeg;
  final double? latestPressureHpa;
  final double? smoothedPressureHpa;
  final double? barometerDeltaHpa;
  final Duration floorHoldDuration;
  final StepCalibrationSession stepCalibration;
  final bool calibrationLoaded;

  /// True when a finite live yaw sample has been received from Game Rotation Vector.
  bool get hasLiveYaw =>
      latestYawGameDeg != null && latestYawGameDeg!.isFinite;

  /// True ONLY when heading was calibrated in the current active sensor session
  /// AND a live yaw reading is available.
  bool get isHeadingValid => hasHeadingCalibration && hasLiveYaw;

  /// Effective local heading in `[0.0, 360.0)` when a live yaw reading exists,
  /// or `null` if no yaw reading has arrived yet (never defaults `null` to `0°`).
  double? get headingDeg {
    final yaw = latestYawGameDeg;
    if (yaw == null || !yaw.isFinite) return null;
    return PositioningMath.computeHeading(yaw, headingOffsetDeg);
  }

  /// Calibrated local heading in `[0.0, 360.0)`, or `null` when heading is
  /// uncalibrated or lacks a live yaw reading.
  double? get calibratedHeadingDeg => isHeadingValid ? headingDeg : null;

  PositioningState copyWith({
    UserPosition? position,
    bool clearPosition = false,
    double? headingOffsetDeg,
    bool? hasHeadingCalibration,
    bool? headingCalibrationRequiresRecalibration,
    double? stepLengthM,
    bool? hasStepCalibration,
    double? latestYawGameDeg,
    bool clearLatestYaw = false,
    double? latestPressureHpa,
    double? smoothedPressureHpa,
    bool clearSmoothedPressure = false,
    double? barometerDeltaHpa,
    bool clearBarometerDelta = false,
    Duration? floorHoldDuration,
    StepCalibrationSession? stepCalibration,
    bool? calibrationLoaded,
  }) {
    return PositioningState(
      position: clearPosition ? null : (position ?? this.position),
      headingOffsetDeg: headingOffsetDeg ?? this.headingOffsetDeg,
      hasHeadingCalibration:
          hasHeadingCalibration ?? this.hasHeadingCalibration,
      headingCalibrationRequiresRecalibration:
          headingCalibrationRequiresRecalibration ??
              this.headingCalibrationRequiresRecalibration,
      stepLengthM: stepLengthM ?? this.stepLengthM,
      hasStepCalibration: hasStepCalibration ?? this.hasStepCalibration,
      latestYawGameDeg:
          clearLatestYaw ? null : (latestYawGameDeg ?? this.latestYawGameDeg),
      latestPressureHpa: latestPressureHpa ?? this.latestPressureHpa,
      smoothedPressureHpa: clearSmoothedPressure
          ? null
          : (smoothedPressureHpa ?? this.smoothedPressureHpa),
      barometerDeltaHpa: clearBarometerDelta
          ? null
          : (barometerDeltaHpa ?? this.barometerDeltaHpa),
      floorHoldDuration: floorHoldDuration ?? this.floorHoldDuration,
      stepCalibration: stepCalibration ?? this.stepCalibration,
      calibrationLoaded: calibrationLoaded ?? this.calibrationLoaded,
    );
  }
}
