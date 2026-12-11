import 'dart:collection';

/// A timestamped atmospheric pressure sample in hectopascals (hPa).
class PressureSample {
  const PressureSample({
    required this.timestamp,
    required this.hpa,
  });

  final DateTime timestamp;
  final double hpa;
}

/// Result produced after feeding a pressure sample into [BarometerFloorDetector].
class FloorDetectionUpdate {
  const FloorDetectionUpdate({
    required this.currentFloor,
    required this.floorChanged,
    this.previousFloor,
    this.smoothedHpa,
    this.referenceHpa,
    this.deltaHpa,
    this.sustainedDuration = Duration.zero,
    this.ignoredInvalidSample = false,
    this.gapResetOccurred = false,
  });

  final int currentFloor;
  final bool floorChanged;
  final int? previousFloor;
  final double? smoothedHpa;
  final double? referenceHpa;
  final double? deltaHpa;
  final Duration sustainedDuration;
  final bool ignoredInvalidSample;
  final bool gapResetOccurred;
}

/// Pure, widget-independent barometer floor detector implementing PRD Section 8:
/// - Time-window smoothing (~2 seconds) using actual sample timestamps.
/// - `dp = smoothedPressure - referencePressure` (relative only; never uses
///   survey absolute values as runtime reference).
/// - On floor 7: `dp < -0.65 hPa` sustained for 3 seconds -> floor 9,
///   reference shifted by `-0.90 hPa`.
/// - On floor 9: `dp > +0.65 hPa` sustained for 3 seconds -> floor 7,
///   reference shifted by `+0.90 hPa`.
/// - Resets duration when condition breaks, on invalid samples/gaps, or when paused.
class BarometerFloorDetector {
  BarometerFloorDetector({
    int initialFloor = 7,
    double? referenceHpa,
    this.smoothingWindow = const Duration(seconds: 2),
    this.holdDuration = const Duration(seconds: 3),
    this.maxSampleGap = const Duration(milliseconds: 2500),
    this.thresholdHpa = 0.65,
    this.referenceShiftHpa = 0.90,
  })  : _currentFloor = initialFloor,
        _referenceHpa = _isValidPressure(referenceHpa) ? referenceHpa : null;

  static const double minValidHpa = 300.0;
  static const double maxValidHpa = 1200.0;
  static const double _floatEpsilon = 1e-9;

  final Duration smoothingWindow;
  final Duration holdDuration;
  final Duration maxSampleGap;
  final double thresholdHpa;
  final double referenceShiftHpa;

  final Queue<PressureSample> _window = Queue<PressureSample>();
  int _currentFloor;
  double? _referenceHpa;
  DateTime? _lastSampleTime;
  DateTime? _conditionStartTime;
  double? _lastSmoothedHpa;

  int get currentFloor => _currentFloor;
  double? get referenceHpa => _referenceHpa;
  double? get smoothedHpa => _lastSmoothedHpa;

  double? get currentDeltaHpa {
    if (_lastSmoothedHpa == null || _referenceHpa == null) return null;
    return _lastSmoothedHpa! - _referenceHpa!;
  }

  Duration get sustainedDuration {
    if (_conditionStartTime == null || _lastSampleTime == null) {
      return Duration.zero;
    }
    final diff = _lastSampleTime!.difference(_conditionStartTime!);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Checks whether [hpa] is finite and within plausible atmospheric bounds.
  static bool _isValidPressure(double? hpa) {
    return hpa != null &&
        hpa.isFinite &&
        hpa >= minValidHpa &&
        hpa <= maxValidHpa;
  }

  /// Anchors the detector to [floor] using the actual [referenceHpa] reading
  /// (if available and valid). Resets pending hold duration and stale window.
  void setAnchor({
    required int floor,
    double? referenceHpa,
  }) {
    _currentFloor = floor;
    _referenceHpa = _isValidPressure(referenceHpa) ? referenceHpa : null;
    _conditionStartTime = null;
    _window.clear();
    _lastSampleTime = null;
    _lastSmoothedHpa = _referenceHpa;
  }

  /// Sets [referenceHpa] when an actual reading becomes available after anchoring,
  /// without overwriting an already-valid reference unless [force] is true.
  void updateReferenceIfNeeded(double hpa, {bool force = false}) {
    if (!_isValidPressure(hpa)) return;
    if (force || _referenceHpa == null) {
      _referenceHpa = hpa;
      _conditionStartTime = null;
    }
  }

  /// Resets smoothing window and sustained hold timer when sensor stream pauses
  /// or app enters background, ensuring un-sampled background time never counts
  /// toward the 3-second threshold.
  void onStreamPaused() {
    _window.clear();
    _conditionStartTime = null;
    _lastSampleTime = null;
  }

  /// Feeds a new pressure reading at [timestamp] and returns the updated state.
  FloorDetectionUpdate addSample({
    required double hpa,
    required DateTime timestamp,
  }) {
    if (!_isValidPressure(hpa)) {
      return FloorDetectionUpdate(
        currentFloor: _currentFloor,
        floorChanged: false,
        smoothedHpa: _lastSmoothedHpa,
        referenceHpa: _referenceHpa,
        deltaHpa: currentDeltaHpa,
        sustainedDuration: sustainedDuration,
        ignoredInvalidSample: true,
      );
    }

    // Ignore out-of-order / stale timestamps.
    if (_lastSampleTime != null && timestamp.isBefore(_lastSampleTime!)) {
      return FloorDetectionUpdate(
        currentFloor: _currentFloor,
        floorChanged: false,
        smoothedHpa: _lastSmoothedHpa,
        referenceHpa: _referenceHpa,
        deltaHpa: currentDeltaHpa,
        sustainedDuration: sustainedDuration,
        ignoredInvalidSample: true,
      );
    }

    // Detect stream gap (e.g., background pause or sensor stall) so elapsed
    // time without samples never counts toward the 3-second hold.
    var gapReset = false;
    if (_lastSampleTime != null &&
        timestamp.difference(_lastSampleTime!) > maxSampleGap) {
      _window.clear();
      _conditionStartTime = null;
      gapReset = true;
    }

    _lastSampleTime = timestamp;
    _window.addLast(PressureSample(timestamp: timestamp, hpa: hpa));

    // Prune samples older than the ~2-second smoothing window.
    final windowStart = timestamp.subtract(smoothingWindow);
    while (_window.length > 1 && _window.first.timestamp.isBefore(windowStart)) {
      _window.removeFirst();
    }

    var sum = 0.0;
    for (final sample in _window) {
      sum += sample.hpa;
    }
    final smoothed = sum / _window.length;
    _lastSmoothedHpa = smoothed;

    // Do not attempt floor detection until a valid runtime reference exists.
    if (_referenceHpa == null) {
      _conditionStartTime = null;
      return FloorDetectionUpdate(
        currentFloor: _currentFloor,
        floorChanged: false,
        smoothedHpa: smoothed,
        referenceHpa: null,
        deltaHpa: null,
        sustainedDuration: Duration.zero,
        gapResetOccurred: gapReset,
      );
    }

    final dp = smoothed - _referenceHpa!;

    // Exact PRD Section 8 comparisons (with 1e-9 guard against binary float noise):
    // - Floor 7: dp < -0.65 hPa for 3 s -> Floor 9, reference -= 0.90
    // - Floor 9: dp > +0.65 hPa for 3 s -> Floor 7, reference += 0.90
    final int? targetFloor;
    final double refShift;
    if (_currentFloor == 7 && dp < -thresholdHpa - _floatEpsilon) {
      targetFloor = 9;
      refShift = -referenceShiftHpa;
    } else if (_currentFloor == 9 && dp > thresholdHpa + _floatEpsilon) {
      targetFloor = 7;
      refShift = referenceShiftHpa;
    } else {
      targetFloor = null;
      refShift = 0.0;
    }

    if (targetFloor == null) {
      _conditionStartTime = null;
      return FloorDetectionUpdate(
        currentFloor: _currentFloor,
        floorChanged: false,
        smoothedHpa: smoothed,
        referenceHpa: _referenceHpa,
        deltaHpa: dp,
        sustainedDuration: Duration.zero,
        gapResetOccurred: gapReset,
      );
    }

    _conditionStartTime ??= timestamp;
    final held = timestamp.difference(_conditionStartTime!);

    if (held >= holdDuration) {
      final prevFloor = _currentFloor;
      _currentFloor = targetFloor;
      _referenceHpa = _referenceHpa! + refShift;
      _conditionStartTime = null;
      // Clear stale pre-transition samples so they cannot re-trigger a switch.
      _window
        ..clear()
        ..addLast(PressureSample(timestamp: timestamp, hpa: hpa));
      _lastSmoothedHpa = hpa;

      return FloorDetectionUpdate(
        currentFloor: _currentFloor,
        floorChanged: true,
        previousFloor: prevFloor,
        smoothedHpa: _lastSmoothedHpa,
        referenceHpa: _referenceHpa,
        deltaHpa: _lastSmoothedHpa! - _referenceHpa!,
        sustainedDuration: Duration.zero,
        gapResetOccurred: gapReset,
      );
    }

    return FloorDetectionUpdate(
      currentFloor: _currentFloor,
      floorChanged: false,
      smoothedHpa: smoothed,
      referenceHpa: _referenceHpa,
      deltaHpa: dp,
      sustainedDuration: held,
      gapResetOccurred: gapReset,
    );
  }
}
