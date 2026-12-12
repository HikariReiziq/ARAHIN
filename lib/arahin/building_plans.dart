import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';
import 'catalog.dart';
import 'claim_building_page.dart';
import 'management.dart' show signedInUser;
import 'manual_building_picker.dart';
import 'plan_drafts.dart';
import 'plan_editor.dart';
import 'plan_geometry.dart';
import 'plan_intro_sheet.dart';
import 'superadmin_review.dart';
import 'survey.dart';

class BuildingPlans extends StatefulWidget {
  const BuildingPlans({
    super.key,
    required this.pin,
    required this.client,
    this.bundled,
    this.defaultBuilding,
    this.owner = false,
    this.canPublish,
    this.onBuildingChanged,
  });
  final BuildingPin pin;
  final SupabaseClient? client;
  final CampusBuilding? bundled;
  final CampusBuilding? defaultBuilding;
  final bool owner;

  /// When null, defaults to `owner && client != null`.
  final bool? canPublish;
  final VoidCallback? onBuildingChanged;
  @override
  State<BuildingPlans> createState() => _BuildingPlansState();
}

typedef OpenedFloor = ({CampusBuilding building, CampusFloor floor});

class _BuildingPlansState extends State<BuildingPlans> {
  late BuildingPin currentPin = widget.pin;
  late Future<({List<Json> cloud, List<Json> drafts, Set<int> hiddenBundled})>
  data = load();
  bool busy = false;

  bool get _canPublishLive =>
      widget.owner &&
      widget.canPublish == true &&
      signedInUser(widget.client) != null;

  bool get _canDeleteBuilding =>
      widget.owner && currentPin.id != towerId && widget.canPublish != true;

  BuildingFootprint? get _buildingFootprint {
    if (currentPin.footprintJson != null) {
      return BuildingFootprint.fromDocumentMeta({
        'alignment': currentPin.footprintJson,
      });
    }
    final firstAlign = widget.bundled?.floors.firstOrNull?.alignment;
    if (firstAlign != null) return BuildingFootprint.fromAlignment(firstAlign);
    return null;
  }

  Future<({List<Json> cloud, List<Json> drafts, Set<int> hiddenBundled})>
  load() async {
    final drafts = widget.owner
        ? await PlanDraftRepository.listDraftsForBuilding(
            widget.client,
            currentPin.id,
          )
        : <Json>[];
    final hidden = await PlaceMetadataOverrideStore.hiddenBundledFloors(
      currentPin.id,
    );
    var cloud = <Json>[];
    try {
      cloud =
          await widget.client
              ?.from('indoor_plans')
              .select('floor_number,name,revision')
              .eq('building_id', currentPin.id)
              .order('floor_number')
              .timeout(const Duration(seconds: 4)) ??
          <Json>[];
    } catch (_) {
      cloud = <Json>[];
    }
    return (cloud: cloud, drafts: drafts, hiddenBundled: hidden);
  }

  void _reload() {
    setState(() {
      data = load();
    });
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      debugPrint('BuildingPlans action error: $e');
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

  Future<void> _editBuildingInfo() async {
    final fp = _buildingFootprint;
    final existing = CustomBuildingRecord(
      id: currentPin.id,
      name: currentPin.name,
      category: currentPin.category,
      address: currentPin.address,
      center: currentPin.center,
      alignmentJson:
          currentPin.footprintJson ?? fp?.toAlignmentJson() ?? const {},
    );
    final updated = await Navigator.push<CustomBuildingRecord>(
      context,
      MaterialPageRoute(
        builder: (_) => ManualBuildingPickerPage(
          initialCenter: currentPin.center,
          existing: existing,
        ),
      ),
    );
    if (updated == null || !mounted) return;
    await action(() async {
      await CustomBuildingStore.save(updated);
      final liveSession = widget.client?.auth.currentSession;
      if (widget.client != null &&
          liveSession != null &&
          !liveSession.isExpired) {
        try {
          await widget.client!
              .rpc<void>(
                'arahin_update_building_info',
                params: {
                  'target_id': updated.id,
                  'target_name': updated.name,
                  'target_category': updated.category,
                  'target_address': updated.address,
                  'target_lat': updated.center.latitude,
                  'target_lon': updated.center.longitude,
                  'target_footprint': updated.alignmentJson.isEmpty
                      ? null
                      : updated.alignmentJson,
                },
              )
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      widget.onBuildingChanged?.call();
      if (mounted) {
        setState(() {
          currentPin = updated.toPin();
          data = load();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Info "${updated.name}" diperbarui.')),
        );
      }
    });
  }

  Future<void> _deleteBuilding() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus bangunan "${currentPin.name}"?'),
        content: const Text(
          'Pin bangunan, kotak peta, serta seluruh draf lantai terkait akan dihapus dari perangkat dan daftar klaim tertunda.',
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
      final liveSession = widget.client?.auth.currentSession;
      if (widget.client != null &&
          liveSession != null &&
          !liveSession.isExpired) {
        try {
          await widget.client!
              .rpc<void>(
                'arahin_cancel_my_claim',
                params: {'target_building': currentPin.id},
              )
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      await CustomBuildingStore.delete(currentPin.id);
      await PlanDraftRepository.deleteAllForBuilding(
        client: widget.client,
        buildingId: currentPin.id,
      );
      widget.onBuildingChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bangunan "${currentPin.name}" dihapus.')),
        );
        Navigator.pop(context);
      }
    });
  }

  Future<void> _openClaimWithDraft(List<Json> drafts) async {
    final client = widget.client;
    if (client == null) return;
    PlanDraftBundle? bundle;
    if (drafts.isNotEmpty) {
      final latest = drafts.last;
      final doc = latest['document'];
      if (doc is Json) {
        bundle = PlanDraftBundle(
          floorNumber: (latest['floor_number'] as num?)?.toInt() ?? 1,
          name: (latest['name'] as String?) ?? '${currentPin.name} · Lantai 1',
          document: doc,
        );
      }
    }
    final customRec = CustomBuildingRecord(
      id: currentPin.id,
      name: currentPin.name,
      category: currentPin.category,
      address: currentPin.address,
      center: currentPin.center,
      alignmentJson:
          currentPin.footprintJson ??
          _buildingFootprint?.toAlignmentJson() ??
          const {},
    );
    final submitted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaimBuildingPage(
          client: client,
          pin: currentPin,
          defaultBuilding:
              widget.defaultBuilding ??
              widget.bundled ??
              CampusBuilding(
                name: currentPin.name,
                center: currentPin.center,
                floors: const [],
              ),
          customRecord: customRec,
          initialDraft: bundle,
        ),
      ),
    );
    if (submitted == true && mounted) {
      widget.onBuildingChanged?.call();
      _reload();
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
        buildingName: currentPin.name,
        footprint: _buildingFootprint,
      );
      if (!mounted || introChoice == null) return;
      openRecommend = introChoice == FloorIntroAction.templateOrAi;
    }

    Json? row = localDraft;
    if (row == null && cloudMeta != null && widget.client != null) {
      try {
        row = await widget.client!
            .from('indoor_plans')
            .select()
            .eq('building_id', currentPin.id)
            .eq('floor_number', cloudMeta['floor_number'])
            .single()
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        if (implementedFloor == null) rethrow;
      }
    }
    if (row == null && implementedFloor != null) {
      row = await PlanLocalDraftStore.rowFromImplementedFloor(
        buildingId: currentPin.id,
        buildingName: currentPin.name,
        floor: implementedFloor,
      );
    }
    if (row != null) {
      row = await PlaceMetadataOverrideStore.applyToEditorRow(
        currentPin.id,
        row,
      );
    }
    if (!mounted) return;
    var draftSaved = false;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(
          client: widget.client,
          pin: currentPin,
          row: row,
          canPublish: _canPublishLive,
          onDraftSaved: () => draftSaved = true,
          initialFootprint: _buildingFootprint,
          openRecommendOnStart: openRecommend,
        ),
      ),
    );
    if ((ok == true || draftSaved) && mounted) {
      widget.onBuildingChanged?.call();
      _reload();
    }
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
        await PlanDraftRepository.deleteDraft(
          client: widget.client,
          buildingId: currentPin.id,
          floorNumber: floorNumber,
        );
      }
      if (hasCloud && _canPublishLive && widget.client != null) {
        await widget.client!
            .from('indoor_plans')
            .delete()
            .eq('building_id', currentPin.id)
            .eq('floor_number', floorNumber)
            .timeout(const Duration(seconds: 4));
      }
      if (hasBundled && !hasDraft && !hasCloud) {
        await PlaceMetadataOverrideStore.hideBundledFloor(
          currentPin.id,
          floorNumber,
        );
      }
      widget.onBuildingChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Denah Lantai $floorNumber dihapus.')),
        );
        _reload();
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
        currentPin.id,
        f,
      );
    }
    if (cloud && widget.client != null) {
      try {
        final result = await widget.client!
            .from('indoor_plans')
            .select('floor_number,document')
            .eq('building_id', currentPin.id)
            .order('floor_number')
            .timeout(const Duration(seconds: 4));
        for (final row in result) {
          final f = await PlaceMetadataOverrideStore.applyToFloor(
            currentPin.id,
            publishedFloor(row),
          );
          floors[f.number] = f;
        }
      } catch (_) {}
    }
    if (widget.owner) {
      for (final draft in drafts) {
        try {
          final f = await PlaceMetadataOverrideStore.applyToFloor(
            currentPin.id,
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
      name: currentPin.name,
      center: currentPin.center,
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
              buildingId: currentPin.id,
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
    final fp = _buildingFootprint;
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: Text(currentPin.name),
        actions: [
          if (widget.owner)
            IconButton(
              tooltip: 'Ubah nama, titik, & kotak peta',
              icon: Icon(Icons.edit_location_alt_outlined, color: p.forest),
              onPressed: busy ? null : _editBuildingInfo,
            ),
          if (_canDeleteBuilding)
            IconButton(
              tooltip: 'Hapus bangunan',
              icon: Icon(Icons.delete_outline_rounded, color: p.terracotta),
              onPressed: busy ? null : _deleteBuilding,
            ),
        ],
      ),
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
                  if (widget.owner) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          ArahinIconBadge(
                            icon: currentPin.category == 'house'
                                ? Icons.home_rounded
                                : Icons.apartment_rounded,
                            background: p.forestSoft,
                            foreground: p.forest,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  buildingCategoryLabel(currentPin.category),
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        color: p.ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                Text(
                                  fp != null
                                      ? 'Kotak peta ${fp.widthM.round()} m x ${fp.lengthM.round()} m${currentPin.address.isEmpty ? "" : " · ${currentPin.address}"}'
                                      : currentPin.address.isEmpty
                                      ? 'Ketuk tombol ubah untuk mengatur nama atau titik pin'
                                      : currentPin.address,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: busy ? null : _editBuildingInfo,
                            child: const Text('Ubah'),
                          ),
                        ],
                      ),
                    ),
                  ],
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
                      onPressed: _reload,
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
                              ? '${byDraft[n]!['name']} · ${byDraft[n]!['cloud_draft'] == true ? "Tersimpan di database" : "Draf perangkat"}'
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
                                  currentPin.id,
                                  h,
                                );
                              }
                              if (!mounted) return;
                              widget.onBuildingChanged?.call();
                              _reload();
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
                    if (!_canPublishLive && widget.client != null) ...[
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.verified_user_outlined),
                        label: Text(
                          drafts.isEmpty
                              ? 'Ajukan klaim bangunan ini'
                              : 'Ajukan klaim dengan draf ini',
                        ),
                        onPressed: busy
                            ? null
                            : () => _openClaimWithDraft(drafts),
                      ),
                    ],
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
