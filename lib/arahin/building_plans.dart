import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';
import 'catalog.dart';
import 'plan_drafts.dart';
import 'plan_editor.dart';
import 'plan_geometry.dart';
import 'plan_intro_sheet.dart';
import 'survey.dart';

class BuildingPlans extends StatefulWidget {
  const BuildingPlans({
    super.key,
    required this.pin,
    required this.client,
    this.bundled,
    this.owner = false,
    this.canPublish,
  });
  final BuildingPin pin;
  final SupabaseClient? client;
  final CampusBuilding? bundled;
  final bool owner;

  /// When null, defaults to `owner && client != null`.
  final bool? canPublish;
  @override
  State<BuildingPlans> createState() => _BuildingPlansState();
}

typedef OpenedFloor = ({CampusBuilding building, CampusFloor floor});

class _BuildingPlansState extends State<BuildingPlans> {
  late Future<({List<Json> cloud, List<Json> drafts, Set<int> hiddenBundled})>
  data = load();
  bool busy = false;

  bool get _canPublishLive =>
      (widget.canPublish ?? (widget.owner && widget.client != null)) &&
      widget.client != null;

  BuildingFootprint? get _buildingFootprint {
    if (widget.pin.footprintJson != null) {
      return BuildingFootprint.fromDocumentMeta({
        'alignment': widget.pin.footprintJson,
      });
    }
    final firstAlign = widget.bundled?.floors.firstOrNull?.alignment;
    if (firstAlign != null) return BuildingFootprint.fromAlignment(firstAlign);
    return null;
  }

  Future<({List<Json> cloud, List<Json> drafts, Set<int> hiddenBundled})>
  load() async {
    final drafts = widget.owner
        ? await PlanLocalDraftStore.listDrafts(widget.pin.id)
        : <Json>[];
    final hidden = await PlaceMetadataOverrideStore.hiddenBundledFloors(
      widget.pin.id,
    );
    var cloud = <Json>[];
    try {
      cloud =
          await widget.client
              ?.from('indoor_plans')
              .select('floor_number,name,revision')
              .eq('building_id', widget.pin.id)
              .order('floor_number') ??
          <Json>[];
    } catch (_) {
      cloud = <Json>[];
    }
    return (cloud: cloud, drafts: drafts, hiddenBundled: hidden);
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
            content: Text('Denah gagal diproses. Periksa koneksi lalu ulangi.'),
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
    final isNewFloor =
        cloudMeta == null && localDraft == null && implementedFloor == null;
    var openRecommend = false;
    if (isNewFloor) {
      final introChoice = await PlanIntroSheet.showIfNeeded(
        context,
        buildingName: widget.pin.name,
        footprint: _buildingFootprint,
      );
      if (!mounted || introChoice == null) return;
      openRecommend = introChoice == FloorIntroAction.templateOrAi;
    }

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
      final withOverrides = await PlaceMetadataOverrideStore.applyToFloor(
        widget.pin.id,
        implementedFloor,
      );
      row = await PlanLocalDraftStore.rowFromImplementedFloor(
        buildingId: widget.pin.id,
        buildingName: widget.pin.name,
        floor: withOverrides,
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
          canPublish: _canPublishLive,
          initialFootprint: _buildingFootprint,
          openRecommendOnStart: openRecommend,
        ),
      ),
    );
    if (ok == true && mounted) setState(() => data = load());
  }

  Future<void> deleteFloor({
    required int floorNumber,
    required bool hasCloud,
    required bool hasDraft,
    required bool hasBundled,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus denah Lantai $floorNumber?'),
        content: Text(
          hasCloud && _canPublishLive
              ? 'Denah Lantai $floorNumber akan dihapus dari daftar lantai gedung ini.'
              : hasDraft
              ? 'Draf lokal Lantai $floorNumber akan dihapus dari perangkat ini.'
              : 'Lantai $floorNumber akan disembunyikan dari daftar lantai di perangkat ini (bisa dipulihkan kembali).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    await action(() async {
      if (hasDraft) {
        await PlanLocalDraftStore.deleteDraft(widget.pin.id, floorNumber);
      }
      if (hasCloud && _canPublishLive && widget.client != null) {
        await widget.client!
            .from('indoor_plans')
            .delete()
            .eq('building_id', widget.pin.id)
            .eq('floor_number', floorNumber);
      }
      if (hasBundled && !hasDraft && !hasCloud) {
        await PlaceMetadataOverrideStore.hideBundledFloor(
          widget.pin.id,
          floorNumber,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Denah Lantai $floorNumber dihapus.')),
        );
        setState(() => data = load());
      }
    });
  }

  Future<void> open(
    int number, {
    required bool cloud,
    required List<Json> drafts,
    required Set<int> hiddenBundled,
    bool survey = false,
  }) async {
    final floors = <int, CampusFloor>{};
    for (final f in widget.bundled?.floors ?? <CampusFloor>[]) {
      if (hiddenBundled.contains(f.number)) continue;
      floors[f.number] = await PlaceMetadataOverrideStore.applyToFloor(
        widget.pin.id,
        f,
      );
    }
    if (cloud && widget.client != null) {
      final result = await widget.client!
          .from('indoor_plans')
          .select('floor_number,document')
          .eq('building_id', widget.pin.id)
          .order('floor_number');
      for (final row in result) {
        final f = await PlaceMetadataOverrideStore.applyToFloor(
          widget.pin.id,
          publishedFloor(row),
        );
        floors[f.number] = f;
      }
    }
    if (widget.owner) {
      for (final draft in drafts) {
        try {
          final f = await PlaceMetadataOverrideStore.applyToFloor(
            widget.pin.id,
            publishedFloor(draft),
          );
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
    } else if (floors[number] != null) {
      Navigator.pop(context, (building: building, floor: floors[number]!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(title: Text(widget.pin.name)),
      body:
          FutureBuilder<
            ({List<Json> cloud, List<Json> drafts, Set<int> hiddenBundled})
          >(
            future: data,
            builder: (context, snap) {
              final cloud = snap.data?.cloud ?? const <Json>[];
              final drafts = snap.data?.drafts ?? const <Json>[];
              final hidden = snap.data?.hiddenBundled ?? const <int>{};
              final byCloud = {
                for (final r in cloud) r['floor_number'] as int: r,
              };
              final byDraft = {
                for (final d in drafts) d['floor_number'] as int: d,
              };
              final byBundled = {
                for (final f in widget.bundled?.floors ?? <CampusFloor>[])
                  if (!hidden.contains(f.number)) f.number: f,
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
                    const Text('Belum ada denah untuk bangunan ini.'),
                  for (final n in numbers)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: ArahinIconBadge(
                          icon: Icons.layers_outlined,
                          background: byDraft[n] != null
                              ? p.terracottaSoft
                              : p.forestSoft,
                          foreground: byDraft[n] != null
                              ? p.terracotta
                              : p.forest,
                        ),
                        title: Text('Lantai $n'),
                        subtitle: Text(
                          byDraft[n] != null
                              ? '${byDraft[n]!['name']} · Draf lokal'
                              : byCloud[n]?['name'] as String? ??
                                    'Denah siap dibuka${widget.owner ? " · siap diedit" : ""}',
                        ),
                        onTap: busy
                            ? null
                            : () => action(
                                () => open(
                                  n,
                                  cloud: cloud.isNotEmpty,
                                  drafts: drafts,
                                  hiddenBundled: hidden,
                                ),
                              ),
                        trailing: widget.owner
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Edit lantai $n',
                                    icon: Icon(
                                      Icons.edit_outlined,
                                      color: p.forest,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => action(
                                            () => editFloor(
                                              cloudMeta: byCloud[n],
                                              localDraft: byDraft[n],
                                              implementedFloor: byBundled[n],
                                            ),
                                          ),
                                  ),
                                  IconButton(
                                    tooltip: 'Hapus lantai $n',
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      color: p.terracotta,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => deleteFloor(
                                            floorNumber: n,
                                            hasCloud: byCloud[n] != null,
                                            hasDraft: byDraft[n] != null,
                                            hasBundled: byBundled[n] != null,
                                          ),
                                  ),
                                ],
                              )
                            : const Icon(Icons.chevron_right),
                      ),
                    ),
                  if (widget.owner && hidden.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              for (final h in hidden) {
                                await PlaceMetadataOverrideStore.unhideBundledFloor(
                                  widget.pin.id,
                                  h,
                                );
                              }
                              if (mounted) setState(() => data = load());
                            },
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: Text(
                        'Pulihkan ${hidden.length} lantai bawaan yang disembunyikan',
                      ),
                    ),
                  ],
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
                                  hiddenBundled: hidden,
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
