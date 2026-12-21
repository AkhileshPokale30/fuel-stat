import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../../core/config/supabase_config.dart';

/// Presentation identity independent of an authentication vendor's SDK.
class AuthUser {
  const AuthUser(
      {required this.uid,
      this.displayName,
      this.email,
      this.walkthroughCompleted = false});
  final String uid;
  final String? displayName, email;
  final bool walkthroughCompleted;

  factory AuthUser.fromSupabase(supabase.User user) => AuthUser(
      uid: user.id,
      displayName: (user.userMetadata?['full_name'] ??
          user.userMetadata?['name']) as String?,
      email: user.email,
      walkthroughCompleted:
          user.userMetadata?['fuelpay_walkthrough_completed'] == true);
}

class AuthRepository {
  const AuthRepository({supabase.GoTrueClient? auth}) : _authOverride = auth;
  final supabase.GoTrueClient? _authOverride;
  supabase.GoTrueClient get _auth =>
      _authOverride ?? SupabaseBootstrap.client.auth;

  Stream<AuthUser?> authStateChanges() => _auth.onAuthStateChange
      .map((event) => event.session == null
          ? null
          : AuthUser.fromSupabase(event.session!.user))
      .distinct((before, after) =>
          before?.uid == after?.uid &&
          before?.displayName == after?.displayName &&
          before?.email == after?.email &&
          before?.walkthroughCompleted == after?.walkthroughCompleted);

  /// Non-security preference stored on the account, not on this installation.
  /// Only an explicit Finish/Skip persists it; opening the tour does not.
  Future<void> completeWalkthrough({required String userId}) async {
    await supabaseAccessToken(_auth, expectedUserId: userId);
    final result = await _auth.updateUser(supabase.UserAttributes(
        data: const {'fuelpay_walkthrough_completed': true}));
    if (_auth.currentUser?.id != userId || result.user?.id != userId) {
      throw StateError('Authenticated session changed');
    }
  }

  /// Browser OAuth keeps Google login without Firebase or Android OAuth SHA
  /// registration. The SDK stores the PKCE verifier and exchanges the callback.
  /// This method returns when the browser launches, not when login succeeds.
  Future<void> signInWithGoogle() async {
    try {
      final launched = await _auth.signInWithOAuth(
          supabase.OAuthProvider.google,
          redirectTo: supabaseAuthRedirect,
          authScreenLaunchMode: supabase.LaunchMode.externalApplication);
      if (!launched) {
        throw const AuthException('Could not open Google sign-in. Try again.');
      }
    } on supabase.AuthException {
      throw const AuthException(
          'Google sign-in could not start. Check Supabase Google provider configuration.');
    }
  }

  Future<void> signOut() => _auth.signOut(scope: supabase.SignOutScope.local);
}

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}
