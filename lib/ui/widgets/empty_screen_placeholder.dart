import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_tabs.dart';
import '../../core/theme/app_theme.dart';

/// Shared minimal placeholder view for Stage 1 empty screens.
class EmptyScreenPlaceholder extends StatelessWidget {
  const EmptyScreenPlaceholder({
    super.key,
    required this.tab,
    required this.subtitle,
    this.footer,
  });

  final AppTab tab;
  final String subtitle;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      bottom: false,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassPill(
                borderRadius: 28,
                padding: const EdgeInsets.all(20),
                child: Icon(
                  tab.activeIcon,
                  size: 40,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                tab.title,
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (footer != null) ...[
                const SizedBox(height: 24),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
