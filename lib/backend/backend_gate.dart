import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/auth/auth_providers.dart';
import 'backend_providers.dart';

/// Keeps loading/errors out of individual presentation widgets.
class BackendGate extends ConsumerWidget {
  const BackendGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(backendModeProvider) == BackendMode.demo) return child;
    return ref.watch(backendViewProvider).when(
          skipLoadingOnRefresh: false,
          data: (_) => child,
          loading: () => const Scaffold(
              body: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Fuel Stat'),
            SizedBox(height: 16),
            CircularProgressIndicator(),
          ]))),
          error: (_, __) => Scaffold(
              body: Center(
                  child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Fuel Stat'),
              const SizedBox(height: 16),
              const Text(
                  'We could not load your fuel account. Check your connection and try again.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: () => retryBackend(ref),
                  child: const Text('TRY AGAIN')),
              TextButton(
                  onPressed: () async {
                    try {
                      await ref.read(authRepositoryProvider).signOut();
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Could not sign out. Please try again.')));
                      }
                    }
                  },
                  child: const Text('SIGN OUT')),
            ]),
          ))),
        );
  }
}
