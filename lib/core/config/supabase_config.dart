import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseAuthRedirect = 'fule.stat://auth-callback';

bool isSupabaseAuthCallback(Uri uri) =>
    uri.scheme == 'fule.stat' &&
    uri.host == 'auth-callback' &&
    uri.path.isEmpty &&
    uri.userInfo.isEmpty &&
    !uri.hasPort &&
    uri.fragment.isEmpty &&
    ((uri.queryParameters['code']?.isNotEmpty ?? false) ||
        uri.queryParameters.containsKey('error'));

class SupabaseConfig {
  const SupabaseConfig({required this.url, required this.publishableKey});
  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
      url: String.fromEnvironment('SUPABASE_URL'),
      publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'));
  final String url, publishableKey;
  bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;
  void validate() {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !publishableKey.startsWith('sb_publishable_')) {
      throw StateError('Safe Supabase build-time configuration is required');
    }
  }
}

/// Supabase's SDK owns persistence/refresh. Bind requests to one identity and
/// reject old in-flight wallet intents after a sign-out or account switch.
Future<String?> supabaseAccessToken(GoTrueClient auth,
    {String? expectedUserId}) async {
  final identity = auth.currentSession?.user.id;
  if (expectedUserId != null && identity != expectedUserId) {
    throw StateError('Authenticated session changed');
  }
  if (identity == null) return null;
  var session = auth.currentSession!;
  if (session.isExpired) {
    session = (await auth.refreshSession()).session ??
        (throw StateError('Sign in again'));
  }
  if (expectedUserId != null &&
      auth.currentSession?.user.id != expectedUserId) {
    throw StateError('Authenticated session changed');
  }
  return auth.currentSession?.user.id == identity && session.user.id == identity
      ? session.accessToken
      : null;
}

class SupabaseBootstrap {
  static SupabaseClient? _client;
  static bool get isInitialized => _client != null;
  static SupabaseClient get client =>
      _client ??
      (throw StateError(
          'Supabase build configuration has not been initialized'));
  static Future<void> initialize() async {
    if (_client != null) return;
    final config = SupabaseConfig.fromEnvironment();
    if (!config.isConfigured) {
      return; // Debug widget/demo tests may run without hosted configuration.
    }
    config.validate();
    await Supabase.initialize(
        url: config.url,
        publishableKey: config.publishableKey,
        debug: false,
        authOptions: const FlutterAuthClientOptions(
            authFlowType: AuthFlowType.pkce,
            persistSession: true,
            autoRefreshToken: true,
            detectSessionInUriPredicate: isSupabaseAuthCallback));
    _client = Supabase.instance.client;
  }

  /// Bind token acquisition to one identity. An old wallet intent must never
  /// execute as a newly signed-in user while awaiting the SDK token callback.
  static SupabaseClient clientForUser(String userId) {
    client; // Initialization/configuration must have succeeded first.
    final config = SupabaseConfig.fromEnvironment();
    return SupabaseClient(config.url, config.publishableKey,
        accessToken: () =>
            supabaseAccessToken(client.auth, expectedUserId: userId),
        authOptions: const AuthClientOptions(autoRefreshToken: false));
  }
}
