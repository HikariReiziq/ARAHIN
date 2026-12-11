import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../scan/phone_posture_detector.dart';
import '../sensors/sensor_platform_client.dart';
import 'campus.dart';
import 'steps.dart';
import 'location.dart';

/// Shared by the map and diagnostics so each platform channel has one listener.
class Instruments extends ChangeNotifier {
  final _client = const SensorPlatformClient();
  final _subs = <StreamSubscription>[];
  double? magnetic, tilt;
  bool reliable = false, _rotationOk = false, _fieldOk = false;
  bool _active = false;
  DateTime? _lastOrientation, _lastTilt;
  bool _fresh(DateTime? time) =>
      time != null &&
      DateTime.now().difference(time) < const Duration(seconds: 5);
  bool get liveOrientation => magnetic != null && _fresh(_lastOrientation);
  bool get liveTilt => tilt != null && _fresh(_lastTilt);
  void setActive(bool value) {
    if (_active == value) return;
    _active = value;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    magnetic = tilt = null;
    reliable = _rotationOk = _fieldOk = false;
    if (!value) return;
    void update() {
      if (!_active) return;
      reliable = _rotationOk && _fieldOk;
      notifyListeners();
    }

    _subs.add(
      _client.rotationVectorStream().listen(
        (r) {
          _lastOrientation = DateTime.now();
          final deg = r.azimuthDeg.roundToDouble() % 360;
          if (magnetic == deg && _rotationOk == (r.accuracy >= 2)) return;
          magnetic = deg;
          _rotationOk = r.accuracy >= 2;
          update();
        },
        onError: (_) {
          magnetic = null;
          _rotationOk = false;
          update();
        },
      ),
    );
    _subs.add(
      _client.magneticFieldStream().listen(
        (r) {
          final ok = !r.isDisturbed && r.accuracy >= 2;
          if (ok == _fieldOk) return;
          _fieldOk = ok;
          update();
        },
        onError: (_) {
          _fieldOk = false;
          update();
        },
      ),
    );
    _subs.add(
      _client.accelerometerStream().listen(
        (r) {
          _lastTilt = DateTime.now();
          final next = PhonePostureDetector.computeTiltFromFlatDeg(
            r.x,
            r.y,
            r.z,
          )?.roundToDouble();
          if (next == tilt) return;
          tilt = next;
          update();
        },
        onError: (_) {
          tilt = null;
          update();
        },
      ),
    );
  }

  double? trueBearing(CampusLocation location) =>
      reliable &&
          magnetic != null &&
          location.fresh &&
          location.declination != null
      ? (magnetic! + location.declination!) % 360
      : null;
  @override
  void dispose() {
    setActive(false);
    super.dispose();
  }
}

class SensorPage extends StatefulWidget {
  const SensorPage({super.key, required this.location, required this.sensors});
  final CampusLocation location;
  final Instruments sensors;
  @override
  State<SensorPage> createState() => _SensorPageState();
}

class _SensorPageState extends State<SensorPage> {
  late final _gnss = const EventChannel('id.arahin.campus/gnss')
      .receiveBroadcastStream();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cek sensor')),
    body: ListenableBuilder(
      listenable: Listenable.merge([widget.location, widget.sensors]),
      builder: (context, _) {
        final loc = widget.location, sensors = widget.sensors;
        final heading = sensors.magnetic;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('Akurasi posisi'),
              subtitle: Text(loc.summary),
            ),
            if (!loc.precise)
              TextButton(
                onPressed: loc.requesting ? null : () => loc.enableFromUser(),
                child: const Text('Aktifkan lokasi presisi'),
              ),
            ListTile(
              leading: const Icon(Icons.explore_outlined),
              title: const Text('Arah HP · utara magnetik'),
              subtitle: Text(
                heading == null
                    ? 'Bacaan belum tersedia'
                    : sensors.reliable
                    ? '${cardinal(heading)} · ${heading.round()}°'
                    : 'Perkiraan ${cardinal(heading)} · ${heading.round()}°\nArah belum andal · jauhi benda logam',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.screen_rotation),
              title: const Text('Kemiringan HP'),
              subtitle: Text(
                sensors.tilt == null
                    ? 'Bacaan belum tersedia'
                    : '${sensors.tilt!.round()}° dari datar',
              ),
            ),
            const StepDiagnostic(),
            if (loc.enabled && loc.precise)
              StreamBuilder<dynamic>(
                stream: _gnss,
                builder: (context, snap) {
                  final sample = snap.data as Map?;
                  final m =
                      sample != null &&
                          DateTime.now().millisecondsSinceEpoch -
                                  (sample['timeMs'] as int) <=
                              10000
                      ? sample
                      : null;
                  final cn = (m?['cn0'] as num?)?.toStringAsFixed(1);
                  return ListTile(
                    leading: const Icon(Icons.satellite_alt_outlined),
                    title: const Text('Penerimaan satelit GNSS'),
                    subtitle: Text(
                      snap.hasError
                          ? 'Data satelit tidak tersedia'
                          : m == null
                          ? 'Menunggu data satelit'
                          : '${m['visible']} terpantau · ${m['used']} dipakai\nC/N₀ rata-rata ${cn ?? "—"} dB-Hz',
                    ),
                  );
                },
              )
            else
              const ListTile(
                leading: Icon(Icons.satellite_alt_outlined),
                title: Text('Penerimaan satelit GNSS'),
                subtitle: Text('Memerlukan GPS aktif dan izin presisi'),
              ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '± meter adalah perkiraan ketelitian posisi. C/N₀ yang lebih tinggi berarti sinyal satelit diterima lebih jelas. Bandingkan bacaan di lorong dan di luar gedung.',
              ),
            ),
          ],
        );
      },
    ),
  );
}
