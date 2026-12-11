import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../positioning/positioning_math.dart';
import 'campus.dart';
import 'catalog.dart';
import 'steps.dart';

({double median, double min, double max})? surveyStats(Iterable<num> values) {
  final sorted = values.map((v) => v.toDouble()).toList()..sort();
  if (sorted.isEmpty) return null;
  final mid = sorted.length ~/ 2;
  return (
    median: sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2,
    min: sorted.first,
    max: sorted.last,
  );
}

class SurveyPage extends StatefulWidget {
  const SurveyPage({
    super.key,
    required this.building,
    required this.userId,
    this.buildingId = towerId,
  });
  final CampusBuilding building;
  final String userId;
  final String buildingId;
  @override
  State<SurveyPage> createState() => _SurveyPageState();
}

class _SurveyPageState extends State<SurveyPage> {
  final session = StepSession();
  final distance = TextEditingController(),
      calibrationSteps = TextEditingController();
  late CampusFloor floor = widget.building.floors.first;
  String? from, to, feedback;
  double? length;
  bool walking = false, busy = true;
  DateTime? started;
  List<Json> records = [];
  String get prefix => 'arahin.survey.${widget.userId}';
  String get historyKey => '$prefix.${widget.buildingId}';
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(historyKey) ?? [];
      records = saved.map((s) => jsonDecode(s) as Json).toList();
      length = prefs.getDouble('$prefix.stepLength');
    } catch (_) {
      feedback = 'Riwayat survei gagal dimuat';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    session.dispose();
    distance.dispose();
    calibrationSteps.dispose();
    super.dispose();
  }

  Future<void> calibrate() async {
    final measured = double.tryParse(distance.text.replaceAll(',', '.')) ?? 0;
    final value = PositioningMath.computeStepLength(
      int.tryParse(calibrationSteps.text) ?? 0,
      distanceM: measured,
    );
    if (value == null) {
      setState(
        () => feedback =
            'Periksa jarak dan jumlah langkah pada lintasan kalibrasi.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setDouble('$prefix.stepLength', value)) {
        throw StateError('save');
      }
      if (mounted) {
        setState(() {
          length = value;
          feedback = 'Kalibrasi tersimpan';
        });
      }
    } catch (_) {
      if (mounted) setState(() => feedback = 'Kalibrasi gagal disimpan');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> start() async {
    setState(() {
      walking = true;
      busy = true;
      feedback = null;
    });
    await session.start();
    if (mounted) {
      setState(() {
        started = DateTime.now();
        busy = false;
      });
    }
  }

  Future<void> arrive() async {
    setState(() => busy = true);
    final measured = session.complete && session.count > 0;
    await session.stop();
    final destination = floor.places.firstWhere((p) => p.id == to);
    final aligned = floor.alignment?.at(
      destination.x / floor.width,
      destination.y / floor.length,
    );
    double? horizontalError, reportedAccuracy;
    DateTime? observed;
    if (aligned != null) {
      try {
        final fix = await Geolocator.getLastKnownPosition().timeout(
          const Duration(seconds: 2),
        );
        if (fix != null) {
          final age = DateTime.now().difference(fix.timestamp);
          if (!age.isNegative &&
              age <= const Duration(seconds: 10) &&
              fix.accuracy.isFinite &&
              fix.accuracy > 0) {
            horizontalError = Geolocator.distanceBetween(
              fix.latitude,
              fix.longitude,
              aligned.latitude,
              aligned.longitude,
            );
            reportedAccuracy = fix.accuracy;
            observed = fix.timestamp.toUtc();
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final record = <String, dynamic>{
      'checkpointOffsetM': ?horizontalError,
      'reportedAccuracyM': ?reportedAccuracy,
      if (observed != null) 'fixTime': observed.toIso8601String(),
      'floor': floor.number,
      'from': from,
      'to': to,
      'started': started!.toUtc().toIso8601String(),
      'confirmed': DateTime.now().toUtc().toIso8601String(),
      'steps': measured ? session.count : null,
      'meters': measured && length != null ? length! * session.count : null,
      'sources': session.sources.toList(),
    };
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = [...records, record];
      if (!await prefs.setStringList(
        historyKey,
        next.map(jsonEncode).toList(),
      )) {
        throw StateError('save');
      }
      if (mounted) {
        setState(() {
          records = next;
          walking = false;
          feedback = 'Kedatangan dikonfirmasi dan tersimpan';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => feedback = 'Gagal menyimpan. Tekan konfirmasi lagi.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget checkpoint(
    String label,
    String? selected,
    String? excluded,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('${floor.number}-$label-$selected'),
    initialValue: selected,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final p in floor.places.where((p) => p.id != excluded))
        DropdownMenuItem(value: p.id, child: Text(p.name)),
    ],
    onChanged: walking || busy ? null : change,
  );

  @override
  Widget build(BuildContext context) {
    final segments = records
        .where(
          (r) =>
              r['floor'] == floor.number && r['from'] == from && r['to'] == to,
        )
        .toList();
    final counted = surveyStats(
      segments.map((r) => r['steps']).whereType<num>(),
    );
    final stats = surveyStats(
      segments.map((r) => r['meters']).whereType<num>(),
    );
    final offset = surveyStats(
      segments.map((r) => r['checkpointOffsetM']).whereType<num>(),
    );
    final endName = floor.places.where((p) => p.id == to).firstOrNull?.name;
    return Scaffold(
      appBar: AppBar(title: const Text('Survei checkpoint')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          DropdownButtonFormField<int>(
            initialValue: floor.number,
            decoration: const InputDecoration(labelText: 'Lantai'),
            items: [
              for (final f in widget.building.floors)
                DropdownMenuItem(
                  value: f.number,
                  child: Text('Lantai ${f.number}'),
                ),
            ],
            onChanged: walking || busy
                ? null
                : (v) => setState(() {
                    floor = widget.building.floors.firstWhere(
                      (f) => f.number == v,
                    );
                    from = to = null;
                  }),
          ),
          checkpoint(
            'Checkpoint awal',
            from,
            to,
            (v) => setState(() => from = v),
          ),
          checkpoint(
            'Checkpoint tujuan',
            to,
            from,
            (v) => setState(() => to = v),
          ),
          if (!walking)
            ExpansionTile(
              title: const Text('Kalibrasi panjang langkah'),
              subtitle: Text(
                length == null
                    ? 'Belum dikalibrasi · jarak belum tersedia'
                    : '${length!.toStringAsFixed(2)} m per langkah',
              ),
              children: [
                TextField(
                  controller: distance,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Jarak lintasan terukur (m)',
                  ),
                ),
                TextField(
                  controller: calibrationSteps,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Langkah yang Anda hitung pada lintasan',
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : calibrate,
                  child: const Text('Simpan kalibrasi'),
                ),
              ],
            ),
          if (!walking)
            FilledButton(
              onPressed: busy || from == null || to == null ? null : start,
              child: const Text('Saya di checkpoint awal · mulai'),
            ),
          if (walking)
            ListenableBuilder(
              listenable: session,
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${session.count} langkah · ${session.status}'),
                  if (!session.complete && !busy)
                    const Text('Kedatangan dapat dicatat manual.'),
                  if (length != null && session.complete)
                    Text(
                      'Jarak perkiraan ${(length! * session.count).toStringAsFixed(1)} m',
                    ),
                  Text('Cocokkan papan $endName sebelum mengonfirmasi.'),
                  FilledButton(
                    onPressed: busy ? null : arrive,
                    child: Text('Saya sampai di $endName'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            await session.stop();
                            if (mounted) setState(() => walking = false);
                          },
                    child: const Text('Batalkan survei'),
                  ),
                ],
              ),
            ),
          if (feedback != null) Text(feedback!),
          if (segments.isNotEmpty) ...[
            const Divider(),
            Text('${segments.length} survei pada segmen ini'),
            if (offset != null)
              Text(
                'Selisih posisi HP terhadap pin: median ${offset.median.toStringAsFixed(1)} m (hanya sampel lokasi segar).',
              ),
            if (!walking && floor.places.length > 1)
              OutlinedButton.icon(
                icon: const Icon(Icons.route),
                label: const Text('Lanjut ke checkpoint berikutnya'),
                onPressed: () {
                  final i = floor.places.indexWhere((p) => p.id == to);
                  setState(() {
                    from = to;
                    to = floor.places[(i + 1) % floor.places.length].id;
                    feedback = null;
                  });
                },
              ),
            if (counted != null)
              Text(
                'Median ${counted.median.toStringAsFixed(1)} langkah · rentang ${counted.min.toInt()}–${counted.max.toInt()} langkah',
              ),
            if (stats != null)
              Text(
                'Median ${stats.median.toStringAsFixed(1)} m · rentang ${stats.min.toStringAsFixed(1)}–${stats.max.toStringAsFixed(1)} m',
              ),
            for (final r in segments.reversed)
              ListTile(
                title: Text(
                  r['steps'] == null
                      ? 'Checkpoint manual'
                      : "${r['steps']} langkah",
                ),
                subtitle: Text(
                  DateTime.parse(r['confirmed'] as String)
                      .toLocal()
                      .toString()
                      .split('.')
                      .first,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
