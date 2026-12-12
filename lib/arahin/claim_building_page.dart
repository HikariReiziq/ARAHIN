import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'campus.dart';
import 'catalog.dart';
import 'management.dart';
import 'manual_building_picker.dart';
import 'plan_drafts.dart';
import 'plan_editor.dart';
import 'plan_intro_sheet.dart';
import 'user_profile.dart';

/// Dedicated building claim screen (works for existing campus pins AND custom
/// manual houses/buildings outside campus). Requires:
///   1. Completed verification profile
///   2. Strong proof attachment (photo + proof type & note)
///   3. At least 1 initial indoor floor plan draft
class ClaimBuildingPage extends StatefulWidget {
  const ClaimBuildingPage({
    super.key,
    required this.client,
    required this.pin,
    required this.defaultBuilding,
    this.customRecord,
    this.initialDraft,
  });

  final SupabaseClient client;
  final BuildingPin pin;
  final CampusBuilding defaultBuilding;
  final CustomBuildingRecord? customRecord;
  final PlanDraftBundle? initialDraft;

  @override
  State<ClaimBuildingPage> createState() => _ClaimBuildingPageState();
}

class _ClaimBuildingPageState extends State<ClaimBuildingPage> {
  static const _proofTypes = <String>[
    'Bukti Kepemilikan Rumah / PBB / SHM',
    'Surat Tugas / SK Pengelola Gedung',
    'Foto Tampak Depan & Papan Nama',
    'Dokumen Pendukung Lainnya',
  ];

  final proofNoteCtrl = TextEditingController();
  late String proofType = widget.pin.category == 'house' ||
          widget.pin.category == 'boarding'
      ? _proofTypes.first
      : _proofTypes[1];

  UserVerificationProfile profile = const UserVerificationProfile();
  Uint8List? proofBytes;
  late PlanDraftBundle? pendingDraft = widget.initialDraft;
  List<Json> savedDrafts = const [];
  bool loadingProfile = true;
  bool busy = false;
  String? message;

  String? get userId => signedInUser(widget.client)?.id;

  BuildingFootprint? get initialFootprint {
    final recFp = widget.customRecord?.toFootprint();
    if (recFp != null) return recFp;
    if (widget.pin.footprintJson != null) {
      return BuildingFootprint.fromDocumentMeta({
        'alignment': widget.pin.footprintJson,
      });
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final uid = userId;
    if (uid != null) {
      profile = await UserProfileRepository.load(widget.client, uid);
    }
    final allDrafts = await PlanDraftRepository.listAllUserDrafts(widget.client);
    savedDrafts = allDrafts;
    if (pendingDraft == null) {
      final forThisBuilding = await PlanDraftRepository.listDraftsForBuilding(
        widget.client,
        widget.pin.id,
      );
      if (forThisBuilding.isNotEmpty) {
        final latest = forThisBuilding.last;
        final doc = latest['document'];
        if (doc is Json && doc['preview'] is String) {
          pendingDraft = PlanDraftBundle(
            floorNumber: latest['floor_number'] as int,
            name: (latest['name'] as String?) ?? 'Draf denah',
            document: doc,
          );
        }
      }
    }
    if (mounted) setState(() => loadingProfile = false);
  }

  @override
  void dispose() {
    proofNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _openProfileEditor() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ManagementPage(
          client: widget.client,
          buildingId: widget.pin.id,
          building: widget.defaultBuilding,
          profileOnly: true,
        ),
      ),
    );
    if (!mounted) return;
    final uid = userId;
    if (uid != null) {
      final refreshed = await UserProfileRepository.load(widget.client, uid);
      if (mounted) setState(() => profile = refreshed);
    }
  }

  Future<void> _pickProofImage(ImageSource source) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final selected = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        requestFullMetadata: false,
      );
      if (selected == null || !mounted) return;
      if (await selected.length() > 6 * 1024 * 1024) {
        setState(
          () => message = 'Ukuran foto terlalu besar. Pilih foto maksimal 6 MB.',
        );
        return;
      }
      final raw = await selected.readAsBytes();
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(raw),
        getTargetSize: (w, h) => w >= h
            ? ui.TargetImageSize(width: w.clamp(1, 1080))
            : ui.TargetImageSize(height: h.clamp(1, 1080)),
      );
      late Uint8List png;
      try {
        final frame = (await codec.getNextFrame()).image;
        try {
          final data = await frame.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw const FormatException();
          png = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        } finally {
          frame.dispose();
        }
      } finally {
        codec.dispose();
      }
      if (mounted) {
        setState(() {
          proofBytes = png;
          message = 'Foto bukti kepemilikan siap dilampirkan.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Foto bukti gagal dibaca. Pilih gambar lain.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _prepareInitialFloor() async {
    final existing = pendingDraft;
    var openRecommend = false;
    if (existing == null) {
      final action = await PlanIntroSheet.showIfNeeded(
        context,
        buildingName: widget.pin.name,
        footprint: initialFootprint,
      );
      if (!mounted || action == null) return;
      openRecommend = action == FloorIntroAction.templateOrAi;
    }
    final draft = await Navigator.push<PlanDraftBundle>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanEditor(
          client: widget.client,
          pin: widget.pin,
          row: existing == null
              ? null
              : {
                  'building_id': widget.pin.id,
                  'floor_number': existing.floorNumber,
                  'name': existing.name,
                  'document': existing.document,
                  'local_draft': true,
                },
          draftMode: true,
          canPublish: false,
          initialFootprint: initialFootprint,
          openRecommendOnStart: openRecommend,
        ),
      ),
    );
    if (draft != null && mounted) {
      await PlanDraftRepository.saveDraft(
        client: widget.client,
        buildingId: widget.pin.id,
        buildingName: widget.pin.name,
        floorNumber: draft.floorNumber,
        name: draft.name,
        document: draft.document,
      );
      final refreshed = await PlanDraftRepository.listAllUserDrafts(
        widget.client,
      );
      if (!mounted) return;
      setState(() {
        pendingDraft = draft;
        savedDrafts = refreshed;
        message =
            'Denah awal Lantai ${draft.floorNumber} (${draft.name}) tersimpan dan siap dilampirkan.';
      });
    }
  }

  Future<void> _pickExistingDraft() async {
    final refreshed = await PlanDraftRepository.listAllUserDrafts(
      widget.client,
    );
    if (!mounted) return;
    setState(() => savedDrafts = refreshed);
    if (refreshed.isEmpty) {
      setState(
        () => message =
            'Belum ada draf denah tersimpan. Buat denah pertama Anda lewat Studio.',
      );
      return;
    }
    final p = ArahinPalette.of(context);
    final chosen = await showModalBottomSheet<Json>(
      context: context,
      showDragHandle: true,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
          children: [
            Text(
              'Pilih dari draf denah tersimpan',
              style: Theme.of(ctx).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Langsung lampirkan denah yang sudah Anda buat tanpa perlu mengunduh atau mengunggah ulang file PNG.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final d in refreshed)
              Builder(
                builder: (_) {
                  final doc = d['document'];
                  final previewStr =
                      doc is Json && doc['preview'] is String
                          ? doc['preview'] as String
                          : null;
                  final bName = (d['building_name'] as String?)?.trim();
                  final isSameBuilding = d['building_id'] == widget.pin.id;
                  final isCloud = d['cloud_draft'] == true;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: previewStr != null
                            ? Image.memory(
                                base64Decode(previewStr),
                                width: 54,
                                height: 46,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 54,
                                  height: 46,
                                  color: p.forestSoft,
                                  child: Icon(
                                    Icons.layers_outlined,
                                    color: p.forest,
                                  ),
                                ),
                              )
                            : Container(
                                width: 54,
                                height: 46,
                                color: p.forestSoft,
                                child: Icon(
                                  Icons.layers_outlined,
                                  color: p.forest,
                                ),
                              ),
                      ),
                      title: Text(
                        (d['name'] as String?) ??
                            'Lantai ${d['floor_number']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${bName != null && bName.isNotEmpty ? "$bName · " : ""}Lantai ${d['floor_number']} · ${isCloud ? "Database" : "Perangkat"}${isSameBuilding ? " · Bangunan ini" : ""}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.check_circle_outline_rounded),
                      onTap: () => Navigator.pop(ctx, d),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final rawDoc = chosen['document'];
    if (rawDoc is! Json) return;
    final adaptedDoc = Map<String, dynamic>.from(rawDoc);
    // If reused from another building draft and current pin has a footprint box,
    // keep the current building's map alignment box so overlay matches this pin.
    if (chosen['building_id'] != widget.pin.id &&
        initialFootprint != null &&
        adaptedDoc['alignment'] == null) {
      adaptedDoc['alignment'] = initialFootprint!.toAlignmentJson();
    }
    final bundle = PlanDraftBundle(
      floorNumber: (chosen['floor_number'] as num?)?.toInt() ?? 1,
      name: (chosen['name'] as String?) ?? '${widget.pin.name} · Lantai 1',
      document: adaptedDoc,
    );
    await PlanDraftRepository.saveDraft(
      client: widget.client,
      buildingId: widget.pin.id,
      buildingName: widget.pin.name,
      floorNumber: bundle.floorNumber,
      name: bundle.name,
      document: bundle.document,
    );
    if (!mounted) return;
    setState(() {
      pendingDraft = bundle;
      message =
          'Draf "${bundle.name}" (Lantai ${bundle.floorNumber}) langsung dilampirkan ke klaim ini.';
    });
  }

  Future<void> _saveLocalOnly() async {
    final rec =
        widget.customRecord ??
        CustomBuildingRecord(
          id: widget.pin.id,
          name: widget.pin.name,
          category: widget.pin.category,
          address: widget.pin.address,
          center: widget.pin.center,
          alignmentJson:
              widget.pin.footprintJson ??
              initialFootprint?.toAlignmentJson() ??
              const {},
        );
    await CustomBuildingStore.save(rec);
    if (pendingDraft != null) {
      await PlanDraftRepository.saveDraft(
        client: widget.client,
        buildingId: rec.id,
        buildingName: rec.name,
        floorNumber: pendingDraft!.floorNumber,
        name: pendingDraft!.name,
        document: pendingDraft!.document,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${rec.name} disimpan di Kelola Gedung sebagai draf lokal.',
          ),
        ),
      );
      Navigator.pop(context, true);
    }
  }

  Future<void> _submitClaim() async {
    final uid = userId;
    if (uid == null) {
      setState(() => message = 'Masuk akun pengelola terlebih dahulu.');
      return;
    }
    if (!profile.isCompleteForClaim) {
      setState(
        () => message =
            'Lengkapi profil verifikasi terlebih dahulu (${profile.missingFields.join(", ")}).',
      );
      return;
    }
    if (proofBytes == null) {
      setState(
        () => message =
            'Unggah foto bukti kuat kepemilikan atau pengelolaan terlebih dahulu.',
      );
      return;
    }
    final draft = pendingDraft;
    if (draft == null) {
      setState(
        () => message =
            'Lampirkan minimal 1 lantai denah awal sebelum mengajukan klaim.',
      );
      return;
    }

    setState(() {
      busy = true;
      message = null;
    });
    try {
      // Save custom building locally first so user work is never lost.
      if (widget.customRecord != null) {
        await CustomBuildingStore.save(widget.customRecord!);
      }

      // Sync verification profile to cloud before submitting.
      await UserProfileRepository.save(widget.client, uid, profile);

      // Register building in public.buildings (with universal fields if supported).
      final fpJson =
          widget.customRecord?.alignmentJson ??
          widget.pin.footprintJson ??
          (draft.document['alignment'] as Json?);
      try {
        await widget.client.rpc<void>(
          'arahin_register_building_for_claim',
          params: {
            'target_id': widget.pin.id,
            'target_name': widget.pin.name,
            'target_lat': widget.pin.center.latitude,
            'target_lon': widget.pin.center.longitude,
            'target_category': widget.pin.category,
            'target_address': widget.pin.address,
            'target_footprint': fpJson,
          },
        );
      } catch (_) {
        try {
          await widget.client.rpc<void>(
            'arahin_register_building_for_claim',
            params: {
              'target_id': widget.pin.id,
              'target_name': widget.pin.name,
              'target_lat': widget.pin.center.latitude,
              'target_lon': widget.pin.center.longitude,
            },
          );
        } catch (_) {}
      }

      // Upload proof photo to private `claim-proofs` bucket.
      final proofPath = '$uid/${widget.pin.id}/proof.png';
      var proofUploaded = false;
      try {
        await widget.client.storage
            .from('claim-proofs')
            .uploadBinary(
              proofPath,
              proofBytes!,
              fileOptions: const FileOptions(
                upsert: true,
                contentType: 'image/png',
                cacheControl: '0',
              ),
            );
        proofUploaded = true;
      } catch (_) {
        proofUploaded = false;
      }

      // Submit via v2 proof RPC, falling back to v1 plan RPC if server is mid-upgrade.
      try {
        if (!proofUploaded) {
          throw const PostgrestException(
            message: 'Bucket bukti belum tersedia',
            code: 'PGRST202',
          );
        }
        await widget.client.rpc<void>(
          'arahin_submit_claim_with_proof',
          params: {
            'target_building': widget.pin.id,
            'target_floor': draft.floorNumber,
            'plan_name': draft.name,
            'plan_document': draft.document,
            'p_proof_type': proofType,
            'p_proof_note': proofNoteCtrl.text.trim(),
            'p_proof_storage_path': proofPath,
          },
        );
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202') {
          await widget.client.rpc<void>(
            'arahin_submit_claim_with_plan',
            params: {
              'target_building': widget.pin.id,
              'target_floor': draft.floorNumber,
              'plan_name': draft.name,
              'plan_document': draft.document,
            },
          );
        } else {
          rethrow;
        }
      }

      await PlanDraftRepository.deleteDraft(
        client: widget.client,
        buildingId: widget.pin.id,
        floorNumber: draft.floorNumber,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Klaim bangunan, bukti kuat, dan denah awal berhasil dikirim untuk ditinjau admin.',
            ),
          ),
        );
        Navigator.pop(context, true);
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          message = e.code == '23505'
              ? 'Anda sudah mengajukan klaim untuk bangunan ini.'
              : e.code == 'PGRST202'
              ? 'Layanan pengajuan klaim sedang diperbarui. Gunakan Simpan draf lokal agar denah Anda tetap aman.'
              : e.message.isNotEmpty
              ? e.message
              : 'Klaim gagal dikirim. Periksa koneksi lalu coba lagi.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Gagal mengirim klaim ke server. Anda dapat menyimpan sebagai draf lokal terlebih dahulu.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final canSubmit =
        !busy &&
        profile.isCompleteForClaim &&
        proofBytes != null &&
        pendingDraft != null;

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(title: const Text('Ajukan klaim bangunan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          ArahinSectionCard(
            padding: const EdgeInsets.all(14),
            children: [
              Row(
                children: [
                  ArahinIconBadge(
                    icon: widget.pin.category == 'house'
                        ? Icons.home_rounded
                        : Icons.apartment_rounded,
                    background: p.terracottaSoft,
                    foreground: p.terracotta,
                    size: 46,
                    iconSize: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.pin.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${buildingCategoryLabel(widget.pin.category)}${widget.pin.address.isEmpty ? "" : " · ${widget.pin.address}"}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          ArahinSectionCard(
            title: '1. Profil verifikasi pemilik (wajib)',
            padding: const EdgeInsets.all(14),
            children: [
              if (loadingProfile)
                const LinearProgressIndicator()
              else if (profile.isCompleteForClaim)
                Row(
                  children: [
                    Icon(Icons.check_circle_rounded, color: p.forest),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${profile.fullName} (${profile.ageYears() ?? "-"} tahun)',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: p.ink,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          Text(
                            'NIK ${profile.maskedKtp} · ${profile.phoneNumber}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : _openProfileEditor,
                      child: const Text('Ubah'),
                    ),
                  ],
                )
              else ...[
                Text(
                  'Lengkapi data berikut agar admin dapat memverifikasi kepemilikan Anda: ${profile.missingFields.join(", ")}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: busy ? null : _openProfileEditor,
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Lengkapi profil verifikasi'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          ArahinSectionCard(
            title: '2. Bukti kuat kepemilikan / pengelolaan (wajib)',
            padding: const EdgeInsets.all(14),
            children: [
              Text(
                'Pilih jenis dokumen atau foto yang membuktikan Anda berhak mengelola bangunan ini:',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in _proofTypes)
                    ChoiceChip(
                      label: Text(t),
                      selected: proofType == t,
                      onSelected: (_) => setState(() => proofType = t),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (proofBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.memory(
                    proofBytes!,
                    height: 160,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _pickProofImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: Text(
                        proofBytes == null ? 'Pilih foto bukti' : 'Ganti foto',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _pickProofImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Kamera'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: proofNoteCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan peran / kepemilikan',
                  hintText:
                      'Contoh: Pemilik rumah tinggal 2 lantai, atau staf pengelola gedung',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ArahinSectionCard(
            title: '3. Denah awal minimal 1 lantai (wajib)',
            padding: const EdgeInsets.all(14),
            children: [
              if (pendingDraft != null) ...[
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        base64Decode(pendingDraft!.document['preview'] as String),
                        width: 72,
                        height: 54,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 72,
                          height: 54,
                          color: p.forestSoft,
                          child: Icon(Icons.layers_outlined, color: p.forest),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pendingDraft!.name,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: p.ink,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          Text(
                            'Lantai ${pendingDraft!.floorNumber} · Siap dilampirkan',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              if (savedDrafts.isNotEmpty) ...[
                FilledButton.tonalIcon(
                  onPressed: busy ? null : _pickExistingDraft,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: Text(
                    'Pilih dari draf tersimpan (${savedDrafts.length})',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                onPressed: busy ? null : _prepareInitialFloor,
                icon: const Icon(Icons.architecture_rounded),
                label: Text(
                  pendingDraft == null
                      ? 'Buat denah baru di Studio'
                      : 'Edit denah ini di Studio',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 10),
          ],
          if (message != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.terracottaSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(message!, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            onPressed: canSubmit ? _submitClaim : null,
            icon: const Icon(Icons.send_rounded),
            label: const Text('Ajukan klaim ke admin'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : _saveLocalOnly,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Simpan sebagai draf lokal dahulu'),
          ),
        ],
      ),
    );
  }
}
