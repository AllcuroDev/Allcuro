// What is live on the website. A feature that is off keeps its pages in the
// code; every link to it lands on a "Coming soon" page instead. The app has
// the same switches in allcuro/lib/core/config/app_features.dart.
export const features = {
  /** Medicine ordering — off until the pharmacy licence is in place. */
  medicines: false,
  /** Care centre admissions — off until centres are onboarded. */
  centres: false,
}
