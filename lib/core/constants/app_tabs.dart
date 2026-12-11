import 'package:material_ui/material_ui.dart';

/// Top-level navigation destinations for NavBuilding (PRD section 7).
enum AppTab {
  map(
    label: 'Peta',
    title: 'Peta',
    icon: Icons.map_outlined,
    activeIcon: Icons.map,
  ),
  finder(
    label: 'Finder',
    title: 'Finder',
    icon: Icons.near_me_outlined,
    activeIcon: Icons.near_me,
  ),
  scan(
    label: 'Scan',
    title: 'Scan',
    icon: Icons.qr_code_scanner_outlined,
    activeIcon: Icons.qr_code_scanner,
  ),
  assistant(
    label: 'Asisten',
    title: 'Asisten',
    icon: Icons.chat_bubble_outline,
    activeIcon: Icons.chat_bubble,
  ),
  debug(
    label: 'Debug',
    title: 'Debug & Kalibrasi',
    icon: Icons.tune_outlined,
    activeIcon: Icons.tune,
  );

  const AppTab({
    required this.label,
    required this.title,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final String title;
  final IconData icon;
  final IconData activeIcon;
}
