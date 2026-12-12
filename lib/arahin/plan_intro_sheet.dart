import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'brand.dart';
import 'building_footprint.dart';

enum FloorIntroAction { templateOrAi, manualCanvas }

/// Honest pre-floorplan guide shown when adding a new floor.
/// Explains clearly that the user can draw manually or use house/building
/// templates, and MUST confirm North orientation and align the plan manually
/// onto the map footprint before saving a draft or publishing.
class PlanIntroSheet extends StatefulWidget {
  const PlanIntroSheet({
    super.key,
    required this.buildingName,
    this.footprint,
  });

  final String buildingName;
  final BuildingFootprint? footprint;

  static const _skipPrefKey = 'arahin.skip_floor_intro.v1';

  static Future<FloorIntroAction?> showIfNeeded(
    BuildContext context, {
    required String buildingName,
    BuildingFootprint? footprint,
    bool force = false,
  }) async {
    if (!force) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(_skipPrefKey) == true) {
          return FloorIntroAction.manualCanvas;
        }
      } catch (_) {}
    }
    if (!context.mounted) return null;
    return showModalBottomSheet<FloorIntroAction>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: ArahinPalette.of(context).cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => PlanIntroSheet(
        buildingName: buildingName,
        footprint: footprint,
      ),
    );
  }

  @override
  State<PlanIntroSheet> createState() => _PlanIntroSheetState();
}

class _PlanIntroSheetState extends State<PlanIntroSheet> {
  bool dontShowAgain = false;

  Future<void> _choose(FloorIntroAction action) async {
    if (dontShowAgain) {
      try {
        await (await SharedPreferences.getInstance()).setBool(
          PlanIntroSheet._skipPrefKey,
          true,
        );
      } catch (_) {}
    }
    if (mounted) Navigator.pop(context, action);
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final fp = widget.footprint;
    final sizeInfo = fp == null
        ? 'Ukuran kotak bangunan bisa Anda sesuaikan langsung di peta.'
        : 'Kotak bangunan aktif: ${fp.widthM.round()} m x ${fp.lengthM.round()} m.';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.warmPaper,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  ArahinIconBadge(
                    icon: Icons.layers_outlined,
                    background: p.forestSoft,
                    foreground: p.forest,
                    size: 46,
                    iconSize: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tambah lantai · ${widget.buildingName}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sizeInfo,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Alur menyusun denah yang akurat',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            const _IntroStep(
              num: '1',
              title: 'Gambar manual atau mulai dari template',
              body:
                  'Tersedia template rumah tinggal, rumah bertingkat, kost, serta gedung kampus dan kantor, atau unggah foto denah untuk dirapikan.',
            ),
            const SizedBox(height: 8),
            const _IntroStep(
              num: '2',
              title: 'Wajib tentukan arah Utara sebelum simpan',
              body:
                  'Arah Utara denah menentukan ketepatan panah belok kiri dan kanan saat pengguna memakai fitur arahkan di dalam ruangan.',
            ),
            const SizedBox(height: 8),
            const _IntroStep(
              num: '3',
              title: 'Timpa & sesuaikan manual di kotak peta asli',
              body:
                  'Hasil denah tidak dipasang otomatis tanpa pemeriksaan. Anda bebas menggeser, memutar, dan menepatkan sudut denah di atas kotak bangunan peta.',
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: dontShowAgain,
              onChanged: (v) => setState(() => dontShowAgain = v ?? false),
              title: Text(
                'Jangan tampilkan panduan ini lagi',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: () => _choose(FloorIntroAction.templateOrAi),
              icon: const Icon(Icons.dashboard_customize_outlined),
              label: const Text('Mulai dari Template / Rekomendasi AI'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _choose(FloorIntroAction.manualCanvas),
              icon: const Icon(Icons.draw_outlined),
              label: const Text('Gambar Manual di Kanvas'),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroStep extends StatelessWidget {
  const _IntroStep({
    required this.num,
    required this.title,
    required this.body,
  });

  final String num;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: p.forestSoft,
          child: Text(
            num,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: p.forest,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 1),
              Text(body, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
