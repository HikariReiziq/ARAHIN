import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../ai/gemini_key_storage.dart';
import 'brand.dart';
import 'management.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.client,
    required this.managerMode,
    required this.autoOpen,
    required this.onToggleAuto,
    required this.onSwitchMode,
    required this.onOpenAccount,
    required this.onOpenSensors,
    this.onOpenStudio,
    this.keyStorage = const FlutterSecureGeminiKeyStorage(),
  });

  final SupabaseClient? client;
  final bool managerMode;
  final bool autoOpen;
  final ValueChanged<bool> onToggleAuto;
  final VoidCallback onSwitchMode;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenSensors;
  final VoidCallback? onOpenStudio;
  final GeminiKeyStorage keyStorage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool? hasLocalAiKey;
  bool isSuperadmin = false;
  String? checkedUserId;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (signedInUser(widget.client)?.id != checkedUserId ||
        oldWidget.managerMode != widget.managerMode) {
      _loadStatus();
    }
  }

  Future<void> _loadStatus() async {
    final user = signedInUser(widget.client);
    checkedUserId = user?.id;
    try {
      final key = await widget.keyStorage.readKey();
      if (mounted) {
        setState(() => hasLocalAiKey = key != null && key.isNotEmpty);
      }
    } catch (_) {
      if (mounted) setState(() => hasLocalAiKey = false);
    }
    if (user == null || widget.client == null) {
      if (mounted) setState(() => isSuperadmin = false);
      return;
    }
    try {
      final admin = await widget.client!.rpc<bool>('arahin_is_superadmin');
      if (mounted) setState(() => isSuperadmin = admin);
    } catch (_) {
      if (mounted) setState(() => isSuperadmin = false);
    }
  }

  Future<void> _openAiKeySheet() async {
    final controller = TextEditingController();
    final p = ArahinPalette.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: p.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'AI Perapi Denah (Gemini)',
              style: Theme.of(ctx).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'ARAHIN memakai Edge Function Supabase secara utama. Kamu juga dapat menyimpan API key Gemini cadangan di penyimpanan terenkripsi perangkat ini untuk uji lokal.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Gemini API Key cadangan',
                hintText: 'Tempel key Google AI Studio baru',
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () async {
                final v = controller.text.trim();
                if (v.isEmpty) return;
                await widget.keyStorage.writeKey(v);
                if (ctx.mounted) Navigator.pop(ctx, 'saved');
              },
              child: const Text('Simpan terenkripsi di perangkat'),
            ),
            if (hasLocalAiKey == true) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  await widget.keyStorage.deleteKey();
                  if (ctx.mounted) Navigator.pop(ctx, 'deleted');
                },
                child: const Text('Hapus key perangkat'),
              ),
            ],
          ],
        ),
      ),
    );
    controller.dispose();
    if (!mounted || action == null) return;
    await _loadStatus();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          action == 'saved'
              ? 'API key cadangan disimpan aman di perangkat.'
              : 'API key perangkat dihapus.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    final user = signedInUser(widget.client);
    final email = user?.email;
    final roleLabel = isSuperadmin
        ? 'Superadmin'
        : widget.managerMode
        ? 'Pengelola Gedung'
        : 'Pengunjung';

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
      children: [
        if (widget.client != null) ...[
          Material(
            color: p.cardSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: p.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onOpenAccount,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 27,
                      backgroundColor: widget.managerMode
                          ? p.terracottaSoft
                          : p.forestSoft,
                      child: Icon(
                        user == null
                            ? Icons.person_outline_rounded
                            : Icons.verified_user_outlined,
                        color: widget.managerMode ? p.terracotta : p.forest,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            email ?? 'Mode tamu ARAHIN',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              ArahinStatusPill(
                                label: roleLabel,
                                background: widget.managerMode || isSuperadmin
                                    ? p.terracottaSoft
                                    : p.forestSoft,
                                foreground: widget.managerMode || isSuperadmin
                                    ? p.terracotta
                                    : p.forest,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  user == null
                                      ? 'Masuk atau daftar'
                                      : 'Kelola akun & foto',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: p.mutedInk),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _QuickActionCard(
                  icon: widget.managerMode
                      ? Icons.explore_outlined
                      : Icons.apartment_rounded,
                  title: widget.managerMode
                      ? 'Kembali ke mode pengunjung'
                      : 'Mode pemilik gedung',
                  accentBg: widget.managerMode
                      ? p.forestSoft
                      : p.terracottaSoft,
                  accentFg: widget.managerMode ? p.forest : p.terracotta,
                  onTap: widget.onSwitchMode,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: isSuperadmin
                    ? _QuickActionCard(
                        icon: Icons.fact_check_outlined,
                        title: 'Tinjau klaim gedung',
                        accentBg: p.terracottaSoft,
                        accentFg: p.terracotta,
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ClaimReviewPage(client: widget.client!),
                            ),
                          );
                          if (mounted) _loadStatus();
                        },
                      )
                    : widget.managerMode && widget.onOpenStudio != null
                    ? _QuickActionCard(
                        icon: Icons.architecture_rounded,
                        title: 'Studio denah',
                        accentBg: p.forestSoft,
                        accentFg: p.forest,
                        onTap: widget.onOpenStudio!,
                      )
                    : _QuickActionCard(
                        icon: Icons.sensors_rounded,
                        title: 'Cek sensor',
                        accentBg: p.gpsBlueSoft,
                        accentFg: p.gpsBlue,
                        onTap: widget.onOpenSensors,
                      ),
              ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        ArahinSectionCard(
          title: 'Navigasi dan peta',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  ArahinIconBadge(
                    icon: Icons.layers_outlined,
                    background: p.forestSoft,
                    foreground: p.forest,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Buka denah saat dekat gedung',
                          style: text.titleMedium,
                        ),
                        Text(
                          'Tampilkan denah otomatis saat masuk radius',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: widget.autoOpen,
                    onChanged: widget.onToggleAuto,
                  ),
                ],
              ),
            ),
            if (widget.client != null)
              _SettingsRow(
                icon: Icons.account_circle_outlined,
                title: 'Akun dan klaim gedung',
                subtitle: email ?? 'Masuk, daftar, atau kelola klaim',
                onTap: widget.onOpenAccount,
              ),
          ],
        ),
        const SizedBox(height: 18),
        ArahinSectionCard(
          title: 'Perangkat dan izin',
          children: [
            _SettingsRow(
              icon: Icons.sensors_rounded,
              iconBg: p.gpsBlueSoft,
              iconFg: p.gpsBlue,
              title: 'Cek sensor',
              subtitle: 'Pantau akurasi GPS, arah kompas, dan langkah',
              onTap: widget.onOpenSensors,
            ),
            _SettingsRow(
              icon: Icons.location_on_outlined,
              title: 'Izin lokasi aplikasi',
              subtitle: 'Atur izin lokasi presisi untuk ARAHIN',
              onTap: Geolocator.openAppSettings,
            ),
            _SettingsRow(
              icon: Icons.gps_fixed_rounded,
              title: 'Layanan lokasi perangkat',
              subtitle: 'Nyalakan atau periksa GPS sistem Android',
              onTap: Geolocator.openLocationSettings,
            ),
          ],
        ),
        if (widget.client != null && widget.managerMode) ...[
          const SizedBox(height: 18),
          ArahinSectionCard(
            title: 'Studio dan perapi AI',
            children: [
              _SettingsRow(
                icon: Icons.auto_fix_high_rounded,
                iconBg: p.terracottaSoft,
                iconFg: p.terracotta,
                title: 'AI Perapi Denah (Gemini)',
                subtitle: hasLocalAiKey == true
                    ? 'Edge Function utama + key cadangan perangkat tersimpan'
                    : 'Edge Function utama · ketuk untuk atur key cadangan lokal',
                onTap: _openAiKeySheet,
              ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        const CampusBanner(scene: CampusScene.settings, height: 110),
      ],
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.accentBg,
    required this.accentFg,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final Color accentBg;
  final Color accentFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Material(
      color: p.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              ArahinIconBadge(
                icon: icon,
                background: accentBg,
                foreground: accentFg,
                size: 36,
                iconSize: 19,
                radius: 11,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconBg,
    this.iconFg,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? iconBg;
  final Color? iconFg;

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
              background: iconBg ?? p.forestSoft,
              foreground: iconFg ?? p.forest,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: p.mutedInk),
          ],
        ),
      ),
    );
  }
}
