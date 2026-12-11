/// Hardware availability flags for the six sensors used by NavBuilding.
class SensorAvailability {
  const SensorAvailability({
    required this.stepDetector,
    required this.gameRotationVector,
    required this.rotationVector,
    required this.pressure,
    required this.accelerometer,
    required this.magneticField,
  });

  const SensorAvailability.allUnavailable()
      : stepDetector = false,
        gameRotationVector = false,
        rotationVector = false,
        pressure = false,
        accelerometer = false,
        magneticField = false;

  factory SensorAvailability.fromMap(Map<Object?, Object?> map) {
    return SensorAvailability(
      stepDetector: map['stepDetector'] == true,
      gameRotationVector: map['gameRotationVector'] == true,
      rotationVector: map['rotationVector'] == true,
      pressure: map['pressure'] == true,
      accelerometer: map['accelerometer'] == true,
      magneticField: map['magneticField'] == true,
    );
  }

  final bool stepDetector;
  final bool gameRotationVector;
  final bool rotationVector;
  final bool pressure;
  final bool accelerometer;
  final bool magneticField;
}

/// Emitted by `Sensor.TYPE_STEP_DETECTOR` for each detected footstep.
class StepEvent {
  const StepEvent({
    required this.timestampNs,
    required this.value,
    this.source = 'detector',
  });

  factory StepEvent.fromMap(Map<Object?, Object?> map) {
    return StepEvent(
      timestampNs: (map['timestampNs'] as num).toInt(),
      value: (map['value'] as num?)?.toDouble() ?? 1.0,
      source: map['source'] as String? ?? 'detector',
    );
  }

  final int timestampNs;
  final double value;
  final String source;
}

/// Emitted by `Sensor.TYPE_GAME_ROTATION_VECTOR` with clockwise yaw in degrees.
class GameRotationReading {
  const GameRotationReading({
    required this.timestampNs,
    required this.yawDeg,
    required this.pitchDeg,
    required this.rollDeg,
  });

  factory GameRotationReading.fromMap(Map<Object?, Object?> map) {
    return GameRotationReading(
      timestampNs: (map['timestampNs'] as num).toInt(),
      yawDeg: (map['yawDeg'] as num).toDouble(),
      pitchDeg: (map['pitchDeg'] as num).toDouble(),
      rollDeg: (map['rollDeg'] as num).toDouble(),
    );
  }

  final int timestampNs;
  final double yawDeg;
  final double pitchDeg;
  final double rollDeg;
}

/// Emitted by `Sensor.TYPE_ROTATION_VECTOR` with compass azimuth in degrees.
class RotationReading {
  const RotationReading({
    required this.timestampNs,
    required this.azimuthDeg,
    required this.accuracy,
  });

  factory RotationReading.fromMap(Map<Object?, Object?> map) {
    return RotationReading(
      timestampNs: (map['timestampNs'] as num).toInt(),
      azimuthDeg: (map['azimuthDeg'] as num).toDouble(),
      accuracy: (map['accuracy'] as num?)?.toInt() ?? 0,
    );
  }

  final int timestampNs;
  final double azimuthDeg;
  final int accuracy;
}

/// Emitted by `Sensor.TYPE_PRESSURE` in hectopascals (hPa).
class PressureReading {
  const PressureReading({
    required this.timestampNs,
    required this.hpa,
  });

  factory PressureReading.fromMap(Map<Object?, Object?> map) {
    return PressureReading(
      timestampNs: (map['timestampNs'] as num).toInt(),
      hpa: (map['hpa'] as num).toDouble(),
    );
  }

  final int timestampNs;
  final double hpa;
}

/// Emitted by `Sensor.TYPE_ACCELEROMETER` in m/s².
class AccelerometerReading {
  const AccelerometerReading({
    required this.timestampNs,
    required this.x,
    required this.y,
    required this.z,
    required this.magnitude,
  });

  factory AccelerometerReading.fromMap(Map<Object?, Object?> map) {
    return AccelerometerReading(
      timestampNs: (map['timestampNs'] as num).toInt(),
      x: (map['x'] as num).toDouble(),
      y: (map['y'] as num).toDouble(),
      z: (map['z'] as num).toDouble(),
      magnitude: (map['magnitude'] as num).toDouble(),
    );
  }

  final int timestampNs;
  final double x;
  final double y;
  final double z;
  final double magnitude;
}

/// Emitted by `Sensor.TYPE_MAGNETIC_FIELD` in microtesla (µT).
class MagneticFieldReading {
  const MagneticFieldReading({
    required this.timestampNs,
    required this.x,
    required this.y,
    required this.z,
    required this.magnitudeUt,
    required this.accuracy,
  });

  factory MagneticFieldReading.fromMap(Map<Object?, Object?> map) {
    return MagneticFieldReading(
      timestampNs: (map['timestampNs'] as num).toInt(),
      x: (map['x'] as num).toDouble(),
      y: (map['y'] as num).toDouble(),
      z: (map['z'] as num).toDouble(),
      magnitudeUt: (map['magnitudeUt'] as num).toDouble(),
      accuracy: (map['accuracy'] as num?)?.toInt() ?? 0,
    );
  }

  static const double minNormalUt = 25.0;
  static const double maxNormalUt = 65.0;

  final int timestampNs;
  final double x;
  final double y;
  final double z;
  final double magnitudeUt;
  final int accuracy;

  /// True when magnetic field strength falls outside Earth's typical 25–65 µT range.
  bool get isDisturbed =>
      magnitudeUt < minNormalUt || magnitudeUt > maxNormalUt;
}
