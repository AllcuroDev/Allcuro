/// Which side of the ALLCURO Partner app the signed-in user is using.
/// Set once at login/onboarding (see `role_select_screen.dart`) and then
/// threaded through the app to pick the right shell tabs and home screen.
///
/// [clinician] covers doctors and physiotherapists ([ClinicianProfession]).
/// They have their own sign-up wizard but share the nurse dashboard (home /
/// requests / schedule) afterwards, since their work is also visit-based.
enum ProviderRole { nurse, clinician, centre }

extension ProviderRoleX on ProviderRole {
  /// Whether this role lands in the visit-based `/nurse/...` shell.
  bool get usesNurseShell => this != ProviderRole.centre;
}

/// Which kind of clinician signed up. Doctors verify with the NMC register;
/// physiotherapists upload their registration certificate (checked by hand).
enum ClinicianProfession { doctor, physiotherapist }

extension ClinicianProfessionX on ClinicianProfession {
  String get label => switch (this) {
    ClinicianProfession.doctor => 'Doctor',
    ClinicianProfession.physiotherapist => 'Physiotherapist',
  };

  /// `partners.kind`, what customers browse by.
  String get kind => switch (this) {
    ClinicianProfession.doctor => 'doctor',
    ClinicianProfession.physiotherapist => 'physiotherapist',
  };

  static ClinicianProfession? fromName(String? name) {
    final n = name?.trim().toLowerCase();
    for (final p in ClinicianProfession.values) {
      if (p.name == n || p.kind == n) return p;
    }
    return null;
  }
}

/// How a nurse / doctor / physiotherapist works with ALLCURO — picked right
/// after the role, before KYC. Centres don't choose one.
enum PartnerEngagement { freelance, fullTime }

extension PartnerEngagementX on PartnerEngagement {
  /// Also the value stored in `partners.employment_type`.
  String get label => switch (this) {
    PartnerEngagement.freelance => 'Freelance',
    PartnerEngagement.fullTime => 'Full-time',
  };

  static PartnerEngagement? fromName(String? name) {
    final n = name?.trim().toLowerCase();
    for (final e in PartnerEngagement.values) {
      if (e.name.toLowerCase() == n || e.label.toLowerCase() == n) return e;
    }
    return null;
  }
}
