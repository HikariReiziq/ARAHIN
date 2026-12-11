import 'package:flutter/services.dart';

import 'models/sensor_readings.dart';

/// Platform channel bridge to Android's native `SensorChannelManager`.
class SensorPlatformClient {
  const SensorPlatformClient();

  static const MethodChannel _controlChannel =
      MethodChannel('com.fauzan.navbuilding/sensors/control');

  static const EventChannel _stepDetectorChannel =
      EventChannel('com.fauzan.navbuilding/sensors/step_detector');
  static const EventChannel _gameRotationChannel =
      EventChannel('com.fauzan.navbuilding/sensors/game_rotation_vector');
  static const EventChannel _rotationVectorChannel =
      EventChannel('com.fauzan.navbuilding/sensors/rotation_vector');
  static const EventChannel _pressureChannel =
      EventChannel('com.fauzan.navbuilding/sensors/pressure');
  static const EventChannel _accelerometerChannel =
      EventChannel('com.fauzan.navbuilding/sensors/accelerometer');
  static const EventChannel _magneticFieldChannel =
      EventChannel('com.fauzan.navbuilding/sensors/magnetic_field');

  /// Queries which hardware sensors are present on this Android device.
  Future<SensorAvailability> getAvailability() async {
    final result =
        await _controlChannel.invokeMapMethod<Object?, Object?>('getAvailability');
    if (result == null) {
      return const SensorAvailability.allUnavailable();
    }
    return SensorAvailability.fromMap(result);
  }

  Stream<StepEvent> stepDetectorStream() => _mapStream(
        _stepDetectorChannel,
        StepEvent.fromMap,
      );

  Stream<GameRotationReading> gameRotationVectorStream() => _mapStream(
        _gameRotationChannel,
        GameRotationReading.fromMap,
      );

  Stream<RotationReading> rotationVectorStream() => _mapStream(
        _rotationVectorChannel,
        RotationReading.fromMap,
      );

  Stream<PressureReading> pressureStream() => _mapStream(
        _pressureChannel,
        PressureReading.fromMap,
      );

  Stream<AccelerometerReading> accelerometerStream() => _mapStream(
        _accelerometerChannel,
        AccelerometerReading.fromMap,
      );

  Stream<MagneticFieldReading> magneticFieldStream() => _mapStream(
        _magneticFieldChannel,
        MagneticFieldReading.fromMap,
      );

  static Stream<T> _mapStream<T>(
    EventChannel channel,
    T Function(Map<Object?, Object?>) mapper,
  ) {
    return channel
        .receiveBroadcastStream()
        .map((event) => mapper(event as Map<Object?, Object?>));
  }
}
