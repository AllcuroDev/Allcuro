/// Feature switches for what ships in this build.
class AppFeatures {
  AppFeatures._();

  /// Medicine ordering (catalog, cart, prescription upload). Off until the
  /// pharmacy licence is in place — the website also shows "Coming soon".
  /// The screens stay in the code; flip this to bring them back.
  static const bool medicines = false;

  /// Care centre admissions (list, centre page, booking). Off until centres
  /// are onboarded — the website also shows "Coming soon". The screens stay
  /// in the code; flip this to bring them back.
  static const bool centres = false;
}
