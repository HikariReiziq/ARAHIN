import 'dart:collection';
import 'dart:math' as math;

/// Confirmed physical posture of the phone derived from accelerometer gravity.
enum PhonePosture {
  unknown,
  flat,
  upright,
}

/// One-shot transition emitted only after a posture is held stably for 1 second.
enum PostureTransition {
  none,
  toUpright,
  toFlat,
}

/// Output produced after processing an accelerometer sample.
class PostureUpdate {
  const PostureUpdate({
    required this.posture,
    required this.transition,
    this.smoothedTiltDeg,
    this.sustainedDuration = Duration.zero,
    this.ignoredInvalidSample = false,
  });

  final PhonePosture posture;
  final PostureTransition transition;
  final double? smoothedTiltDeg;
  final Duration sustainedDuration;
  final bool ignoredInvalidSample;
}

class _TiltSample {
  const _TiltSample({required this.timestamp, required this.tiltDeg});

  final DateTime timestamp;
  final double tiltDeg;
}

/// Accelerometer-based flat/upright posture detector with smoothing, hysteresis,
/// and 1-second sustained hold (PRD Section 5 & Prompt 5).
///
/// Tilt angle is measured from horizontal (`0°` = flat, `90°` = upright):
/// - Enter upright when smoothed tilt `>= 60°` for 1 s; exit upright below `50°`.
/// - Enter flat when smoothed tilt `<= 35°` for 1 s; exit flat above `45°`.
class PhonePostureDetector {
  PhonePostureDetector({
    PhonePosture initialPosture = PhonePosture.unknown,
    this.smoothingWindow = const Duration(milliseconds: 300),
    this.holdDuration = const Duration(seconds: 1),
    this.maxSampleGap = const Duration(milliseconds: 1500),
  }) : _confirmedPosture = initialPosture;

  static const double uprightEnterDeg = 60.0;
  static const double uprightExitDeg = 50.0;
  static const double flatEnterDeg = 35.0;
  static const double flatExitDeg = 45.0;

  static const double minValidGravityMs2 = 3.0;
  static const double maxValidGravityMs2 = 25.0;

  final Duration smoothingWindow;
  final Duration holdDuration;
  final Duration maxSampleGap;

  final Queue<_TiltSample> _window = Queue<_TiltSample>();
  PhonePosture _confirmedPosture;
  PhonePosture? _pendingTarget;
  DateTime? _pendingStartTime;
  DateTime? _lastSampleTime;
  double? _lastSmoothedTiltDeg;

  PhonePosture get confirmedPosture => _confirmedPosture;
  double? get smoothedTiltDeg => _lastSmoothedTiltDeg;

  /// Computes tilt angle in `[0°, 90°]` from horizontal (`0°` = flat, `90°` = upright).
  static double? computeTiltFromFlatDeg(double x, double y, double z) {
    if (!x.isFinite || !y.isFinite || !z.isFinite) return null;
    final mag = math.sqrt(x * x + y * y + z * z);
    if (mag < minValidGravityMs2 || mag > maxValidGravityMs2) return null;
    final horiz = math.sqrt(x * x + y * y);
    final vert = z.abs();
    return math.atan2(horiz, vert) * 180.0 / math.pi;
  }

  /// Resets smoothing window and pending hold timer (e.g. on pause, screen switch,
  /// or while OCR / confirmation dialog is active).
  void reset({PhonePosture? setConfirmedPosture}) {
    _window.clear();
    _pendingTarget = null;
    _pendingStartTime = null;
    _lastSampleTime = null;
    if (setConfirmedPosture != null) {
      _confirmedPosture = setConfirmedPosture;
    }
  }

  /// Feeds an accelerometer `(x, y, z)` reading at [timestamp].
  PostureUpdate addSample({
    required double x,
    required double y,
    required double z,
    required DateTime timestamp,
  }) {
    final tiltDeg = computeTiltFromFlatDeg(x, y, z);
    if (tiltDeg == null) {
      return PostureUpdate(
        posture: _confirmedPosture,
        transition: PostureTransition.none,
        smoothedTiltDeg: _lastSmoothedTiltDeg,
        ignoredInvalidSample: true,
      );
    }

    if (_lastSampleTime != null && timestamp.isBefore(_lastSampleTime!)) {
      return PostureUpdate(
        posture: _confirmedPosture,
        transition: PostureTransition.none,
        smoothedTiltDeg: _lastSmoothedTiltDeg,
        ignoredInvalidSample: true,
      );
    }

    if (_lastSampleTime != null &&
        timestamp.difference(_lastSampleTime!) > maxSampleGap) {
      _window.clear();
      _pendingTarget = null;
      _pendingStartTime = null;
    }

    _lastSampleTime = timestamp;
    _window.addLast(_TiltSample(timestamp: timestamp, tiltDeg: tiltDeg));

    final cutoff = timestamp.subtract(smoothingWindow);
    while (_window.length > 1 && _window.first.timestamp.isBefore(cutoff)) {
      _window.removeFirst();
    }

    var sum = 0.0;
    for (final s in _window) {
      sum += s.tiltDeg;
    }
    final smoothed = sum / _window.length;
    _lastSmoothedTiltDeg = smoothed;

    // Determine target posture with hysteresis around enter/exit thresholds.
    PhonePosture? desired;
    if (_confirmedPosture != PhonePosture.upright &&
        (_pendingTarget == PhonePosture.upright
            ? smoothed >= uprightExitDeg
            : smoothed >= uprightEnterDeg)) {
      desired = PhonePosture.upright;
    } else if (_confirmedPosture != PhonePosture.flat &&
        (_pendingTarget == PhonePosture.flat
            ? smoothed <= flatExitDeg
            : smoothed <= flatEnterDeg)) {
      desired = PhonePosture.flat;
    }

    if (desired == null) {
      _pendingTarget = null;
      _pendingStartTime = null;
      return PostureUpdate(
        posture: _confirmedPosture,
        transition: PostureTransition.none,
        smoothedTiltDeg: smoothed,
      );
    }

    if (_pendingTarget != desired) {
      _pendingTarget = desired;
      _pendingStartTime = timestamp;
      return PostureUpdate(
        posture: _confirmedPosture,
        transition: PostureTransition.none,
        smoothedTiltDeg: smoothed,
        sustainedDuration: Duration.zero,
      );
    }

    final held = timestamp.difference(_pendingStartTime!);
    if (held >= holdDuration) {
      _confirmedPosture = desired;
      _pendingTarget = null;
      _pendingStartTime = null;
      return PostureUpdate(
        posture: _confirmedPosture,
        transition: desired == PhonePosture.upright
            ? PostureTransition.toUpright
            : PostureTransition.toFlat,
        smoothedTiltDeg: smoothed,
        sustainedDuration: held,
      );
    }

    return PostureUpdate(
      posture: _confirmedPosture,
      transition: PostureTransition.none,
      smoothedTiltDeg: smoothed,
      sustainedDuration: held,
    );
  }
}
