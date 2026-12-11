import 'package:shared_preferences/shared_preferences.dart';

import 'positioning_math.dart';

/// Persisted calibration parameters for step length and heading offset.
class StoredCalibration {
  const StoredCalibration({
    this.stepLengthM,
    this.headingOffsetDeg,
  });

  final double? stepLengthM;
  final double? headingOffsetDeg;
}

/// Abstract storage interface for calibration values (mockable in tests).
abstract class CalibrationStorage {
  const CalibrationStorage();

  Future<StoredCalibration> load();
  Future<void> saveStepLength(double stepLengthM);
  Future<void> saveHeadingOffset(double offsetDeg);
  Future<void> clear();
}

/// [CalibrationStorage] backed by `shared_preferences`.
class SharedPreferencesCalibrationStorage extends CalibrationStorage {
  const SharedPreferencesCalibrationStorage();

  static const String stepLengthKey = 'navbuilding.calibration.step_length_m';
  static const String headingOffsetKey =
      'navbuilding.calibration.heading_offset_deg';

  @override
  Future<StoredCalibration> load() async {
    final prefs = await SharedPreferences.getInstance();
    final rawStep = _readValidDouble(prefs, stepLengthKey);
    final rawOffset = _readValidDouble(prefs, headingOffsetKey);

    final validStep =
        PositioningMath.isValidStepLength(rawStep) ? rawStep : null;
    final validOffset =
        (rawOffset != null && rawOffset.isFinite) ? rawOffset : null;

    return StoredCalibration(
      stepLengthM: validStep,
      headingOffsetDeg: validOffset,
    );
  }

  @override
  Future<void> saveStepLength(double stepLengthM) async {
    if (!PositioningMath.isValidStepLength(stepLengthM)) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(stepLengthKey, stepLengthM);
  }

  @override
  Future<void> saveHeadingOffset(double offsetDeg) async {
    if (!offsetDeg.isFinite) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(headingOffsetKey, offsetDeg);
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(stepLengthKey);
    await prefs.remove(headingOffsetKey);
  }

  static double? _readValidDouble(SharedPreferences prefs, String key) {
    final raw = prefs.get(key);
    if (raw is num) {
      return raw.toDouble();
    }
    return null;
  }
}
