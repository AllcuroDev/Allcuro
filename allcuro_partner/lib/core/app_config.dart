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
}
