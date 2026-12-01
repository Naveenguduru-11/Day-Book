import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'data/app_controller.dart';
import 'ui/auth.dart';
import 'ui/shell.dart';
import 'ui/shared.dart';

void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const ProviderScope(child: DaybookApp())); }
class DaybookApp extends ConsumerStatefulWidget {
  const DaybookApp({super.key});
  @override ConsumerState<DaybookApp> createState() => _DaybookAppState();
}
class _DaybookAppState extends ConsumerState<DaybookApp> {
  @override void initState() { super.initState(); Future.microtask(() => ref.read(appProvider).initialize()); }
  @override Widget build(BuildContext context) {
    final app = ref.watch(appProvider);
    final mode = app.preferences['theme'];
    return MaterialApp(title: 'Daybook', debugShowCheckedModeBanner: false,
      theme: daybookTheme(Brightness.light), darkTheme: daybookTheme(Brightness.dark),
      themeMode: mode == 'dark' ? ThemeMode.dark : mode == 'light' ? ThemeMode.light : ThemeMode.system,
      home: !app.initialized ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : app.authenticated ? const AppShell() : const AuthScreen());
  }
}
