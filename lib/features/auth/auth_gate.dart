import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme_extended.dart';
import '../../core/widgets/fuel_stat_logo.dart';
import 'auth_providers.dart';
import 'login_page.dart';
import '../../backend/backend_gate.dart';
import '../onboarding/walkthrough_gate.dart';

class AuthGate extends ConsumerWidget {
  final Widget child;

  const AuthGate({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (demoEntryEnabled && ref.watch(demoSessionProvider)) return child;
    final authState = ref.watch(authStateProvider);

    return authState.when(
      loading: () => const _AuthLoadingScreen(),
      error: (error, stackTrace) => LoginPage(
        authError:
            'Sign-in could not complete. Please try Google sign-in again.',
      ),
      data: (user) {
        if (user == null) {
          return const LoginPage();
        }

        return BackendGate(child: WalkthroughGate(child: child));
      },
    );
  }
}

class _AuthLoadingScreen extends StatelessWidget {
  const _AuthLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: FuelPayTheme.pageBackground,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FuelStatLogo(width: 200, height: 128),
          SizedBox(height: 16),
          CircularProgressIndicator(color: FuelPayTheme.accent),
        ]),
      ),
    );
  }
}
