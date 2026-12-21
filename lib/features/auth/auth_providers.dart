import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/supabase_config.dart';
import 'auth_repository.dart';

/// Never compiled as an available entry point in profile/release builds.
const demoEntryEnabled = kDebugMode;
final demoSessionProvider = StateProvider<bool>((ref) => false);

final authInitializationProvider = FutureProvider<bool>((ref) async {
  await SupabaseBootstrap.initialize();
  return SupabaseBootstrap.isInitialized;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return const AuthRepository();
});

final authStateProvider = StreamProvider<AuthUser?>((ref) async* {
  if (!await ref.watch(authInitializationProvider.future)) {
    yield null;
    return;
  }
  yield* ref.watch(authRepositoryProvider).authStateChanges();
});
