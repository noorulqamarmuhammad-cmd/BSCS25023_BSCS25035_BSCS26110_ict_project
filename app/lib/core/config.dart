/// Values come from `--dart-define-from-file=env.json` (never hard-coded).
/// Only the public ANON key belongs in the app. Never ship the service_role key.
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
