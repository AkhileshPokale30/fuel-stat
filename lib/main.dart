import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/environment.dart';
import 'core/config/supabase_config.dart';
import 'core/config/logger.dart';
import 'core/config/router.dart';
import 'core/theme/theme_extended.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize environment configuration
  try {
    await Environment.init();
    AppLogger.info('Environment initialized successfully');
  } catch (e) {
    AppLogger.error('Failed to initialize environment', e);
  }

  // Initialize Hive local cache
  // TODO: Initialize Hive in Phase 7

  try {
    await SupabaseBootstrap.initialize();
  } catch (_) {
    AppLogger.warning(
        'Supabase initialization unavailable. Check build configuration.');
  }

  // Set preferred device orientations
  // TODO: Implement orientation settings

  runApp(const ProviderScope(child: FuelPayApp()));
}

class FuelPayApp extends ConsumerWidget {
  const FuelPayApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Fuel Stat',
      debugShowCheckedModeBanner: false,
      theme: FuelPayTheme.lightTheme,
      themeMode: ThemeMode.light,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
