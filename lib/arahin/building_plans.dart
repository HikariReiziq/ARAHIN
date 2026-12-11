import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'campus.dart';
import 'catalog.dart';
import 'plan_drafts.dart';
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
  late Future<({List<Json> cloud, List<Json> drafts})> data = load();
  bool busy = false;

  Future<({List<Json> cloud, List<Json> drafts})> load() async {
    final drafts = widget.owner
        ? await PlanLocalDraftStore.listDrafts(widget.pin.id)
        : <Json>[];
    final cloud =
        await widget.client
            ?.from('indoor_plans')
            .select('floor_number,name,revision')
            .eq('building_id', widget.pin.id)
            .order('floor_number') ??
        <Json>[];
    return (cloud: cloud, drafts: drafts);
  }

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

  Future<void> editFloor({
    Json? cloudMeta,
    Json? localDraft,
    CampusFloor? implementedFloor,
  }) async {
    Json? row = localDraft;
    if (row == null && cloudMeta != null && widget.client != null) {
      row = await widget.client!
          .from('indoor_plans')
          .select()
          .eq('building_id', widget.pin.id)
          .eq('floor_number', cloudMeta['floor_number'])
          .single();
    }
    if (row == null && implementedFloor != null) {
      row = await PlanLocalDraftStore.rowFromImplementedFloor(
        buildingId: widget.pin.id,
        buildingName: widget.pin.name,
        floor: implementedFloor,
      );
    }
    if (!mounted) return;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(
          client: widget.client,
          pin: widget.pin,
          row: row,
          canPublish: widget.owner && widget.client != null,
        ),
      ),
    );
    if (ok == true && mounted) setState(() => data = load());
  }

  Future<void> open(
    int number, {
    required bool cloud,
    required List<Json> drafts,
    bool survey = false,
  }) async {
    final floors = {
      for (final f in widget.bundled?.floors ?? <CampusFloor>[]) f.number: f,
    };
    if (cloud && widget.client != null) {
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
    if (widget.owner) {
      for (final draft in drafts) {
        try {
          final f = publishedFloor(draft);
          floors[f.number] = f;
        } catch (_) {}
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
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(title: Text(widget.pin.name)),
      body: FutureBuilder<({List<Json> cloud, List<Json> drafts})>(
        future: data,
        builder: (context, snap) {
          final cloud = snap.data?.cloud ?? const <Json>[];
          final drafts = snap.data?.drafts ?? const <Json>[];
          final byCloud = {for (final r in cloud) r['floor_number'] as int: r};
          final byDraft = {for (final d in drafts) d['floor_number'] as int: d};
          final byBundled = {
            for (final f in widget.bundled?.floors ?? <CampusFloor>[])
              f.number: f,
          };
          final numbers = {
            ...byCloud.keys,
            ...byDraft.keys,
            ...byBundled.keys,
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
                  onPressed: () => setState(() => data = load()),
                  label: const Text('Denah daring gagal dimuat · coba lagi'),
                ),
              if (numbers.isEmpty && snap.hasData)
                const Text('Belum ada denah untuk gedung ini.'),
              for (final n in numbers)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: ArahinIconBadge(
                      icon: Icons.layers_outlined,
                      background: byDraft[n] != null
                          ? p.terracottaSoft
                          : p.forestSoft,
                      foreground: byDraft[n] != null ? p.terracotta : p.forest,
                    ),
                    title: Text('Lantai $n'),
                    subtitle: Text(
                      byDraft[n] != null
                          ? '${byDraft[n]!['name']} · Draf lokal belum terbit'
                          : byCloud[n]?['name'] as String? ??
                                'Denah terimplementasi · siap diedit',
                    ),
                    onTap: busy
                        ? null
                        : () => action(
                            () => open(
                              n,
                              cloud: cloud.isNotEmpty,
                              drafts: drafts,
                            ),
                          ),
                    trailing: widget.owner
                        ? IconButton(
                            tooltip: 'Edit lantai $n',
                            icon: Icon(Icons.edit_outlined, color: p.terracotta),
                            onPressed: busy
                                ? null
                                : () => action(
                                    () => editFloor(
                                      cloudMeta: byCloud[n],
                                      localDraft: byDraft[n],
                                      implementedFloor: byBundled[n],
                                    ),
                                  ),
                          )
                        : const Icon(Icons.chevron_right),
                  ),
                ),
              if (widget.owner) ...[
                const SizedBox(height: 6),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(
                    numbers.isEmpty
                        ? 'Buat atau unggah denah'
                        : 'Tambahkan lantai denah',
                  ),
                  onPressed: busy ? null : () => action(() => editFloor()),
                ),
                if (numbers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.route),
                    label: const Text('Survei checkpoint'),
                    onPressed: busy
                        ? null
                        : () => action(
                            () => open(
                              numbers.first,
                              cloud: cloud.isNotEmpty,
                              drafts: drafts,
                              survey: true,
                            ),
                          ),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}
