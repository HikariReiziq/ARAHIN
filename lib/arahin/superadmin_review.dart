import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'building_footprint.dart';
import 'profile_photo.dart';
import 'user_profile.dart';

/// Superadmin claim review list. Gated strictly by `arahin_is_superadmin()` on
/// the server and presents applicant avatars, verification profile summary,
/// strong proof inspection, and initial floor plan previews.
class ClaimReviewPage extends StatefulWidget {
  const ClaimReviewPage({super.key, required this.client});
  final SupabaseClient client;
  @override
  State<ClaimReviewPage> createState() => _ClaimReviewPageState();
}

class _ClaimReviewPageState extends State<ClaimReviewPage> {
  late Future<List<dynamic>> list = load();
  bool busy = false;

  Future<List<dynamic>> load() =>
      widget.client.rpc<List<dynamic>>('arahin_pending_claims');

  void _reload() {
    setState(() {
      list = load();
    });
  }

  Future<void> openDetail(Map claim) async {
    final decided = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ClaimReviewDetailPage(client: widget.client, summary: claim),
      ),
    );
    if (decided == true && mounted) {
      _reload();
    }
  }

  Future<void> previewDraft(Map claim) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final rows = await widget.client.rpc<List<dynamic>>(
        'arahin_claim_draft',
        params: {
          'target_building': claim['building_id'],
          'applicant': claim['applicant_id'],
        },
      );
      if (!mounted) return;
      if (rows.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pengajuan ini tidak melampirkan draf denah awal.'),
          ),
        );
        return;
      }
      final draft = rows.first as Map;
      final doc = draft['document'] as Map?;
      final previewB64 = doc?['preview'] as String?;
      final align = doc?['alignment'] as Map?;
      final radius = (align?['radiusM'] as num?)?.round();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            '${draft['name'] ?? 'Denah awal'} · Lantai ${draft['floor_number']}',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (previewB64 != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      base64Decode(previewB64),
                      errorBuilder: (_, _, _) =>
                          const Text('Gambar pratinjau tidak dapat ditampilkan.'),
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Radius peta indoor: ${radius ?? 25} m · ${(doc?['elements'] as List?)?.length ?? 0} elemen',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pratinjau denah awal gagal dimuat.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Map claim, bool approve) async {
    if (busy) return;
    final verb = approve ? 'Setujui' : 'Tolak';
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$verb klaim ${claim['building_name']}?'),
        content: Text('${claim['applicant_email']}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(verb),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => busy = true);
    try {
      await widget.client.rpc(
        'arahin_review_claim',
        params: {
          'target_building': claim['building_id'],
          'applicant': claim['applicant_id'],
          'decision': approve ? 'approved' : 'rejected',
        },
      );
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.code == '23505'
                  ? 'Gedung ini sudah memiliki pengelola disetujui.'
                  : 'Keputusan gagal disimpan. Periksa status terbaru.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Keputusan gagal disimpan. Periksa status terbaru.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          list = load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(
        title: const Text('Tinjau klaim gedung'),
        actions: [
          IconButton(
            onPressed: busy ? null : _reload,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Perbarui',
          ),
        ],
      ),
      body: FutureBuilder<List<dynamic>>(
        future: list,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Daftar klaim gagal dimuat. Periksa akses dan koneksi.',
              ),
            );
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return const Center(
              child: Text('Belum ada klaim untuk ditinjau.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final row = rows[i] as Map;
              final time = DateTime.parse(row['created_at'] as String).toLocal();
              final hasDraft = row['has_draft'] == true;
              final hasProof = row['has_proof'] == true;
              final draftFloor = row['draft_floor_number'];
              final draftName = row['draft_plan_name'] as String?;
              final applicantId = row['applicant_id'] as String?;
              final applicantName = row['applicant_name'] as String?;
              final applicantEmail = row['applicant_email'] as String? ?? '';
              return Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: busy ? null : () => openDetail(row),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ArahinUserAvatar(
                              client: widget.client,
                              userId: applicantId,
                              radius: 22,
                              backgroundColor: p.terracottaSoft,
                              foregroundColor: p.terracotta,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row['building_name'] as String,
                                    style: Theme.of(context).textTheme.titleMedium,
                                  ),
                                  if (applicantName != null &&
                                      applicantName.isNotEmpty &&
                                      applicantName != applicantEmail)
                                    Text(
                                      applicantName,
                                      style: Theme.of(context).textTheme.bodyMedium
                                          ?.copyWith(fontWeight: FontWeight.w600),
                                    ),
                                  Text(applicantEmail),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: p.mutedInk),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${MaterialLocalizations.of(context).formatMediumDate(time)} · ${TimeOfDay.fromDateTime(time).format(context)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ArahinStatusPill(
                              label: hasProof ? 'Bukti kuat terlampir' : 'Cek profil & bukti',
                              background: hasProof ? p.forestSoft : p.terracottaSoft,
                              foreground: hasProof ? p.forest : p.terracotta,
                              icon: Icons.verified_user_outlined,
                            ),
                            if (hasDraft)
                              ArahinStatusPill(
                                label: 'Denah L$draftFloor',
                                background: p.forestSoft,
                                foreground: p.forest,
                                icon: Icons.layers_outlined,
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: busy ? null : () => openDetail(row),
                              icon: const Icon(Icons.badge_outlined, size: 18),
                              label: const Text('Lihat profil & bukti'),
                            ),
                            if (hasDraft)
                              OutlinedButton.icon(
                                onPressed: busy ? null : () => previewDraft(row),
                                icon: const Icon(Icons.layers_outlined, size: 18),
                                label: Text(
                                  'Pratinjau denah awal · L$draftFloor${draftName == null ? '' : ' ($draftName)'}',
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: busy ? null : () => decide(row, false),
                              child: const Text('Tolak'),
                            ),
                            FilledButton(
                              onPressed: busy ? null : () => decide(row, true),
                              child: const Text('Setujui'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Full applicant dossier inspected by Superadmin before approving/rejecting:
/// applicant photo, full verification profile (address, phone, NIK, social,
/// birth place/date & age), zoomable strong proof image, map box, and draft plan.
class ClaimReviewDetailPage extends StatefulWidget {
  const ClaimReviewDetailPage({
    super.key,
    required this.client,
    required this.summary,
  });

  final SupabaseClient client;
  final Map summary;

  @override
  State<ClaimReviewDetailPage> createState() => _ClaimReviewDetailPageState();
}

class _ClaimReviewDetailPageState extends State<ClaimReviewDetailPage> {
  Map<String, dynamic>? detail;
  Uint8List? proofImage;
  bool loading = true;
  bool busy = false;
  bool showFullKtp = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final res = await widget.client.rpc<dynamic>(
        'arahin_claim_review_detail',
        params: {
          'target_building': widget.summary['building_id'],
          'applicant': widget.summary['applicant_id'],
        },
      );
      if (res is Map) {
        detail = Map<String, dynamic>.from(res);
      }
      final proofPath = detail?['proof_storage_path'] as String?;
      if (proofPath != null && proofPath.trim().isNotEmpty) {
        try {
          final bytes = await widget.client.storage
              .from('claim-proofs')
              .download(proofPath.trim());
          if (ProfileAvatarCache.looksLikeImage(bytes)) {
            proofImage = bytes;
          }
        } catch (_) {}
      }
    } catch (_) {
      error =
          'Sebagian detail verifikasi belum tersedia di server. Menampilkan ringkasan pengajuan.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _decide(bool approve) async {
    if (busy) return;
    final verb = approve ? 'Setujui' : 'Tolak';
    final name =
        (detail?['building_name'] ?? widget.summary['building_name']) as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$verb klaim $name?'),
        content: Text(
          approve
              ? 'Pemohon akan mendapat hak penuh mengelola dan menerbitkan denah bangunan ini.'
              : 'Pengajuan klaim ini akan ditolak.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(verb),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.client.rpc(
        'arahin_review_claim',
        params: {
          'target_building': widget.summary['building_id'],
          'applicant': widget.summary['applicant_id'],
          'decision': approve ? 'approved' : 'rejected',
        },
      );
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.code == '23505'
                  ? 'Gedung ini sudah memiliki pengelola disetujui.'
                  : 'Keputusan gagal disimpan.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Keputusan gagal disimpan.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _zoomImage(Uint8List bytes, String title) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: Text(title)),
          body: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5,
            child: Center(child: Image.memory(bytes)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final applicantId =
        (detail?['applicant_id'] ?? widget.summary['applicant_id']) as String?;
    final applicantEmail =
        (detail?['applicant_email'] ?? widget.summary['applicant_email'])
            as String? ??
        '';
    final buildingName =
        (detail?['building_name'] ?? widget.summary['building_name'])
            as String? ??
        '';
    final category =
        (detail?['building_category'] ?? widget.summary['building_category'])
            as String? ??
        'campus';
    final address = (detail?['building_address'] as String? ?? '').trim();
    final lat = (detail?['latitude'] as num?)?.toDouble();
    final lon = (detail?['longitude'] as num?)?.toDouble();
    final profileMap = detail?['profile'] as Map?;
    final profile = profileMap == null
        ? null
        : UserVerificationProfile.fromJson(
            Map<String, dynamic>.from(profileMap),
          );
    final proofType =
        (detail?['proof_type'] ?? widget.summary['proof_type']) as String? ??
        '';
    final proofNote = (detail?['proof_note'] as String? ?? '').trim();
    final draft = detail?['draft'] as Map?;
    final draftDoc = draft?['document'] as Map?;
    final draftPreview = draftDoc?['preview'] as String?;
    final fpJson = detail?['footprint_json'] as Map?;
    final fp = fpJson == null
        ? null
        : BuildingFootprint.fromDocumentMeta({'alignment': fpJson});

    return Scaffold(
      backgroundColor: p.warmPaper,
      appBar: AppBar(title: const Text('Detail verifikasi klaim')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                if (error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.terracottaSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(error!, style: Theme.of(context).textTheme.bodySmall),
                  ),
                  const SizedBox(height: 12),
                ],
                ArahinSectionCard(
                  title: 'Identitas pemohon',
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        ArahinUserAvatar(
                          client: widget.client,
                          userId: applicantId,
                          radius: 32,
                          backgroundColor: p.terracottaSoft,
                          foregroundColor: p.terracotta,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile?.fullName.isNotEmpty == true
                                    ? profile!.fullName
                                    : applicantEmail,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                applicantEmail,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (profile == null)
                      const Text(
                        'Pemohon belum mengisi profil verifikasi lengkap.',
                      )
                    else ...[
                      _InfoRow('Alamat rumah', profile.homeAddress),
                      _InfoRow('Nomor HP', profile.phoneNumber),
                      Row(
                        children: [
                          Expanded(
                            child: _InfoRow(
                              'Nomor KTP (NIK)',
                              showFullKtp
                                  ? profile.ktpNumber
                                  : profile.maskedKtp,
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => showFullKtp = !showFullKtp),
                            child: Text(showFullKtp ? 'Samar' : 'Lihat'),
                          ),
                        ],
                      ),
                      _InfoRow('Media sosial', profile.socialMedia),
                      _InfoRow(
                        'Tempat, tanggal lahir',
                        '${profile.birthPlace}${profile.formattedBirthDate == null ? "" : ", ${profile.formattedBirthDate}"}',
                      ),
                      _InfoRow(
                        'Umur',
                        profile.ageYears() == null
                            ? '-'
                            : '${profile.ageYears()} tahun',
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                ArahinSectionCard(
                  title: 'Bukti kuat kepemilikan',
                  padding: const EdgeInsets.all(14),
                  children: [
                    _InfoRow(
                      'Jenis bukti',
                      proofType.isEmpty ? 'Belum dicantumkan' : proofType,
                    ),
                    if (proofNote.isNotEmpty) _InfoRow('Keterangan', proofNote),
                    const SizedBox(height: 8),
                    if (proofImage != null)
                      GestureDetector(
                        onTap: () => _zoomImage(proofImage!, 'Bukti kepemilikan'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.memory(
                                proofImage!,
                                height: 200,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Ketuk gambar untuk memperbesar',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      )
                    else
                      Text(
                        'Lampiran foto bukti belum tersedia.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                ArahinSectionCard(
                  title: 'Bangunan & lokasi peta',
                  padding: const EdgeInsets.all(14),
                  children: [
                    _InfoRow('Nama bangunan', buildingName),
                    _InfoRow('Kategori', buildingCategoryLabel(category)),
                    if (address.isNotEmpty) _InfoRow('Alamat singkat', address),
                    if (lat != null && lon != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 170,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: FlutterMap(
                            options: MapOptions(
                              initialCenter: LatLng(lat, lon),
                              initialZoom: 18.5,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.none,
                              ),
                            ),
                            children: [
                              TileLayer(
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'id.arahin.campus',
                                maxNativeZoom: 19,
                              ),
                              if (fp != null)
                                PolygonLayer(
                                  polygons: [
                                    Polygon(
                                      points: [
                                        fp.topLeft,
                                        fp.topRight,
                                        fp.bottomRight,
                                        fp.bottomLeft,
                                      ],
                                      color: const Color(0x33AE3E15),
                                      borderColor: p.terracotta,
                                      borderStrokeWidth: 2,
                                    ),
                                  ],
                                ),
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: LatLng(lat, lon),
                                    width: 34,
                                    height: 34,
                                    child: Icon(
                                      Icons.location_on_rounded,
                                      color: p.terracotta,
                                      size: 32,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (draft != null) ...[
                  const SizedBox(height: 14),
                  ArahinSectionCard(
                    title: 'Denah awal terlampir',
                    padding: const EdgeInsets.all(14),
                    children: [
                      _InfoRow(
                        'Lantai',
                        'Lantai ${draft['floor_number']} (${draft['name'] ?? ''})',
                      ),
                      if (draftPreview != null) ...[
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () => _zoomImage(
                            base64Decode(draftPreview),
                            'Denah awal Lantai ${draft['floor_number']}',
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.memory(
                              base64Decode(draftPreview),
                              height: 180,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Text(
                                'Pratinjau denah tidak dapat ditampilkan.',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: p.cardSurface,
            border: Border(top: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => _decide(false),
                  child: const Text('Tolak'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: busy ? null : () => _decide(true),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Setujui klaim'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            value.trim().isEmpty ? '-' : value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: p.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String buildingCategoryLabel(String category) => switch (category) {
  'house' => 'Rumah Tinggal',
  'boarding' => 'Kost / Hunian',
  'campus' => 'Gedung Kampus',
  'office' => 'Kantor / Ruko',
  _ => 'Fasilitas Umum',
};
