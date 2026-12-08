/// Optional build-time settings, passed like the Supabase keys:
///
///   flutter run --dart-define-from-file=supabase.json
///
/// (see `supabase.example.json`). Every one may be missing — demo builds work.
class AppConfig {
  AppConfig._();

  /// The Google Maps SDK key. Android reads it from the same define (or the
  /// `MAPS_API_KEY` gradle property) into the manifest; iOS reads it from
  /// `ios/Flutter/Maps.xcconfig`. Dart only checks that one was given — the
  /// native SDKs crash without a key, so the in-app map is hidden then and
  /// "Navigate" (Google Maps app / web) still works.
  static const _mapsKey = String.fromEnvironment('MAPS_API_KEY');

  static bool get mapsConfigured => _mapsKey.isNotEmpty;

  /// ALLCURO's operations desk, for "Can't make it?" and SOS. Empty = not set.
  static const supportPhone = String.fromEnvironment('ALLCURO_SUPPORT_PHONE');

  /// The 24x7 care desk to call from Support — [supportPhone] when set, else
  /// the same number the web portal uses (`nurse/data.ts` SOS_PHONE).
  static String get careDeskPhone => supportPhone.isNotEmpty ? supportPhone : '+918047189000';

  /// The public site (ALLCURO_SITE_URL), for links shared from the app.
  static const _siteUrl = String.fromEnvironment('ALLCURO_SITE_URL', defaultValue: 'https://allcuro.com');

  /// Partner sign-up link shared by "Refer a colleague" — the web portal's
  /// welcome page (`/partner/welcome`).
  static String get partnerSignupUrl => '${_siteUrl.replaceAll(RegExp(r'/+$'), '')}/partner/welcome';
}
