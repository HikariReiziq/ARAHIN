import 'package:material_ui/material_ui.dart';

enum CampusScene { welcome, roles, manager, sensors, login, register, settings }

@immutable
class ArahinPalette extends ThemeExtension<ArahinPalette> {
  const ArahinPalette({
    required this.warmPaper,
    required this.cardSurface,
    required this.softSurface,
    required this.border,
    required this.forest,
    required this.forestSoft,
    required this.terracotta,
    required this.terracottaSoft,
    required this.ink,
    required this.mutedInk,
    required this.gpsBlue,
    required this.gpsBlueSoft,
  });

  static const light = ArahinPalette(
    warmPaper: Color(0xffFAF6F0),
    cardSurface: Color(0xffFFFFFF),
    softSurface: Color(0xffF2ECE2),
    border: Color(0xffE5DFD5),
    forest: Color(0xff185640),
    forestSoft: Color(0xffE4F2EB),
    terracotta: Color(0xffAE3E15),
    terracottaSoft: Color(0xffFEF2EB),
    ink: Color(0xff132A22),
    mutedInk: Color(0xff4E635B),
    gpsBlue: Color(0xff1E60A8),
    gpsBlueSoft: Color(0xffE8F1FA),
  );

  final Color warmPaper;
  final Color cardSurface;
  final Color softSurface;
  final Color border;
  final Color forest;
  final Color forestSoft;
  final Color terracotta;
  final Color terracottaSoft;
  final Color ink;
  final Color mutedInk;
  final Color gpsBlue;
  final Color gpsBlueSoft;

  static ArahinPalette of(BuildContext context) =>
      Theme.of(context).extension<ArahinPalette>() ?? light;

  @override
  ArahinPalette copyWith({
    Color? warmPaper,
    Color? cardSurface,
    Color? softSurface,
    Color? border,
    Color? forest,
    Color? forestSoft,
    Color? terracotta,
    Color? terracottaSoft,
    Color? ink,
    Color? mutedInk,
    Color? gpsBlue,
    Color? gpsBlueSoft,
  }) => ArahinPalette(
    warmPaper: warmPaper ?? this.warmPaper,
    cardSurface: cardSurface ?? this.cardSurface,
    softSurface: softSurface ?? this.softSurface,
    border: border ?? this.border,
    forest: forest ?? this.forest,
    forestSoft: forestSoft ?? this.forestSoft,
    terracotta: terracotta ?? this.terracotta,
    terracottaSoft: terracottaSoft ?? this.terracottaSoft,
    ink: ink ?? this.ink,
    mutedInk: mutedInk ?? this.mutedInk,
    gpsBlue: gpsBlue ?? this.gpsBlue,
    gpsBlueSoft: gpsBlueSoft ?? this.gpsBlueSoft,
  );

  @override
  ArahinPalette lerp(ThemeExtension<ArahinPalette>? other, double t) {
    if (other is! ArahinPalette) return this;
    return ArahinPalette(
      warmPaper: Color.lerp(warmPaper, other.warmPaper, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      softSurface: Color.lerp(softSurface, other.softSurface, t)!,
      border: Color.lerp(border, other.border, t)!,
      forest: Color.lerp(forest, other.forest, t)!,
      forestSoft: Color.lerp(forestSoft, other.forestSoft, t)!,
      terracotta: Color.lerp(terracotta, other.terracotta, t)!,
      terracottaSoft: Color.lerp(terracottaSoft, other.terracottaSoft, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      mutedInk: Color.lerp(mutedInk, other.mutedInk, t)!,
      gpsBlue: Color.lerp(gpsBlue, other.gpsBlue, t)!,
      gpsBlueSoft: Color.lerp(gpsBlueSoft, other.gpsBlueSoft, t)!,
    );
  }
}

class CampusBanner extends StatelessWidget {
  const CampusBanner({
    super.key,
    required this.scene,
    this.height,
    this.borderRadius = 22,
  });

  final CampusScene scene;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final targetHeight =
          height ?? (constraints.maxWidth / 2.25).clamp(124.0, 260.0);
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Image.asset(
          'assets/arahin/banner-${scene.name}.webp',
          width: double.infinity,
          height: targetHeight,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => Image.asset(
            'assets/arahin/banner-welcome.webp',
            width: double.infinity,
            height: targetHeight,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
        ),
      );
    },
  );
}

class ArahinIconBadge extends StatelessWidget {
  const ArahinIconBadge({
    super.key,
    required this.icon,
    this.background,
    this.foreground,
    this.size = 40,
    this.iconSize = 20,
    this.radius = 12,
  });

  final IconData icon;
  final Color? background;
  final Color? foreground;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? p.forestSoft,
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: foreground ?? p.forest),
    );
  }
}

class ArahinStatusPill extends StatelessWidget {
  const ArahinStatusPill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Google Maps-inspired vertical stadium capsule floor switcher (GSM 2.0).
/// Ordered top-to-bottom from highest floor to lowest floor with >= 48 dp touch
/// targets and active Forest Green circle highlight.
class ArahinFloorPillSwitcher extends StatelessWidget {
  const ArahinFloorPillSwitcher({
    super.key,
    required this.floors,
    required this.activeFloor,
    required this.onSelected,
  });

  final List<int> floors;
  final int activeFloor;
  final ValueChanged<int> onSelected;

  static String floorBadgeLabel(int number) {
    if (number == 0) return 'G';
    if (number < 0) return 'B${number.abs()}';
    return '$number';
  }

  @override
  Widget build(BuildContext context) {
    if (floors.length <= 1) return const SizedBox.shrink();
    final p = ArahinPalette.of(context);
    final descending = [...floors]..sort((a, b) => b.compareTo(a));
    return Semantics(
      container: true,
      label: 'Pemilih lantai gedung',
      child: Material(
        color: p.cardSurface.withValues(alpha: 0.96),
        elevation: 3,
        shadowColor: const Color(0x24000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: p.border, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 244, minWidth: 48),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final n in descending)
                  Semantics(
                    button: true,
                    selected: n == activeFloor,
                    label: 'Lantai $n',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => onSelected(n),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            width: 38,
                            height: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: n == activeFloor
                                  ? p.forest
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              floorBadgeLabel(n),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: n == activeFloor
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: n == activeFloor ? Colors.white : p.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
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

class ArahinSectionCard extends StatelessWidget {
  const ArahinSectionCard({
    super.key,
    this.title,
    required this.children,
    this.padding = EdgeInsets.zero,
  });

  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = ArahinPalette.of(context);
    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        spaced.add(
          Divider(height: 1, thickness: 1, indent: 68, color: p.border),
        );
      }
      spaced.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(
              title!,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: p.mutedInk,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        Material(
          color: p.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: spaced,
            ),
          ),
        ),
      ],
    );
  }
}

ThemeData arahinTheme() {
  const p = ArahinPalette.light;
  final colors = ColorScheme.fromSeed(seedColor: p.forest).copyWith(
    primary: p.forest,
    onPrimary: Colors.white,
    primaryContainer: p.forestSoft,
    onPrimaryContainer: p.ink,
    secondary: p.terracotta,
    onSecondary: Colors.white,
    secondaryContainer: p.terracottaSoft,
    onSecondaryContainer: p.ink,
    tertiary: p.terracotta,
    onTertiary: Colors.white,
    tertiaryContainer: p.terracottaSoft,
    onTertiaryContainer: p.ink,
    surface: p.warmPaper,
    onSurface: p.ink,
    onSurfaceVariant: p.mutedInk,
    surfaceContainerLowest: p.cardSurface,
    surfaceContainerLow: p.softSurface,
    outline: const Color(0xffC8C1B4),
    outlineVariant: p.border,
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: p.border),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    extensions: const [p],
    scaffoldBackgroundColor: p.warmPaper,
    fontFamily: 'Roboto',
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        fontSize: 27,
        fontWeight: FontWeight.w800,
        height: 1.18,
        letterSpacing: -0.4,
        color: p.ink,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        height: 1.24,
        letterSpacing: -0.2,
        color: p.ink,
      ),
      headlineSmall: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        height: 1.28,
        color: p.ink,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: p.ink,
      ),
      titleMedium: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        color: p.ink,
      ),
      titleSmall: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: p.mutedInk,
      ),
      bodyLarge: TextStyle(fontSize: 15, height: 1.45, color: p.ink),
      bodyMedium: TextStyle(fontSize: 14, height: 1.42, color: p.ink),
      bodySmall: TextStyle(fontSize: 12.5, height: 1.38, color: p.mutedInk),
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: p.warmPaper,
      foregroundColor: p.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: p.ink,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.cardSurface,
      indicatorColor: p.forestSoft,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final active = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? p.forest : p.mutedInk,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final active = states.contains(WidgetState.selected);
        return IconThemeData(color: active ? p.forest : p.mutedInk, size: 22);
      }),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.forest : p.border,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: p.cardSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: p.forest, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.forest,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 50),
        shape: buttonShape,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.forest,
        minimumSize: const Size(64, 50),
        side: BorderSide(color: p.border, width: 1.3),
        shape: buttonShape,
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.forest,
        minimumSize: const Size(48, 46),
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.cardSurface,
      selectedColor: p.forestSoft,
      side: BorderSide(color: p.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: TextStyle(
        color: p.ink,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: p.cardSurface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.border),
      ),
    ),
    dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.ink,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
