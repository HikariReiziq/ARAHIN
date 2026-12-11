import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void mockCampusSensors() {
  final channel =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  channel.setMockMethodCallHandler(
    const MethodChannel('com.fauzan.navbuilding/sensors/control'),
    (call) async => call.method == 'getAvailability' ? <String, bool>{} : null,
  );
  channel.setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/permissions/methods'),
    (call) async => 0,
  );
  for (final name in ['accelerometer', 'rotation_vector', 'magnetic_field']) {
    channel.setMockMethodCallHandler(
      MethodChannel('com.fauzan.navbuilding/sensors/$name'),
      (call) async => null,
    );
  }
}
