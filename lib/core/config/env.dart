/// Build-time configuration, read from `--dart-define-from-file=env/<name>.json`
/// (spec 3.2). Android Studio run configurations in `.run/` pass the right file.
///
/// Only values that are safe inside a published app live here: the Supabase
/// *publishable* key is protected by Row Level Security. Secret keys never
/// appear in the app.
class Env {
  Env._();

  /// `dev`, `prod` or `demo`.
  static const String name = String.fromEnvironment('ENV_NAME', defaultValue: 'demo');

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// FCM topic prefix: `dev_` in development so test messages never reach
  /// production phones (spec 3.1 / 9.2).
  static const String fcmTopicPrefix = String.fromEnvironment('FCM_TOPIC_PREFIX');

  static const String privacyUrl = String.fromEnvironment(
    'PRIVACY_URL',
    defaultValue:
        'https://redwan-hossain-hridoy.github.io/diu-pulse-legal/privacy-policy.html',
  );
  static const String termsUrl = String.fromEnvironment(
    'TERMS_URL',
    defaultValue:
        'https://redwan-hossain-hridoy.github.io/diu-pulse-legal/terms-and-conditions.html',
  );
  static const String supportEmail =
      String.fromEnvironment('SUPPORT_EMAIL', defaultValue: 'hossain78.cse@gmail.com');

  /// True when a Supabase project is configured for this build.
  static bool get hasBackend =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  static bool get isProd => name == 'prod';
}
