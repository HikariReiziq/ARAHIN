import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'management.dart';
import 'profile_photo.dart';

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
    this.onOpenBuildings,
  });

  final SupabaseClient? client;
  final bool managerMode;
  final bool autoOpen;
  final ValueChanged<bool> onToggleAuto;
  final VoidCallback onSwitchMode;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenSensors;
  final VoidCallback? onOpenBuildings;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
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
    if (user == null || widget.client == null) {
      if (mounted) setState(() => isSuperadmin = false);
      return;
    }
    try {
      final admin = await widget.client!
          .rpc<bool>('arahin_is_superadmin')
          .timeout(const Duration(seconds: 4));
      if (mounted) setState(() => isSuperadmin = admin);
    } catch (_) {
      if (mounted) setState(() => isSuperadmin = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    final user = sessionUserOfflineTolerant(widget.client);
    final offlineSession = user != null && signedInUser(widget.client) == null;
    final email = user?.email;
    final roleLabel = isSuperadmin
        ? 'Superadmin'
        : widget.managerMode
        ? 'Pengelola Bangunan'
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
                    ArahinUserAvatar(
                      client: widget.client,
                      userId: user?.id,
                      radius: 27,
                      backgroundColor: widget.managerMode
                          ? p.terracottaSoft
                          : p.forestSoft,
                      foregroundColor: widget.managerMode
                          ? p.terracotta
                          : p.forest,
                      fallbackIcon: user == null
                          ? Icons.person_outline_rounded
                          : Icons.verified_user_outlined,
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
                                      : offlineSession
                                      ? 'Sesi offline · sinkron saat online'
                                      : 'Profil & verifikasi',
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
                child: widget.managerMode && widget.onOpenBuildings != null
                    ? _QuickActionCard(
                        icon: Icons.domain_rounded,
                        title: 'Kelola gedung',
                        accentBg: p.forestSoft,
                        accentFg: p.forest,
                        onTap: widget.onOpenBuildings!,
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
          if (isSuperadmin) ...[
            const SizedBox(height: 14),
            ArahinSectionCard(
              title: 'Panel Superadmin',
              children: [
                _SettingsRow(
                  icon: Icons.fact_check_outlined,
                  iconBg: p.terracottaSoft,
                  iconFg: p.terracotta,
                  title: 'Tinjau klaim & profil pemohon',
                  subtitle:
                      'Lihat identitas pemohon, foto profil, bukti kepemilikan, dan denah awal',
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
                ),
              ],
            ),
          ],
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
                          'Buka denah saat dekat bangunan',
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
                icon: Icons.badge_outlined,
                title: 'Profil akun & verifikasi',
                subtitle: email ?? 'Masuk, daftar, atau lengkapi data akun',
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
            title: 'Layanan denah pintar',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    ArahinIconBadge(
                      icon: Icons.architecture_rounded,
                      background: p.forestSoft,
                      foreground: p.forest,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Perapi & rekomendasi denah aktif',
                            style: text.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Rekomendasi tata letak rumah maupun gedung berjalan otomatis dari layanan ARAHIN.',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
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
