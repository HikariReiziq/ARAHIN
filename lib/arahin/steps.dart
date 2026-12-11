import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../sensors/models/sensor_readings.dart';
import '../sensors/sensor_platform_client.dart';

class StepSession extends ChangeNotifier with WidgetsBindingObserver {
  StepSession() {
    WidgetsBinding.instance.addObserver(this);
  }
  StreamSubscription<StepEvent>? _subscription;
  int _generation = 0;
  int count = 0;
  bool listening = false, requesting = false, complete = false;
  String status = 'Siap menghitung langkah';
  final sources = <String>{};

  Future<void> start() async {
    final previous = stop();
    final gen = _generation;
    await previous;
    if (gen != _generation) return;
    count = 0;
    complete = false;
    sources.clear();
    requesting = true;
    notifyListeners();
    try {
      final permission = await Permission.activityRecognition.request();
      if (gen != _generation) return;
      if (!permission.isGranted) {
        status = 'Izin aktivitas fisik belum diberikan';
        return;
      }
      listening = true;
      complete = true;
      status = 'Menunggu langkah pertama';
      _subscription = const SensorPlatformClient().stepDetectorStream().listen(
        (event) {
          if (gen != _generation) return;
          sources.add(event.source);
          status = event.source == 'accelerometer'
              ? 'Estimasi akselerometer'
              : 'Detektor langkah perangkat';
          count++;
          notifyListeners();
        },
        onError: (Object _) {
          if (gen != _generation) return;
          complete = listening = false;
          status = 'Sensor langkah tidak tersedia';
          notifyListeners();
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (gen == _generation) {
        complete = listening = false;
        status = 'Sensor langkah tidak tersedia';
      }
    } finally {
      if (gen == _generation) {
        requesting = false;
        notifyListeners();
      }
    }
  }

  Future<void> stop() async {
    _generation++;
    listening = false;
    requesting = false;
    final old = _subscription;
    _subscription = null;
    await old?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && listening) {
      complete = false;
      status = 'Hitungan terputus saat aplikasi ditinggalkan';
      unawaited(stop());
      notifyListeners();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(stop());
    super.dispose();
  }
}

class StepDiagnostic extends StatefulWidget {
  const StepDiagnostic({super.key});
  @override
  State<StepDiagnostic> createState() => _StepDiagnosticState();
}

class _StepDiagnosticState extends State<StepDiagnostic> {
  final session = StepSession();
  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => ListTile(
      leading: const Icon(Icons.directions_walk),
      title: Text('${session.count} langkah'),
      subtitle: Text(session.status),
      trailing: TextButton(
        onPressed: session.requesting
            ? null
            : () async {
                if (session.listening) {
                  await session.stop();
                  if (mounted) setState(() => session.status = 'Sesi selesai');
                } else {
                  await session.start();
                }
              },
        child: Text(session.listening ? 'Selesai' : 'Mulai hitung'),
      ),
    ),
  );
}
