import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'campus.dart';
import 'catalog.dart';
import 'plan_editor.dart';
import 'plan_geometry.dart';
import 'survey.dart';

class BuildingPlans extends StatefulWidget {
  const BuildingPlans({
    super.key,
    required this.pin,
    required this.client,
    this.bundled,
    this.owner = false,
  });
  final BuildingPin pin;
  final SupabaseClient? client;
  final CampusBuilding? bundled;
  final bool owner;
  @override
  State<BuildingPlans> createState() => _BuildingPlansState();
}

typedef OpenedFloor = ({CampusBuilding building, CampusFloor floor});

class _BuildingPlansState extends State<BuildingPlans> {
  late Future<List<Json>> rows = load();
  bool busy = false;
  Future<List<Json>> load() async =>
      await widget.client
          ?.from('indoor_plans')
          .select('floor_number,name,revision')
          .eq('building_id', widget.pin.id)
          .order('floor_number') ??
      [];
  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Denah gagal dimuat. Periksa koneksi lalu ulangi.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Json? meta]) async {
    final client = widget.client!;
    final row = meta == null
        ? null
        : await client
              .from('indoor_plans')
              .select()
              .eq('building_id', widget.pin.id)
              .eq('floor_number', meta['floor_number'])
              .single();
    if (!mounted) return;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(client: client, pin: widget.pin, row: row),
      ),
    );
    if (ok == true && mounted) setState(() => rows = load());
  }

  Future<void> open(
    int number, {
    required bool cloud,
    bool survey = false,
  }) async {
    final floors = {
      for (final f in widget.bundled?.floors ?? <CampusFloor>[]) f.number: f,
    };
    if (cloud) {
      final result = await widget.client!
          .from('indoor_plans')
          .select('floor_number,document')
          .eq('building_id', widget.pin.id)
          .order('floor_number');
      for (final row in result) {
        final f = publishedFloor(row);
        floors[f.number] = f;
      }
    }
    if (!mounted) return;
    final all = floors.values.toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final building = CampusBuilding(
      name: widget.pin.name,
      center: widget.pin.center,
      floors: all,
    );
    if (survey) {
      final id = widget.client?.auth.currentUser?.id;
      if (id != null) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SurveyPage(
              building: building,
              buildingId: widget.pin.id,
              userId: id,
            ),
          ),
        );
      }
    } else {
      Navigator.pop(context, (building: building, floor: floors[number]!));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.pin.name)),
    body: FutureBuilder<List<Json>>(
      future: rows,
      builder: (context, snap) {
        final cloud = snap.data ?? [];
        final byNumber = {for (final r in cloud) r['floor_number'] as int: r};
        final numbers = {
          ...byNumber.keys,
          ...?widget.bundled?.floors.map((f) => f.number),
        }.toList()..sort();
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              'Denah per lantai',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 12),
            if (busy || snap.connectionState == ConnectionState.waiting)
              const LinearProgressIndicator(),
            if (snap.hasError)
              TextButton.icon(
                icon: const Icon(Icons.refresh),
                onPressed: () => setState(() => rows = load()),
                label: const Text('Denah daring gagal dimuat · coba lagi'),
              ),
            if (numbers.isEmpty && snap.hasData)
              const Text('Belum ada denah untuk gedung ini.'),
            for (final n in numbers)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.layers_outlined),
                  title: Text('Lantai $n'),
                  subtitle: Text(byNumber[n]?['name'] ?? 'Denah kampus bawaan'),
                  onTap: busy
                      ? null
                      : () => action(() => open(n, cloud: cloud.isNotEmpty)),
                  trailing: widget.owner && byNumber[n] != null
                      ? IconButton(
                          tooltip: 'Edit lantai $n',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: busy
                              ? null
                              : () => action(() => edit(byNumber[n])),
                        )
                      : const Icon(Icons.chevron_right),
                ),
              ),
            if (widget.owner) ...[
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: Text(
                  numbers.isEmpty
                      ? 'Buat atau unggah denah'
                      : 'Tambahkan lantai denah',
                ),
                onPressed: busy ? null : () => action(() => edit()),
              ),
              if (numbers.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.route),
                  label: const Text('Survei checkpoint'),
                  onPressed: busy
                      ? null
                      : () => action(
                          () => open(
                            numbers.first,
                            cloud: cloud.isNotEmpty,
                            survey: true,
                          ),
                        ),
                ),
            ],
          ],
        );
      },
    ),
  );
}
