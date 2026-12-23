import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/partner_remote.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/verification_status.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../../identity/data/verified_identity.dart';
import '../../../profile/data/offerings_remote.dart';
import '../../../profile/presentation/doctor_service_picker.dart';

export '../../../../core/provider_role.dart' show ClinicianProfession, ClinicianProfessionX;

/// Every field the doctor / physiotherapist sign-up collects.
class ClinicianSignupData {
  ClinicianProfession? profession;
  String fullName = '';
  DateTime? dob;
  String? gender;
  String address = '';
  String city = '';

  /// Which of [dob] / [gender] / [address] came from Aadhaar (shown locked).
  bool dobVerified = false;
  bool genderVerified = false;
  bool addressVerified = false;

  String? qualification;

  /// True when [qualification] came from the NMC register (shown locked);
  /// otherwise picked / typed here and checked by ALLCURO in review.
  bool qualificationVerified = false;
  final Set<String> specialisations = {};

  /// Doctors: Doctor Care services offered → areas ticked under each (saved as
  /// `partner_offerings` once the row exists). [doctorCatalog] is what they were picked from.
  Map<String, List<String>> servicePicks = {};
  List<CatalogService> doctorCatalog = const [];
  String registrationNumber = '';
  String council = '';
  String experienceYears = '';

  bool backgroundConsent = false;

  /// Overwrites the fields that came from Aadhaar / the council register —
  /// the wizard shows these locked.
  void applyIdentity(VerifiedIdentity identity) {
    profession = ClinicianProfessionX.fromName(identity.profession) ?? profession;
    fullName = identity.fullName;
    dob = identity.dob;
    gender = identity.gender;
    address = identity.address;
    dobVerified = identity.dob != null;
    genderVerified = identity.gender != null;
    addressVerified = identity.address.trim().isNotEmpty;
    qualification = identity.qualification;
    qualificationVerified = identity.qualification.trim().isNotEmpty;
    registrationNumber = identity.registrationNumber;
    council = identity.council;
  }
}

class ClinicianSignupState {
  final int stepIndex;
  final ClinicianSignupData data;
  final bool isSubmitting;
  final String? error;

  const ClinicianSignupState({
    required this.stepIndex,
    required this.data,
    this.isSubmitting = false,
    this.error,
  });

  ClinicianSignupState copyWith({int? stepIndex, bool? isSubmitting, String? error}) {
    return ClinicianSignupState(
      stepIndex: stepIndex ?? this.stepIndex,
      data: data,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      error: error,
    );
  }
}

final clinicianSignupViewModelProvider =
    NotifierProvider.autoDispose<ClinicianSignupViewModel, ClinicianSignupState>(ClinicianSignupViewModel.new);

/// Drives the doctor / physiotherapist sign-up wizard (`ClinicianSignupScreen`).
/// Mirrors the nurse flow's 3 steps: Basic Details -> Qualification & Reg ->
/// Background Consent & Submit, after identity verification has prefilled
/// (and locked) profession, name, DOB, gender, address, qualification and
/// registration number. Every step can be skipped. Documents, bank &
/// availability are completed progressively from the (shared) nurse Home &
/// Profile screens.
class ClinicianSignupViewModel extends AutoDisposeNotifier<ClinicianSignupState> {
  static const stepCount = 3;

  @override
  ClinicianSignupState build() {
    final data = ClinicianSignupData();
    final session = ref.read(authViewModelProvider).valueOrNull;
    data.profession = session?.clinicianProfession;
    final identity = session?.practitionerIdentity;
    if (identity != null) data.applyIdentity(identity);
    return ClinicianSignupState(stepIndex: 0, data: data);
  }

  void next() {
    if (state.stepIndex < stepCount - 1) {
      state = state.copyWith(stepIndex: state.stepIndex + 1);
    }
  }

  void back() {
    if (state.stepIndex > 0) {
      state = state.copyWith(stepIndex: state.stepIndex - 1);
    }
  }

  /// Call after mutating [ClinicianSignupData] fields in place, so watchers
  /// rebuild with the fresh values.
  void touch() => state = state.copyWith();

  /// Saves the wizard to `public.partners` (status → onboarding) and moves
  /// on to the setup hub. "Skip for now" lands here too, with whatever was filled.
  Future<void> submit() async {
    state = state.copyWith(isSubmitting: true);
    final d = state.data;
    final session = ref.read(authViewModelProvider).valueOrNull;
    final identity = session?.practitionerIdentity;
    final engagement = session?.engagement;
    final isDoctor = (d.profession ?? ClinicianProfession.doctor) == ClinicianProfession.doctor;
    final doctorTags = isDoctor && d.servicePicks.isNotEmpty ? picksToTags(d.doctorCatalog, d.servicePicks) : null;
    try {
      await PartnerRemote.save(
        ProviderRole.clinician,
        fields: {
          'status': 'onboarding',
          'kind': (d.profession ?? ClinicianProfession.doctor).kind,
          if (engagement != null) 'employment_type': engagement.label,
          if (d.fullName.trim().isNotEmpty) 'display_name': d.fullName.trim(),
          'city': d.city.trim(),
          if (d.address.trim().isNotEmpty) 'address': d.address.trim(),
          if (d.qualification != null) ...{'qualification': d.qualification, 'headline': d.qualification},
          'specialisations': doctorTags ?? d.specialisations.toList(),
          'experience_years': int.tryParse(d.experienceYears.trim()) ?? 0,
          if (identity != null)
            'identity': {
              ...identity.toJson(),
              'dob': d.dob?.toIso8601String().substring(0, 10),
              'gender': d.gender,
            },
        },
        details: {
          'city': d.city.trim(),
          'experienceYears': d.experienceYears.trim(),
          if (engagement != null) 'engagement': engagement.name,
          'specialisations': doctorTags ?? d.specialisations.toList(),
          'dob': d.dob?.toIso8601String().substring(0, 10),
          'gender': d.gender,
          'backgroundConsent': d.backgroundConsent,
        },
      );
      // The row exists now: save the doctor's services + areas as offerings.
      if (isDoctor && d.servicePicks.isNotEmpty) {
        final row = await PartnerRemote.fetch(ProviderRole.clinician);
        final id = row?['id'];
        if (id != null) await OfferingsRemote.setServices('$id', d.servicePicks);
      }
    } on PartnerSaveException catch (e) {
      state = state.copyWith(isSubmitting: false, error: e.message);
      return;
    }
    await ref
        .read(authViewModelProvider.notifier)
        .setClinicianVerificationStatus(NurseVerificationStatus.onboarding);
    state = state.copyWith(isSubmitting: false);
  }
}
