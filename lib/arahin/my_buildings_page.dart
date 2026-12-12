import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_plans.dart';
import 'campus.dart';
import 'catalog.dart';
import 'claim_building_page.dart';
import 'management.dart';
import 'manual_building_picker.dart';
import 'plan_drafts.dart';

class _ManagedBuildingItem {
  const _ManagedBuildingItem({
    required this.pin,
    required this.status,
    required this.isLocalCustom,
    this.customRecord,
  });

  final BuildingPin pin;

  /// `'approved'`, `'pending'`, `'rejected'`, or `'local'`.
  final String status;
  final bool isLocalCustom;
  final CustomBuildingRecord? customRecord;
}

/// Manager Tab 2 ("Kelola Gedung"): lists all buildings the user has claimed or
/// saved locally, with full CRUD (add new manual building on map, edit info &
/// footprint box, manage floors, submit claim, cancel pending claim, delete
/// local draft building).
class MyBuildingsPage extends StatefulWidget {
  const MyBuildingsPage({
    super.key,
    required this.client,
    required this.defaultBuilding,
    required this.bundledBuildings,
    required this.catalogPins,
    required this.initialMapCenter,
    required this.onOpenFloor,
    required this.onChanged,
  });

  final SupabaseClient? client;
  final CampusBuilding defaultBuilding;
  final Map<String, CampusBuilding> bundledBuildings;
  final List<BuildingPin> catalogPins;
  final LatLng initialMapCenter;
  final void Function(String buildingId, OpenedFloor opened) onOpenFloor;
  final VoidCallback onChanged;

  @override
  State<MyBuildingsPage> createState() => _MyBuildingsPageState();
}

class _MyBuildingsPageState extends State<MyBuildingsPage> {
  List<_ManagedBuildingItem> items = const [];
  bool loading = true;
  bool busy = false;
  String? notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      notice = null;
    });
    final byId = <String, _ManagedBuildingItem>{};

    // 1. Local custom buildings saved on device
    final locals = await CustomBuildingStore.list();
    for (final rec in locals) {
      byId[rec.id] = _ManagedBuildingItem(
        pin: rec.toPin(),
        status: 'local',
        isLocalCustom: true,
        customRecord: rec,
      );
    }

    // 2. Bundled personal/demo buildings (e.g. Rumah Hikari)
    for (final entry in widget.bundledBuildings.entries) {
      if (entry.key == towerId || byId.containsKey(entry.key)) continue;
      final b = entry.value;
      final align = b.floors.isEmpty ? null : b.floors.first.alignment;
      final alignJson = align == null
          ? <String, dynamic>{}
          : {
              'verified': true,
              'orientationConfirmed': true,
              'radiusM': align.radiusM,
              'topLeft': [align.topLeft.latitude, align.topLeft.longitude],
              'topRight': [align.topRight.latitude, align.topRight.longitude],
              'bottomLeft': [
                align.bottomLeft.latitude,
                align.bottomLeft.longitude,
              ],
            };
      final rec = CustomBuildingRecord(
        id: entry.key,
        name: b.name,
        category: 'house',
        address: 'Jalan Ubud III, Surabaya',
        center: b.center,
        alignmentJson: alignJson,
      );
      byId[entry.key] = _ManagedBuildingItem(
        pin: rec.toPin(),
        status: 'local',
        isLocalCustom: true,
        customRecord: rec,
      );
    }

    // 3. Cloud claims for the signed-in manager
    final client = widget.client;
    final user = signedInUser(client);
    if (client != null && user != null) {
      try {
        final rows = await client
            .rpc<List<dynamic>>('arahin_my_claims')
            .timeout(const Duration(seconds: 6));
        for (final raw in rows) {
          final r = Map<String, dynamic>.from(raw as Map);
          final id = r['building_id'] as String;
          final pin = BuildingPin(
            id: id,
            name: r['building_name'] as String,
            center: LatLng(
              (r['latitude'] as num).toDouble(),
              (r['longitude'] as num).toDouble(),
            ),
            category: (r['category'] as String?) ?? 'campus',
            address: (r['address'] as String?) ?? '',
            footprintJson: r['footprint_json'] is Map
                ? Map<String, dynamic>.from(r['footprint_json'] as Map)
                : byId[id]?.pin.footprintJson,
          );
          byId[id] = _ManagedBuildingItem(
            pin: pin,
            status: (r['status'] as String?) ?? 'pending',
            isLocalCustom: byId[id]?.isLocalCustom ?? false,
            customRecord: byId[id]?.customRecord,
          );
        }
      } catch (_) {
        // Fallback for servers before migration 0006
        try {
          final rows = await client
              .from('building_claims')
              .select('building_id,status')
              .eq('applicant_id', user.id)
              .timeout(const Duration(seconds: 5));
          for (final raw in rows) {
            final id = raw['building_id'] as String;
            final pin =
                widget.catalogPins.where((p) => p.id == id).firstOrNull ??
                byId[id]?.pin ??
                BuildingPin(
                  id: id,
                  name: id == towerId ? widget.defaultBuilding.name : id,
                  center: widget.defaultBuilding.center,
                );
            byId[id] = _ManagedBuildingItem(
              pin: pin,
              status: (raw['status'] as String?) ?? 'pending',
              isLocalCustom: byId[id]?.isLocalCustom ?? false,
              customRecord: byId[id]?.customRecord,
            );
          }
        } catch (_) {}
      }
    }

    // Ensure Tower 2 ITS is always accessible in manager demo if it has local drafts
    if (!byId.containsKey(towerId)) {
      final drafts = await PlanLocalDraftStore.listDrafts(towerId);
      if (drafts.isNotEmpty) {
        byId[towerId] = _ManagedBuildingItem(
          pin: BuildingPin(
            id: towerId,
            name: widget.defaultBuilding.name,
            center: widget.defaultBuilding.center,
            category: 'campus',
          ),
          status: 'local',
          isLocalCustom: false,
        );
      }
    }

    if (mounted) {
      setState(() {
        items = byId.values.toList();
        loading = false;
      });
    }
  }

  Future<void> _claimNewManualBuilding() async {
    final record = await Navigator.push<CustomBuildingRecord>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ManualBuildingPickerPage(initialCenter: widget.initialMapCenter),
      ),
    );
    if (record == null || !mounted) return;
    await CustomBuildingStore.save(record);
    widget.onChanged();
    if (widget.client == null) {
      await _load();
      return;
    }
    if (!mounted) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaimBuildingPage(
          client: widget.client!,
          pin: record.toPin(),
          defaultBuilding: widget.defaultBuilding,
          customRecord: record,
        ),
      ),
    );
    if (mounted) {
      widget.onChanged();
      await _load();
    }
  }

  Future<void> _openClaimForPin(BuildingPin pin, [CustomBuildingRecord? rec]) async {
    if (widget.client == null) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaimBuildingPage(
          client: widget.client!,
          pin: pin,
          defaultBuilding: widget.defaultBuilding,
          customRecord: rec,
        ),
      ),
    );
    if (mounted) {
      widget.onChanged();
      await _load();
    }
  }

  Future<void> _editBuilding(_ManagedBuildingItem item) async {
    final existing =
        item.customRecord ??
        CustomBuildingRecord(
          id: item.pin.id,
          name: item.pin.name,
          category: item.pin.category,
          address: item.pin.address,
          center: item.pin.center,
          alignmentJson: item.pin.footprintJson ?? const {},
        );
    final updated = await Navigator.push<CustomBuildingRecord>(
      context,
      MaterialPageRoute(
        builder: (_) => ManualBuildingPickerPage(
          initialCenter: item.pin.center,
          existing: existing,
        ),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => busy = true);
    try {
      await CustomBuildingStore.save(updated);
      if (signedInUser(widget.client) != null &&
          (item.status == 'approved' || item.status == 'pending')) {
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
      widget.onChanged();
      if (mounted) {
        setState(() => notice = 'Informasi ${updated.name} berhasil diperbarui.');
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await _load();
      }
    }
  }

  Future<void> _deleteOrCancel(_ManagedBuildingItem item) async {
    final isCloudCancel = item.status == 'pending' || item.status == 'rejected';
    final title = isCloudCancel
        ? 'Batalkan pengajuan klaim ${item.pin.name}?'
        : 'Hapus draf bangunan ${item.pin.name}?';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(
          isCloudCancel
              ? 'Pengajuan klaim dan draf awalnya akan dibatalkan.'
              : 'Data bangunan dan draf lokalnya di perangkat akan dihapus.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isCloudCancel ? 'Batalkan klaim' : 'Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      if (isCloudCancel && signedInUser(widget.client) != null) {
        try {
          await widget.client!
              .rpc<void>(
                'arahin_cancel_my_claim',
                params: {'target_building': item.pin.id},
              )
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      await CustomBuildingStore.delete(item.pin.id);
      await PlanDraftRepository.deleteAllForBuilding(
        client: widget.client,
        buildingId: item.pin.id,
      );
      widget.onChanged();
      if (mounted) {
        setState(() => notice = '${item.pin.name} telah dihapus dari daftar.');
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await _load();
      }
    }
  }

  Future<void> _openBuildingPlans(_ManagedBuildingItem item) async {
    final bundled = item.pin.id == towerId
        ? widget.defaultBuilding
        : widget.bundledBuildings[item.pin.id];
    final selected = await Navigator.push<OpenedFloor>(
      context,
      MaterialPageRoute(
        builder: (_) => BuildingPlans(
          pin: item.pin,
          client: widget.client,
          bundled: bundled,
          defaultBuilding: widget.defaultBuilding,
          owner: true,
          canPublish: item.status == 'approved',
          onBuildingChanged: widget.onChanged,
        ),
      ),
    );
    if (!mounted) return;
    widget.onChanged();
    if (selected != null) {
      widget.onOpenFloor(item.pin.id, selected);
    } else {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final claimedIds = {for (final i in items) i.pin.id};
    final otherPins = widget.catalogPins
        .where((pin) => !claimedIds.contains(pin.id))
        .toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
        children: [
          const CampusBanner(scene: CampusScene.manager, height: 118),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: p.terracotta),
            onPressed: busy ? null : _claimNewManualBuilding,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Klaim bangunan baru dari peta'),
          ),
          const SizedBox(height: 8),
          Text(
            'Daftarkan rumah, kost, ruko, atau gedung mana pun dengan menaruh pin dan memilih kotaknya pada peta.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (loading || busy) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
          if (notice != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.forestSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                notice!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.forest,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          ArahinSectionCard(
            title: 'Bangunan yang Anda klaim (${items.length})',
            children: [
              if (items.isEmpty && !loading)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Belum ada bangunan yang Anda klaim. Ketuk tombol di atas untuk memilih bangunan di peta.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: busy ? null : () => _openBuildingPlans(item),
                        borderRadius: BorderRadius.circular(14),
                        child: Row(
                          children: [
                            ArahinIconBadge(
                              icon: item.pin.category == 'house'
                                  ? Icons.home_rounded
                                  : Icons.apartment_rounded,
                              background: item.status == 'approved'
                                  ? p.forestSoft
                                  : p.terracottaSoft,
                              foreground: item.status == 'approved'
                                  ? p.forest
                                  : p.terracotta,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.pin.name,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      ArahinStatusPill(
                                        label: switch (item.status) {
                                          'approved' => 'Disetujui',
                                          'pending' => 'Menunggu tinjauan',
                                          'rejected' => 'Ditolak',
                                          _ => 'Draf lokal',
                                        },
                                        background: item.status == 'approved'
                                            ? p.forestSoft
                                            : p.terracottaSoft,
                                        foreground: item.status == 'approved'
                                            ? p.forest
                                            : p.terracotta,
                                      ),
                                      Text(
                                        buildingCategoryLabel(
                                          item.pin.category,
                                        ),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: p.mutedInk,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: busy
                                ? null
                                : () => _openBuildingPlans(item),
                            icon: const Icon(Icons.layers_outlined, size: 17),
                            label: const Text('Kelola lantai'),
                          ),
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _editBuilding(item),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('Edit info'),
                          ),
                          if (item.status == 'local' ||
                              item.status == 'rejected')
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => _openClaimForPin(
                                      item.pin,
                                      item.customRecord,
                                    ),
                              icon: const Icon(
                                Icons.verified_user_outlined,
                                size: 17,
                              ),
                              label: const Text('Ajukan klaim'),
                            ),
                          if (item.status != 'approved')
                            TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => _deleteOrCancel(item),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 17,
                                color: p.terracotta,
                              ),
                              label: Text(
                                item.status == 'pending'
                                    ? 'Batalkan'
                                    : 'Hapus',
                                style: TextStyle(color: p.terracotta),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (otherPins.isNotEmpty) ...[
            const SizedBox(height: 14),
            ArahinSectionCard(
              children: [
                ExpansionTile(
                  title: Text(
                    'Bangunan terdaftar lain (${otherPins.length})',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: const Text(
                    'Ketuk untuk melihat lantai atau mengajukan klaim',
                  ),
                  children: [
                    for (final pin in otherPins)
                      ListTile(
                        leading: ArahinIconBadge(
                          icon: Icons.apartment_rounded,
                          background: p.softSurface,
                          foreground: p.ink,
                          size: 36,
                          iconSize: 18,
                        ),
                        title: Text(pin.name),
                        subtitle: const Text('Ketuk untuk klaim atau lihat denah'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: busy ? null : () => _openClaimForPin(pin),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
