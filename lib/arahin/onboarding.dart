import 'package:material_ui/material_ui.dart';

import 'brand.dart';

enum OnboardingStage { welcome, chooseRole, roleSummary }

class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({
    super.key,
    required this.initialStage,
    required this.canManage,
    required this.signedIn,
    required this.onFinish,
    this.initialManager = false,
    this.allowRoleChange = true,
  });

  final OnboardingStage initialStage;
  final bool canManage;
  final bool signedIn;
  final bool initialManager;
  final bool allowRoleChange;
  final Future<void> Function(bool manager) onFinish;

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  late OnboardingStage stage = widget.initialStage;
  late bool selectedManager = widget.initialManager;
  bool busy = false;

  @override
  void didUpdateWidget(OnboardingFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialStage != widget.initialStage ||
        oldWidget.initialManager != widget.initialManager) {
      stage = widget.initialStage;
      selectedManager = widget.initialManager;
    }
  }

  int get stepIndex => switch (stage) {
    OnboardingStage.welcome => 0,
    OnboardingStage.chooseRole => 1,
    OnboardingStage.roleSummary => 2,
  };

  Future<void> complete(bool manager) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.onFinish(manager);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final showBack =
        stage == OnboardingStage.chooseRole ||
        (stage == OnboardingStage.roleSummary && widget.allowRoleChange);
    return Scaffold(
      backgroundColor: p.warmPaper,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Row(
                    children: [
                      if (showBack)
                        IconButton.filledTonal(
                          style: IconButton.styleFrom(
                            backgroundColor: p.cardSurface,
                            foregroundColor: p.ink,
                          ),
                          tooltip: 'Kembali',
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  stage = stage == OnboardingStage.roleSummary
                                      ? OnboardingStage.chooseRole
                                      : OnboardingStage.welcome;
                                }),
                        )
                      else
                        const SizedBox(width: 48, height: 48),
                      Expanded(
                        child: Center(
                          child: _StepIndicator(current: stepIndex, total: 3),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: switch (stage) {
                      OnboardingStage.welcome => _WelcomeStep(
                        key: const ValueKey('welcome'),
                        onNext: () =>
                            setState(() => stage = OnboardingStage.chooseRole),
                      ),
                      OnboardingStage.chooseRole => _ChooseRoleStep(
                        key: const ValueKey('chooseRole'),
                        canManage: widget.canManage,
                        onSelect: (manager) => setState(() {
                          selectedManager = manager;
                          stage = OnboardingStage.roleSummary;
                        }),
                      ),
                      OnboardingStage.roleSummary => _RoleSummaryStep(
                        key: ValueKey('summary-$selectedManager'),
                        manager: selectedManager,
                        signedIn: widget.signedIn,
                        busy: busy,
                        onStart: () => complete(selectedManager),
                      ),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.current, required this.total});

  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: i == current ? 26 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == current ? p.forest : p.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
      ],
    );
  }
}

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({super.key, required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CampusBanner(scene: CampusScene.welcome, height: 210),
                const SizedBox(height: 22),
                Row(
                  children: [
                    ArahinStatusPill(
                      label: 'ARAHIN Kampus',
                      background: p.forestSoft,
                      foreground: p.forest,
                      icon: Icons.explore_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('Selamat datang di ARAHIN', style: text.headlineLarge),
                const SizedBox(height: 10),
                Text(
                  'Peta kampus dan penunjuk ruang indoor dalam satu tempat. Lihat gedung sekitar, buka denah per lantai, dan temukan ruang tujuan tanpa bingung.',
                  style: text.bodyLarge?.copyWith(color: p.mutedInk),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      ArahinIconBadge(
                        icon: Icons.map_outlined,
                        background: p.terracottaSoft,
                        foreground: p.terracotta,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Navigasi luar dan dalam gedung',
                              style: text.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Denah menyatu di peta saat dekat gedung dan tetap tersedia saat sinyal lemah.',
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
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
          child: FilledButton(
            onPressed: onNext,
            child: const Text('Lanjut pilih mode'),
          ),
        ),
      ],
    );
  }
}

class _ChooseRoleStep extends StatelessWidget {
  const _ChooseRoleStep({
    super.key,
    required this.canManage,
    required this.onSelect,
  });

  final bool canManage;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CampusBanner(scene: CampusScene.roles, height: 152),
          const SizedBox(height: 18),
          Text('Pilih cara menggunakan ARAHIN', style: text.headlineLarge),
          const SizedBox(height: 8),
          Text(
            'Tentukan peranmu untuk menyesuaikan peta dan menu. Kamu bisa berganti peran kapan saja di Pengaturan.',
            style: text.bodyLarge?.copyWith(color: p.mutedInk),
          ),
          const SizedBox(height: 18),
          _RoleOptionCard(
            title: 'Pengunjung',
            subtitle:
                'Jelajahi peta kampus, lihat denah indoor tiap lantai, dan cari kelas atau fasilitas.',
            tag: 'Tanpa login',
            icon: Icons.explore_outlined,
            accentBg: p.forestSoft,
            accentFg: p.forest,
            onTap: () => onSelect(false),
          ),
          if (canManage) ...[
            const SizedBox(height: 12),
            _RoleOptionCard(
              title: 'Pengelola Gedung',
              subtitle:
                  'Ajukan klaim gedung beserta denah awal, rancang lantai di studio, dan atur radius peta.',
              tag: 'Perlu akun',
              icon: Icons.apartment_rounded,
              accentBg: p.terracottaSoft,
              accentFg: p.terracotta,
              onTap: () => onSelect(true),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoleOptionCard extends StatelessWidget {
  const _RoleOptionCard({
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.icon,
    required this.accentBg,
    required this.accentFg,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String tag;
  final IconData icon;
  final Color accentBg;
  final Color accentFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    return Material(
      color: p.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: p.border, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ArahinIconBadge(
                icon: icon,
                background: accentBg,
                foreground: accentFg,
                size: 46,
                iconSize: 23,
                radius: 14,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(title, style: text.titleLarge)),
                        ArahinStatusPill(
                          label: tag,
                          background: accentBg,
                          foreground: accentFg,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(subtitle, style: text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Icon(Icons.chevron_right_rounded, color: p.mutedInk),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleSummaryStep extends StatelessWidget {
  const _RoleSummaryStep({
    super.key,
    required this.manager,
    required this.signedIn,
    required this.busy,
    required this.onStart,
  });

  final bool manager;
  final bool signedIn;
  final bool busy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final text = Theme.of(context).textTheme;
    final items = manager
        ? [
            (
              Icons.verified_outlined,
              'Klaim gedung beserta denah awal',
              'Pilih pin gedung dan lampirkan minimal satu lantai denah saat mengajukan klaim.',
            ),
            (
              Icons.architecture_rounded,
              'Studio denah dan perapi AI',
              'Susun denah dari 10 kategori simbol atau unggah gambar agar distandarisasi AI.',
            ),
            (
              Icons.radar_rounded,
              'Atur posisi peta dan radius indoor',
              'Tentukan tiga sudut hamparan denah serta jarak radius tampil otomatis bagi pengunjung.',
            ),
          ]
        : [
            (
              Icons.layers_outlined,
              'Denah menyatu saat dekat gedung',
              'Saat di luar radius hanya tampil pin gedung yang bisa diketuk langsung untuk melihat denah.',
            ),
            (
              Icons.search_rounded,
              'Cari kelas, lift, dan fasilitas',
              'Cocokkan papan pintu ruangan lalu tandai posisimu dengan tombol Saya di ruang ini.',
            ),
            (
              Icons.offline_pin_outlined,
              'Tetap bisa dipakai secara manual',
              'Denah bawaan Tower 2 ITS dan katalog tersimpan tetap dapat dibuka walau sinyal lemah.',
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CampusBanner(
                  scene: manager ? CampusScene.manager : CampusScene.welcome,
                  height: 162,
                ),
                const SizedBox(height: 18),
                Text(
                  manager ? 'Ruang kerja pengelola' : 'Jelajahi kampus',
                  style: text.headlineLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  manager
                      ? 'Yang bisa kamu lakukan setelah masuk sebagai pengelola gedung:'
                      : 'Yang bisa kamu lakukan sebagai pengunjung di ARAHIN:',
                  style: text.bodyLarge?.copyWith(color: p.mutedInk),
                ),
                const SizedBox(height: 14),
                ArahinSectionCard(
                  children: [
                    for (final item in items)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ArahinIconBadge(
                              icon: item.$1,
                              background: manager
                                  ? p.terracottaSoft
                                  : p.forestSoft,
                              foreground: manager ? p.terracotta : p.forest,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.$2, style: text.titleMedium),
                                  const SizedBox(height: 2),
                                  Text(item.$3, style: text.bodySmall),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
          child: FilledButton.icon(
            style: manager
                ? FilledButton.styleFrom(backgroundColor: p.terracotta)
                : null,
            onPressed: busy ? null : onStart,
            icon: Icon(
              manager
                  ? (signedIn ? Icons.apartment_rounded : Icons.login_rounded)
                  : Icons.map_outlined,
            ),
            label: Text(
              manager
                  ? (signedIn
                        ? 'Lanjut ke ruang pengelola'
                        : 'Masuk sebagai pengelola')
                  : 'Lanjut ke peta sekitar',
            ),
          ),
        ),
      ],
    );
  }
}
