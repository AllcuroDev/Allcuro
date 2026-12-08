/// Central catalogue of route paths, so `app_router.dart` and the route
/// builders inside it never duplicate a path string by hand.
class AppRoutes {
  AppRoutes._();

  static const splash = '/';
  static const welcome = '/welcome';
  static const phoneAuth = '/phone-auth';
  static const roleSelect = '/role-select';
  static const engagementSelect = '/work-type';
  static const identityVerification = '/verify-identity';
  static const profile = '/profile';
  static const publicProfile = '/public-profile';

  /// Legal pages — same paths as the website and the customer app.
  static const privacy = '/privacy';
  static const terms = '/terms';
  static const deleteAccount = '/delete-account';

  static const nurseSignup = '/nurse/signup';
  static const nurseHome = '/nurse/home';
  static const nurseRequests = '/nurse/requests';
  static const nurseSchedule = '/nurse/schedule';
  static const nurseVisitPattern = '/nurse/visits/:id';
  static String nurseVisit(String id) => '/nurse/visits/$id';
  static const nurseAvailability = '/nurse/availability';
  static const nurseEarnings = '/nurse/earnings';
  static const nurseTraining = '/nurse/training';
  static const nurseRatings = '/nurse/ratings';
  static const nurseDocuments = '/nurse/documents';
  static const nurseReferral = '/nurse/referral';
  static const nurseSupport = '/nurse/support';
  static const nurseNotifications = '/nurse/notifications';

  static const clinicianSignup = '/clinician/signup';

  static const centreSignup = '/centre/signup';
  static const centreHome = '/centre/home';
  static const centreRequests = '/centre/requests';
  static const centreRooms = '/centre/rooms';
  static const centreListing = '/centre/listing';
  static const centreRevenue = '/centre/revenue';
  static const centreReviews = '/centre/reviews';
  static const centreCompliance = '/centre/compliance';
  static const bankAccount = '/bank-account';
  static const centreEquipment = '/centre/equipment';
  static const centreStaff = '/centre/staff';
  static const centrePromotions = '/centre/promotions';
  static const centreNotifications = '/centre/notifications';
}
