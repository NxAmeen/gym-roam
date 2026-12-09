/// Build-time settings, passed with --dart-define. No keys are stored in the repo.
///
/// Example (Android emulator reaching a Supabase stack on the host machine):
///   flutter run \
///     --dart-define=SUPABASE_URL=http://10.0.2.2:54321 \
///     --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
/// The publishable key is the PUBLISHABLE_KEY value from `supabase status`.
class AppConfig {
  const AppConfig._();

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
