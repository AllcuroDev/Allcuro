import '../../../core/provider_role.dart';
import '../../../core/verification_status.dart';
import '../../identity/data/verified_identity.dart';
import 'auth_service.dart';

/// Signed-in state: whether there's a session at all, which
/// [ProviderRole] (if any) that account has picked, and how far each
/// role's sign-up wizard has gotten. `app_router.dart` redirects between
/// welcome / phone-auth / role-select / sign-up / the right shell based on
/// this. Both verification statuses are carried regardless of the active
/// role — cheap to load together, and it means switching roles never
/// requires a second round-trip to find out where that role's onboarding
/// left off.
class AuthSession {
  final bool isLoggedIn;
  final ProviderRole? role;
  final NurseVerificationStatus nurseVerificationStatus;

  /// Doctor / physiotherapist onboarding — same lifecycle as a nurse's.
  final NurseVerificationStatus clinicianVerificationStatus;
  final CentreVerificationStatus centreVerificationStatus;

  /// Aadhaar + registration proved at sign-up, per visit-based role. Null
  /// until that role has been through the identity verification step.
  final VerifiedIdentity? nurseIdentity;
  final VerifiedIdentity? clinicianIdentity;

  /// Doctor or physiotherapist, for the clinician role.
  final ClinicianProfession? clinicianProfession;

  /// Freelance / full-time, per visit-based role. Picked after the role and
  /// before KYC; null until then.
  final PartnerEngagement? nurseEngagement;
  final PartnerEngagement? clinicianEngagement;

  /// The centre's name from its sign-up (or `public.partners`). Null until
  /// the centre wizard has been submitted.
  final String? centreName;

  /// When ALLCURO scheduled the centre's site visit — null until an admin
  /// has actually set one.
  final DateTime? centreSiteVisitAt;

  /// `partners.admin_note` for the active role — why ALLCURO requested
  /// changes or suspended the profile. Empty when there is none.
  final String adminNote;

  const AuthSession({
    required this.isLoggedIn,
    this.role,
    this.nurseVerificationStatus = NurseVerificationStatus.incomplete,
    this.clinicianVerificationStatus = NurseVerificationStatus.incomplete,
    this.centreVerificationStatus = CentreVerificationStatus.incomplete,
    this.nurseIdentity,
    this.clinicianIdentity,
    this.clinicianProfession,
    this.nurseEngagement,
    this.clinicianEngagement,
    this.centreName,
    this.centreSiteVisitAt,
    this.adminNote = '',
  });

  static const initial = AuthSession(isLoggedIn: false);

  /// Status for whichever visit-based role (nurse or clinician) is active —
  /// what the shared nurse dashboard and profile screens should read.
  NurseVerificationStatus get practitionerVerificationStatus =>
      role == ProviderRole.clinician ? clinicianVerificationStatus : nurseVerificationStatus;

  /// "Nurse", "Doctor", "Physiotherapist" or "Care centre".
  String get roleLabel => switch (role) {
    ProviderRole.nurse => 'Nurse',
    ProviderRole.clinician => (clinicianProfession ?? ClinicianProfession.doctor).label,
    ProviderRole.centre => 'Care centre',
    null => 'Partner',
  };

  /// Whether the active role's profile was sent back by ALLCURO for changes.
  bool get isRejected => switch (role) {
        ProviderRole.centre => centreVerificationStatus == CentreVerificationStatus.rejected,
        ProviderRole.nurse || ProviderRole.clinician =>
          practitionerVerificationStatus == NurseVerificationStatus.rejected,
        null => false,
      };

  /// Whether the active role's profile is suspended by ALLCURO.
  bool get isSuspended => switch (role) {
        ProviderRole.centre => centreVerificationStatus == CentreVerificationStatus.suspended,
        ProviderRole.nurse || ProviderRole.clinician =>
          practitionerVerificationStatus == NurseVerificationStatus.suspended,
        null => false,
      };

  /// Freelance / full-time for whichever visit-based role is active.
  PartnerEngagement? get engagement => switch (role) {
    ProviderRole.nurse => nurseEngagement,
    ProviderRole.clinician => clinicianEngagement,
    _ => null,
  };

  /// Whether a nurse / doctor / physio still has to pick freelance or
  /// full-time. Comes right after the role; partners who already finished KYC
  /// before this step existed aren't sent back to it.
  bool get engagementPending =>
      role != null && role!.usesNurseShell && engagement == null && practitionerIdentity == null;

  /// Verified identity for whichever visit-based role is active.
  VerifiedIdentity? get practitionerIdentity =>
      role == ProviderRole.clinician ? clinicianIdentity : nurseIdentity;

  /// The active partner's own name — never a placeholder person. Falls back
  /// to a neutral label when sign-up hasn't captured a name yet.
  /// Up to two initials of [displayName], for the header avatar.
  String get initials {
    final letters = displayName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return letters.isEmpty ? 'P' : letters;
  }

  String get displayName {
    if (role == ProviderRole.centre) return centreName ?? 'Your centre';
    final name = practitionerIdentity?.fullName.trim() ?? '';
    return name.isEmpty ? 'Partner' : name;
  }

  /// Whether the active role must still verify registration + Aadhaar. This
  /// comes before the sign-up wizard, which prefills from the result.
  bool get identityPending => role != null && role!.usesNurseShell && practitionerIdentity == null;

  /// Whether the active role still has its basic sign-up wizard to finish.
  bool get signupIncomplete => switch (role) {
        ProviderRole.centre => centreVerificationStatus == CentreVerificationStatus.incomplete,
        ProviderRole.nurse || ProviderRole.clinician =>
          practitionerVerificationStatus == NurseVerificationStatus.incomplete,
        null => false,
      };

  AuthSession copyWith({
    NurseVerificationStatus? nurseVerificationStatus,
    NurseVerificationStatus? clinicianVerificationStatus,
    CentreVerificationStatus? centreVerificationStatus,
    VerifiedIdentity? nurseIdentity,
    VerifiedIdentity? clinicianIdentity,
  }) {
    return AuthSession(
      isLoggedIn: isLoggedIn,
      role: role,
      nurseVerificationStatus: nurseVerificationStatus ?? this.nurseVerificationStatus,
      clinicianVerificationStatus: clinicianVerificationStatus ?? this.clinicianVerificationStatus,
      centreVerificationStatus: centreVerificationStatus ?? this.centreVerificationStatus,
      nurseIdentity: nurseIdentity ?? this.nurseIdentity,
      clinicianIdentity: clinicianIdentity ?? this.clinicianIdentity,
      clinicianProfession: clinicianProfession,
      nurseEngagement: nurseEngagement,
      clinicianEngagement: clinicianEngagement,
      centreName: centreName,
      centreSiteVisitAt: centreSiteVisitAt,
      adminNote: adminNote,
    );
  }
}

/// Domain layer over [AuthService] — `AuthViewModel` talks to this, never
/// to `SharedPreferences` directly.
class AuthRepository {
  final AuthService _service;

  AuthRepository(this._service);

  /// [syncFromServer] pulls admin-set statuses from `public.partners` first —
  /// done on app start and right after sign-in, not after every local change.
  Future<AuthSession> loadSession({bool syncFromServer = false}) async {
    final loggedIn = await _service.isLoggedIn();
    if (!loggedIn) return AuthSession.initial;
    if (syncFromServer) await _service.syncStatusesFromServer();
    final role = await _service.getPersistedRole();
    return AuthSession(
      isLoggedIn: true,
      role: role,
      adminNote: role == null ? '' : await _service.getAdminNote(role),
      nurseVerificationStatus: await _service.getNurseVerificationStatus(),
      clinicianVerificationStatus: await _service.getClinicianVerificationStatus(),
      centreVerificationStatus: await _service.getCentreVerificationStatus(),
      nurseIdentity: await _service.getNurseIdentity(),
      clinicianIdentity: await _service.getClinicianIdentity(),
      clinicianProfession: await _service.getClinicianProfession(),
      nurseEngagement: await _service.getEngagement(ProviderRole.nurse),
      clinicianEngagement: await _service.getEngagement(ProviderRole.clinician),
      centreName: await _service.getCentreName(),
      centreSiteVisitAt: await _service.getCentreSiteVisitAt(),
    );
  }

  Future<void> sendOtp(String phone) => _service.sendOtp(phone);

  Future<AuthSession> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    await _service.verifyOtp(phone: phone, otp: otp);
    return loadSession(syncFromServer: true);
  }

  Future<AuthSession> selectRole(ProviderRole role, {ClinicianProfession? profession}) async {
    if (profession != null) await _service.setClinicianProfession(profession);
    await _service.saveRole(role);
    return loadSession();
  }

  Future<AuthSession> clearRole() async {
    await _service.clearRole();
    return loadSession();
  }

  Future<AuthSession> setEngagement(ProviderRole role, PartnerEngagement? engagement) async {
    await _service.setEngagement(role, engagement);
    return loadSession();
  }

  Future<AuthSession> setNurseVerificationStatus(NurseVerificationStatus status) async {
    await _service.setNurseVerificationStatus(status);
    return loadSession();
  }

  Future<AuthSession> setClinicianVerificationStatus(NurseVerificationStatus status) async {
    await _service.setClinicianVerificationStatus(status);
    return loadSession();
  }

  Future<AuthSession> setCentreVerificationStatus(CentreVerificationStatus status) async {
    await _service.setCentreVerificationStatus(status);
    return loadSession();
  }

  Future<AuthSession> saveCentreName(String name) async {
    await _service.setCentreName(name);
    return loadSession();
  }

  Future<AuthSession> saveIdentity(ProviderRole role, VerifiedIdentity identity) async {
    if (role == ProviderRole.clinician) {
      await _service.setClinicianIdentity(identity);
    } else {
      await _service.setNurseIdentity(identity);
    }
    return loadSession();
  }

  Future<AuthSession> logout() async {
    await _service.logout();
    return AuthSession.initial;
  }
}
