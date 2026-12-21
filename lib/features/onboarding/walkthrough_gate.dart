import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../backend/backend_providers.dart';
import '../auth/auth_providers.dart';
import 'walkthrough_page.dart';

class WalkthroughGate extends ConsumerWidget {
  const WalkthroughGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(backendModeProvider) == BackendMode.demo) return child;
    final user = ref.watch(authStateProvider).valueOrNull;
    if (user == null || user.walkthroughCompleted) return child;
    return WalkthroughPage(
        key: ValueKey(user.uid), userId: user.uid, child: child);
  }
}
