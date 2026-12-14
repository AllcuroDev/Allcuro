import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/phone_auth.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/provider_role.dart';
import '../../../core/verification_status.dart';
import '../../identity/data/verified_identity.dart';

/// Thrown by [AuthService.sendOtp] / [AuthService.verifyOtp] on invalid
/// input. The message is shown directly to the user by `PhoneAuthScreen`.
class AuthException implements Exception {
  final String message;

  const AuthException(this.message);

  @override
  String toString() => message;
}

/// Partner sign-in: phone OTP through Supabase Auth ([PhoneAuth]) — the same
/// accounts the partner web portal uses. SharedPreferences keeps the chosen
/// [ProviderRole], wizard progress and identity so screens render instantly;
/// the Supabase session decides whether the partner is signed in, and the
/// admin-controlled status of any role already saved in `public.partners`
/// overrides the cached one (see [syncStatusesFromServer]).
///
/// Built without Supabase keys, it runs in demo mode (code [demoOtp], local only).
class AuthService {
  static const _loggedInKey = 'auth.logged_in';
  static const _phoneKey = 'auth.phone';
  static const _roleKey = 'auth.role';
  static const _nurseStatusKey = 'auth.nurse_verification_status';
  static const _clinicianStatusKey = 'auth.clinician_verification_status';
  static const _centreStatusKey = 'auth.centre_verification_status';
  static const _nurseIdentityKey = 'auth.nurse_identity';
  static const _clinicianIdentityKey = 'auth.clinician_identity';
  static const _centreNameKey = 'auth.centre_display_name';
  static const _centreSiteVisitKey = 'auth.centre_site_visit_at';
  static const _clinicianProfessionKey = 'auth.clinician_profession';
  static const _nurseEngagementKey = 'auth.nurse_engagement';
  static const _clinicianEngagementKey = 'auth.clinician_engagement';

  /// `partners.admin_note` per role — why ALLCURO asked for changes or
  /// suspended the profile (shown on home and profile).
  static String _adminNoteKey(ProviderRole role) => 'auth.${role.name}_admin_note';

  static const demoOtp = PhoneAuth.demoOtp;
  static bool get isDemo => PhoneAuth.isDemo;

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    if (!SupabaseConfig.isConfigured) return prefs.getBool(_loggedInKey) ?? false;
    final loggedIn = PhoneAuth.hasSession;
    if (loggedIn) {
      await prefs.setBool(_loggedInKey, true);
    } else {
      await prefs.remove(_loggedInKey);
    }
    return loggedIn;
  }

  Future<void> sendOtp(String phone) async {
    try {
      await PhoneAuth.requestOtp(phone);
    } on PhoneAuthException catch (e) {
      throw AuthException(e.message);
    }
  }

  Future<void> verifyOtp({required String phone, required String otp}) async {
    try {
      await PhoneAuth.confirmOtp(phone, otp);
    } on PhoneAuthException catch (e) {
      throw AuthException(e.message);
    }
    final prefs = await SharedPreferences.getInstance();
    final digits = PhoneAuth.digitsOf(phone);
    // A different number is a different account: start from a clean cache.
    if (prefs.getString(_phoneKey) != digits) await _clearCache(prefs);
    await prefs.setBool(_loggedInKey, true);
    await prefs.setString(_phoneKey, digits);
  }

  /// Copies the status of every role this account has saved in
  /// `public.partners` (approved / rejected / … — set by the admin) into the
  /// cache. Roles with no row yet keep their local wizard progress.
  Future<void> syncStatusesFromServer() async {
    final client = supabaseOrNull;
    final userId = PhoneAuth.currentUserId;
    if (client == null || userId == null) return;
    final List<dynamic> rows;
    try {
      rows = await client
          .from('partners')
          .select('role, kind, status, is_active, display_name, admin_note, site_visit_at, identity, details')
          .eq('user_id', userId);
    } catch (_) {
      return; // Offline — keep the cached statuses.
    }
    for (final row in rows.cast<Map<String, dynamic>>()) {
      final dbStatus = row['status'] as String? ?? 'incomplete';
      // ALLCURO's on/off switch (partners.is_active): an approved profile that
      // was turned off is hidden and gets no bookings, so show it as suspended.
      final status = dbStatus == 'approved' && row['is_active'] == false ? 'suspended' : dbStatus;
      for (final role in ProviderRole.values) {
        if (role.name == row['role']) await _setAdminNote(role, row['admin_note'] as String? ?? '');
      }
      switch (row['role']) {
        case 'centre':
          await setCentreVerificationStatus(_centreStatusFromDb(status));
          final name = (row['display_name'] as String? ?? '').trim();
          if (name.isNotEmpty) await setCentreName(name);
          await _setCentreSiteVisitAt(DateTime.tryParse(row['site_visit_at'] as String? ?? ''));
        case 'clinician':
          await setClinicianVerificationStatus(_nurseStatusFromDb(status));
          final profession = ClinicianProfessionX.fromName(row['kind'] as String?);
          if (profession != null) await setClinicianProfession(profession);
          await _restoreEngagement(ProviderRole.clinician, row);
          if (await getClinicianIdentity() == null) {
            final restored = _identityFromRow(row);
            if (restored != null) await setClinicianIdentity(restored);
          }
        case 'nurse':
          await setNurseVerificationStatus(_nurseStatusFromDb(status));
          await _restoreEngagement(ProviderRole.nurse, row);
          if (await getNurseIdentity() == null) {
            final restored = _identityFromRow(row);
            if (restored != null) await setNurseIdentity(restored);
          }
      }
    }
    if (await getPersistedRole() == null && rows.length == 1) {
      final only = (rows.first as Map<String, dynamic>)['role'];
      for (final role in ProviderRole.values) {
        if (role.name == only) await saveRole(role);
      }
    }
  }

  /// Freelance / full-time as picked at sign-up (`details.engagement`).
  Future<void> _restoreEngagement(ProviderRole role, Map<String, dynamic> row) async {
    final details = row['details'];
    final engagement = PartnerEngagementX.fromName(details is Map ? details['engagement'] as String? : null);
    if (engagement != null) await setEngagement(role, engagement);
  }

  /// The identity saved with the row at KYC time (signing in on a new
  /// device), or null if the row predates it / is unreadable.
  static VerifiedIdentity? _identityFromRow(Map<String, dynamic> row) {
    final json = row['identity'];
    if (json is! Map<String, dynamic> || json['fullName'] == null || json['aadhaarLast4'] == null) return null;
    try {
      return VerifiedIdentity.fromJson({'registrationLabel': 'NUID', ...json});
    } on Object {
      return null;
    }
  }

  static NurseVerificationStatus _nurseStatusFromDb(String status) => switch (status) {
        'onboarding' => NurseVerificationStatus.onboarding,
        'under_review' || 'site_visit_scheduled' => NurseVerificationStatus.underReview,
        'approved' => NurseVerificationStatus.verified,
        'rejected' => NurseVerificationStatus.rejected,
        'suspended' => NurseVerificationStatus.suspended,
        _ => _byName(NurseVerificationStatus.values, status) ?? NurseVerificationStatus.incomplete,
      };

  static CentreVerificationStatus _centreStatusFromDb(String status) => switch (status) {
        'onboarding' => CentreVerificationStatus.onboarding,
        'under_review' => CentreVerificationStatus.pendingReview,
        'site_visit_scheduled' => CentreVerificationStatus.siteVisitScheduled,
        'approved' => CentreVerificationStatus.verified,
        'rejected' => CentreVerificationStatus.rejected,
        'suspended' => CentreVerificationStatus.suspended,
        _ => _byName(CentreVerificationStatus.values, status) ?? CentreVerificationStatus.incomplete,
      };

  static T? _byName<T extends Enum>(List<T> values, String name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return null;
  }

  Future<ProviderRole?> getPersistedRole() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_roleKey);
    for (final role in ProviderRole.values) {
      if (role.name == raw) return role;
    }
    return null;
  }

  Future<void> saveRole(ProviderRole role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_roleKey, role.name);
  }

  Future<NurseVerificationStatus> getNurseVerificationStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_nurseStatusKey);
    for (final status in NurseVerificationStatus.values) {
      if (status.name == raw) return status;
    }
    return NurseVerificationStatus.incomplete;
  }

  Future<void> setNurseVerificationStatus(NurseVerificationStatus status) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nurseStatusKey, status.name);
  }

  Future<NurseVerificationStatus> getClinicianVerificationStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_clinicianStatusKey);
    for (final status in NurseVerificationStatus.values) {
      if (status.name == raw) return status;
    }
    return NurseVerificationStatus.incomplete;
  }

  Future<void> setClinicianVerificationStatus(NurseVerificationStatus status) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clinicianStatusKey, status.name);
  }

  Future<CentreVerificationStatus> getCentreVerificationStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_centreStatusKey);
    for (final status in CentreVerificationStatus.values) {
      if (status.name == raw) return status;
    }
    return CentreVerificationStatus.incomplete;
  }

  Future<void> setCentreVerificationStatus(CentreVerificationStatus status) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_centreStatusKey, status.name);
  }

  /// The centre's name as entered at sign-up (or saved in `public.partners`).
  Future<String?> getCentreName() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_centreNameKey)?.trim();
    return (name == null || name.isEmpty) ? null : name;
  }

  Future<void> setCentreName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_centreNameKey, name.trim());
  }

  /// When ALLCURO has scheduled the centre's site visit (admin-set), if at all.
  Future<DateTime?> getCentreSiteVisitAt() async {
    final prefs = await SharedPreferences.getInstance();
    return DateTime.tryParse(prefs.getString(_centreSiteVisitKey) ?? '')?.toLocal();
  }

  Future<void> _setCentreSiteVisitAt(DateTime? at) async {
    final prefs = await SharedPreferences.getInstance();
    if (at == null) {
      await prefs.remove(_centreSiteVisitKey);
    } else {
      await prefs.setString(_centreSiteVisitKey, at.toUtc().toIso8601String());
    }
  }

  /// The admin's note for [role] (empty when there is none).
  Future<String> getAdminNote(ProviderRole role) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_adminNoteKey(role))?.trim() ?? '';
  }

  Future<void> _setAdminNote(ProviderRole role, String note) async {
    final prefs = await SharedPreferences.getInstance();
    if (note.trim().isEmpty) {
      await prefs.remove(_adminNoteKey(role));
    } else {
      await prefs.setString(_adminNoteKey(role), note.trim());
    }
  }

  /// Doctor or physiotherapist, picked on the role screen.
  Future<ClinicianProfession?> getClinicianProfession() async {
    final prefs = await SharedPreferences.getInstance();
    return ClinicianProfessionX.fromName(prefs.getString(_clinicianProfessionKey));
  }

  Future<void> setClinicianProfession(ClinicianProfession profession) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clinicianProfessionKey, profession.name);
  }

  static String _engagementKey(ProviderRole role) =>
      role == ProviderRole.clinician ? _clinicianEngagementKey : _nurseEngagementKey;

  /// Freelance / full-time for a visit-based role; null until picked.
  Future<PartnerEngagement?> getEngagement(ProviderRole role) async {
    if (!role.usesNurseShell) return null;
    final prefs = await SharedPreferences.getInstance();
    return PartnerEngagementX.fromName(prefs.getString(_engagementKey(role)));
  }

  Future<void> setEngagement(ProviderRole role, PartnerEngagement? engagement) async {
    if (!role.usesNurseShell) return;
    final prefs = await SharedPreferences.getInstance();
    if (engagement == null) {
      await prefs.remove(_engagementKey(role));
    } else {
      await prefs.setString(_engagementKey(role), engagement.name);
    }
  }

  /// Back to the role screen (only offered before KYC is done).
  Future<void> clearRole() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_roleKey);
  }

  Future<VerifiedIdentity?> getNurseIdentity() => _readIdentity(_nurseIdentityKey);

  Future<void> setNurseIdentity(VerifiedIdentity identity) => _writeIdentity(_nurseIdentityKey, identity);

  Future<VerifiedIdentity?> getClinicianIdentity() => _readIdentity(_clinicianIdentityKey);

  Future<void> setClinicianIdentity(VerifiedIdentity identity) =>
      _writeIdentity(_clinicianIdentityKey, identity);

  Future<VerifiedIdentity?> _readIdentity(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      return VerifiedIdentity.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // Unreadable (e.g. an older shape) — treat as not yet verified.
      return null;
    }
  }

  Future<void> _writeIdentity(String key, VerifiedIdentity identity) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(identity.toJson()));
  }

  Future<void> logout() async {
    await PhoneAuth.signOut();
    final prefs = await SharedPreferences.getInstance();
    await _clearCache(prefs);
  }

  Future<void> _clearCache(SharedPreferences prefs) async {
    await prefs.remove(_loggedInKey);
    await prefs.remove(_phoneKey);
    await prefs.remove(_roleKey);
    await prefs.remove(_nurseStatusKey);
    await prefs.remove(_clinicianStatusKey);
    await prefs.remove(_centreStatusKey);
    await prefs.remove(_nurseIdentityKey);
    await prefs.remove(_clinicianIdentityKey);
    await prefs.remove(_centreNameKey);
    await prefs.remove(_centreSiteVisitKey);
    await prefs.remove(_clinicianProfessionKey);
    await prefs.remove(_nurseEngagementKey);
    await prefs.remove(_clinicianEngagementKey);
    for (final role in ProviderRole.values) {
      await prefs.remove(_adminNoteKey(role));
    }
  }
}
