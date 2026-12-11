import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'brand.dart';
import 'instruments.dart';
import '../sensors/models/sensor_readings.dart';
import '../sensors/sensor_platform_client.dart';

class SensorCheck extends StatefulWidget {
  const SensorCheck({super.key, this.indoor = false, required this.onContinue});
  final bool indoor;
  final VoidCallback onContinue;
  @override
  State<SensorCheck> createState() => _SensorCheckState();
}

class _SensorCheckState extends State<SensorCheck> with WidgetsBindingObserver {
  SensorAvailability? hardware;
  bool gps = false,
      location = false,
      steps = false,
      loading = true,
      asking = false;
  String? message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    inspect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !asking) inspect();
  }

  Future<void> inspect() async {
    try {
      hardware = await const SensorPlatformClient().getAvailability();
    } catch (_) {
      hardware = null;
    }
    try {
      gps = await Geolocator.isLocationServiceEnabled();
      final p = await Geolocator.checkPermission();
      location =
          p == LocationPermission.always || p == LocationPermission.whileInUse;
    } catch (_) {
      gps = location = false;
    }
    try {
      steps = await Permission.activityRecognition.isGranted;
    } catch (_) {
      steps = false;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> request({bool onlyGps = false, bool onlyLoc = false, bool onlySteps = false}) async {
    if (asking) return;
    setState(() {
      asking = true;
      message = null;
    });
    final all = !onlyGps && !onlyLoc && !onlySteps;
    try {
      if ((all || onlyGps) && !gps) {
        await Geolocator.openLocationSettings();
      }
      if ((all || onlyLoc) && !location) {
        final p = await Geolocator.requestPermission();
        if (p == LocationPermission.deniedForever) {
          await Geolocator.openAppSettings();
        }
      }
      if ((all || onlySteps) && !steps) {
        final p = await Permission.activityRecognition.request();
        if (p.isPermanentlyDenied) await openAppSettings();
      }
    } catch (_) {
      message = 'Periksa izin ARAHIN melalui pengaturan perangkat.';
    }
    await inspect();
    if (mounted) setState(() => asking = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    final h = hardware;
    final readyCount = (gps ? 1 : 0) + (location ? 1 : 0) + (steps ? 1 : 0);
    final allPermissionsReady = readyCount == 3;
    final available =
        allPermissionsReady &&
        h?.rotationVector == true &&
        h?.accelerometer == true &&
        h?.magneticField == true &&
        h?.stepDetector == true;

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: Text(
          widget.indoor ? 'Sebelum membuka denah' : 'Siapkan navigasi',
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.cardSurface,
          border: Border(top: BorderSide(color: p.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!allPermissionsReady) ...[
                  FilledButton.icon(
                    onPressed: asking || loading ? null : () => request(),
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Aktifkan lokasi dan izin'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: asking || loading ? null : widget.onContinue,
                    child: Text(
                      !widget.indoor ? 'Lanjutkan' : 'Buka denah manual',
                    ),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: asking || loading ? null : widget.onContinue,
                    icon: const Icon(Icons.layers_outlined),
                    label: Text(
                      !widget.indoor
                          ? 'Lanjutkan'
                          : available
                          ? 'Buka denah'
                          : 'Buka denah manual',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
          children: [
            const CampusBanner(scene: CampusScene.sensors, height: 144),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ArahinIconBadge(
                        icon: allPermissionsReady
                            ? Icons.verified_rounded
                            : Icons.explore_outlined,
                        background: allPermissionsReady
                            ? p.forestSoft
                            : p.terracottaSoft,
                        foreground: allPermissionsReady
                            ? p.forest
                            : p.terracotta,
                        size: 46,
                        iconSize: 24,
                        radius: 14,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              allPermissionsReady
                                  ? 'Navigasi siap digunakan'
                                  : 'Siapkan akses perangkat',
                              style: text.titleLarge,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              loading
                                  ? 'Memeriksa izin dan sensor HP...'
                                  : '$readyCount dari 3 akses aktif. Denah manual tetap bisa dibuka kapan saja.',
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: loading ? null : readyCount / 3,
                      minHeight: 7,
                      backgroundColor: p.softSurface,
                      color: allPermissionsReady ? p.forest : p.terracotta,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            ArahinSectionCard(
              title: 'Akses yang dapat diaktifkan',
              children: [
                _PermissionRow(
                  icon: Icons.gps_fixed_rounded,
                  title: 'Layanan lokasi',
                  subtitle: 'Mendeteksi jarak ke gedung dan radius denah',
                  active: gps,
                  activeLabel: 'Aktif',
                  inactiveLabel: 'Perlu diaktifkan',
                  onTap: asking || loading || gps
                      ? null
                      : () => request(onlyGps: true),
                ),
                _PermissionRow(
                  icon: Icons.location_on_outlined,
                  title: 'Izin lokasi',
                  subtitle: 'Menampilkan posisi perangkat pada peta kampus',
                  active: location,
                  activeLabel: 'Aktif',
                  inactiveLabel: 'Perlu diaktifkan',
                  onTap: asking || loading || location
                      ? null
                      : () => request(onlyLoc: true),
                ),
                _PermissionRow(
                  icon: Icons.directions_walk_rounded,
                  title: 'Izin aktivitas fisik',
                  subtitle: 'Menghitung langkah saat survei checkpoint',
                  active: steps,
                  activeLabel: 'Aktif',
                  inactiveLabel: 'Perlu diaktifkan',
                  onTap: asking || loading || steps
                      ? null
                      : () => request(onlySteps: true),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ArahinIconBadge(
                        icon: Icons.sensors_rounded,
                        background: p.gpsBlueSoft,
                        foreground: p.gpsBlue,
                        size: 36,
                        iconSize: 19,
                        radius: 10,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sensor bawaan perangkat',
                              style: text.titleMedium,
                            ),
                            Text(
                              'Bila salah satu tidak tersedia di HP ini, denah tetap dapat dibuka manual.',
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (h != null)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final row in [
                          ('Kompas', h.magneticField),
                          ('Orientasi', h.rotationVector),
                          ('Akselerometer', h.accelerometer),
                          ('Detektor langkah', h.stepDetector),
                          ('Barometer', h.pressure),
                        ])
                          _HardwareChip(label: row.$1, available: row.$2),
                      ],
                    )
                  else if (!loading)
                    Text(
                      'Daftar sensor HP belum dapat dibaca.',
                      style: text.bodySmall,
                    ),
                ],
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 12),
              Text(
                message!,
                style: text.bodySmall?.copyWith(color: p.terracotta),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.activeLabel,
    required this.inactiveLabel,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool active;
  final String activeLabel;
  final String inactiveLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            ArahinIconBadge(
              icon: icon,
              background: active ? p.forestSoft : p.terracottaSoft,
              foreground: active ? p.forest : p.terracotta,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: text.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ArahinStatusPill(
              label: active ? activeLabel : inactiveLabel,
              background: active ? p.forestSoft : p.terracottaSoft,
              foreground: active ? p.forest : p.terracotta,
              icon: active ? Icons.check_rounded : Icons.priority_high_rounded,
            ),
          ],
        ),
      ),
    );
  }
}

class _HardwareChip extends StatelessWidget {
  const _HardwareChip({required this.label, required this.available});

  final String label;
  final bool available;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: available ? p.forestSoft : p.softSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            available ? Icons.check_circle_rounded : Icons.remove_circle_outline,
            size: 15,
            color: available ? p.forest : p.mutedInk,
          ),
          const SizedBox(width: 6),
          Text(
            available ? '$label · Tersedia' : '$label · Tidak tersedia',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: available ? p.ink : p.mutedInk,
            ),
          ),
        ],
      ),
    );
  }
}

class IndoorSensorStatus extends StatefulWidget {
  const IndoorSensorStatus({super.key, required this.sensors});
  final Instruments sensors;
  @override
  State<IndoorSensorStatus> createState() => _IndoorSensorStatusState();
}

class _IndoorSensorStatusState extends State<IndoorSensorStatus> {
  Timer? poll;
  String status = 'Memeriksa sensor...';
  bool ok = true;
  bool checking = false;

  @override
  void initState() {
    super.initState();
    refresh();
    poll = Timer.periodic(const Duration(seconds: 4), (_) => refresh());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (checking) return;
    checking = true;
    final issues = <String>[];
    try {
      if (!await Geolocator.isLocationServiceEnabled()) issues.add('GPS mati');
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.whileInUse &&
          p != LocationPermission.always) {
        issues.add('izin lokasi');
      }
      if (!await Permission.activityRecognition.isGranted) {
        issues.add('izin langkah');
      }
      if (mounted && !widget.sensors.liveOrientation) {
        issues.add('arah belum terbaca');
      }
      if (mounted && !widget.sensors.liveTilt) {
        issues.add('gerak belum terbaca');
      }
    } catch (_) {
      issues.add('status perangkat belum tersedia');
    }
    final nextOk = issues.isEmpty;
    final next = nextOk ? 'Lokasi dan sensor arah siap' : issues.join(' · ');
    if (mounted && (next != status || nextOk != ok)) {
      setState(() {
        status = next;
        ok = nextOk;
      });
    }
    checking = false;
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Material(
        color: ok ? p.forestSoft : p.terracottaSoft,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (ctx) => SensorCheck(
                  indoor: true,
                  onContinue: () => Navigator.pop(ctx),
                ),
              ),
            );
            if (mounted) refresh();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  Icons.sensors_rounded,
                  size: 18,
                  color: ok ? p.forest : p.terracotta,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ok ? p.ink : p.terracotta,
                    ),
                  ),
                ),
                Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: ok ? p.forest : p.terracotta,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
