import 'arahin/app.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'ui/navigation/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  SupabaseClient? client;
  if (url.isNotEmpty && key.isNotEmpty) {
    await Supabase.initialize(url: url, publishableKey: key);
    client = Supabase.instance.client;
  }
  runApp(ArahinApp(client: client));
}

/// Root application widget for NavBuilding.
class NavBuildingApp extends StatelessWidget {
  const NavBuildingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NavBuilding',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: const AppShell(),
    );
  }
}
