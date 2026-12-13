import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/provider_role.dart';
import '../../../core/ui/pick_photo.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../data/identity_service.dart';
import '../data/verified_identity.dart';

final identityServiceProvider = Provider<IdentityService>((ref) => IdentityService());

/// Document ids for the Aadhaar card photos in `partners.details.documents`.
const aadhaarFrontDocId = 'aadhaar_front';
const aadhaarBackDocId = 'aadhaar_back';

/// Document id for a nurse's State Nursing Council registration certificate.
const nursingCertificateDocId = 'nursing_registration_certificate';

/// Document id for a physiotherapist's registration certificate.
const physioCertificateDocId = 'physio_registration_certificate';

/// Everything the two verification steps collect, mutated in place by the
/// step widgets (same pattern as the sign-up wizards' data classes).
class IdentityFormData {
  /// Nurses: NUID (live NRTS lookup) or State Nursing Council registration
  /// (certificate, checked by hand). Null until the nurse picks one.
  NurseVerifyMethod? nurseMethod;

  /// Nurses on the State Nursing Council path.
  NursingCouncil? nursingCouncil;

  /// Typed in when [nursingCouncil] is "Other council".
  String otherCouncilName = '';
  NurseRegistrationType? registrationType;

  /// Typed in when [registrationType] is "Other".
  String otherRegistrationType = '';

  /// Registration certificate photo — State Council nurses and physiotherapists.
  PickedPhoto? certificate;

  /// Doctors: full name as on the NMC register. Nurses only type it when the
  /// register is down (NRTS returns the name otherwise).
  String registeredName = '';

  /// NUID or State Nursing Council reg. no. for nurses, NMC / state council
  /// registration number for doctors.
  String registrationNumber = '';

  /// Doctors, optional filters for the NMC search.
  MedicalCouncil? council;
  int? year;

  RegistryRecord? registry;

  /// Set when the last check failed because the government site was down —
  /// the partner may then continue and ALLCURO verifies by hand.
  bool portalDown = false;

  /// Digits only, no spaces.
  String aadhaar = '';
  bool aadhaarConsent = false;
  PickedPhoto? aadhaarFront;
  PickedPhoto? aadhaarBack;
}

class IdentityVerificationState {
  final int stepIndex;
  final IdentityFormData data;
  final bool isBusy;
  final String? error;

  /// Doctors: State Medical Councils and registration years for the pickers
  /// (empty until loaded, or if loading failed — both are optional filters).
  final List<MedicalCouncil> councils;
  final List<int> years;

  /// True when the council / year lists could not be loaded.
  final bool optionsFailed;

  const IdentityVerificationState({
    required this.stepIndex,
    required this.data,
    this.isBusy = false,
    this.error,
    this.councils = const [],
    this.years = const [],
    this.optionsFailed = false,
  });

  IdentityVerificationState copyWith({
    int? stepIndex,
    bool? isBusy,
    String? error,
    bool clearError = false,
    List<MedicalCouncil>? councils,
    List<int>? years,
    bool? optionsFailed,
  }) {
    return IdentityVerificationState(
      stepIndex: stepIndex ?? this.stepIndex,
      data: data,
      isBusy: isBusy ?? this.isBusy,
      error: clearError ? null : (error ?? this.error),
      councils: councils ?? this.councils,
      years: years ?? this.years,
      optionsFailed: optionsFailed ?? this.optionsFailed,
    );
  }
}

final identityVerificationViewModelProvider =
    NotifierProvider.autoDispose<IdentityVerificationViewModel, IdentityVerificationState>(
      IdentityVerificationViewModel.new,
    );

/// Drives `IdentityVerificationScreen`:
///  1) registration — NUID checked against INC NRTS for nurses; name +
///     registration number checked against the NMC register for doctors;
///  2) Aadhaar KYC — Aadhaar number + photo of the card, uploaded to the
///     private `kyc-documents` bucket for ALLCURO to review.
/// On success the partner's row in `public.partners` is created with the
/// register's details, the [VerifiedIdentity] is saved to the session, and
/// the router moves on to the sign-up wizard.
class IdentityVerificationViewModel extends AutoDisposeNotifier<IdentityVerificationState> {
  static const stepCount = 2;

  IdentityService get _service => ref.read(identityServiceProvider);

  ProviderRole? get _role => ref.read(authViewModelProvider).valueOrNull?.role;

  ClinicianProfession? get _profession => ref.read(authViewModelProvider).valueOrNull?.clinicianProfession;

  bool get isNurse => _role == ProviderRole.nurse;

  /// Clinicians who didn't say otherwise (older sessions) are doctors.
  bool get isDoctor => _role == ProviderRole.clinician && _profession != ClinicianProfession.physiotherapist;

  /// Physiotherapists only upload their registration certificate — no number.
  bool get isPhysio => _role == ProviderRole.clinician && _profession == ClinicianProfession.physiotherapist;

  /// Nurse who chose the State Nursing Council path (no NUID).
  bool get usesStateCouncil => isNurse && state.data.nurseMethod == NurseVerifyMethod.stateCouncil;

  /// Paths with nothing to look up online: the certificate is checked by hand.
  bool get usesCertificateOnly => usesStateCouncil || isPhysio;

  bool _disposed = false;
  Timer? _retryTimer;

  @override
  IdentityVerificationState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _retryTimer?.cancel();
    });
    final initial = IdentityVerificationState(stepIndex: 0, data: IdentityFormData());
    if (isDoctor) Future.microtask(_loadDoctorOptions);
    return initial;
  }

  /// Retried a few times: a single failed load used to leave "Loading…" on
  /// screen for good. Optional filters — the check works without them.
  Future<void> _loadDoctorOptions([int attempt = 1]) async {
    if (_disposed) return;
    try {
      final councils = await _service.doctorCouncils();
      final years = await _service.doctorYears();
      if (_disposed) return;
      state = state.copyWith(councils: councils, years: years, optionsFailed: councils.isEmpty || years.isEmpty);
    } catch (_) {
      if (_disposed) return;
      if (attempt < 3) {
        _retryTimer = Timer(Duration(seconds: 2 * attempt), () => _loadDoctorOptions(attempt + 1));
      } else {
        state = state.copyWith(optionsFailed: true);
      }
    }
  }

  void back() {
    if (state.stepIndex > 0) {
      state = state.copyWith(stepIndex: state.stepIndex - 1, clearError: true);
    }
  }

  void next() {
    if (state.stepIndex < stepCount - 1) {
      state = state.copyWith(stepIndex: state.stepIndex + 1, clearError: true);
    }
  }

  /// Call after mutating [IdentityFormData] fields in place, so watchers
  /// rebuild with the fresh values.
  void touch() => state = state.copyWith(clearError: true);

  /// Any change to what identifies the registration invalidates a previous
  /// lookup result.
  void editRegistration(void Function(IdentityFormData data) change) {
    change(state.data);
    state.data.registry = null;
    touch();
  }

  /// Switching between NUID and State Council starts the registration step over.
  void setNurseMethod(NurseVerifyMethod method) {
    final d = state.data;
    if (d.nurseMethod == method) return;
    d
      ..nurseMethod = method
      ..registrationNumber = ''
      ..registry = null
      ..portalDown = false;
    touch();
  }

  void setCertificate(PickedPhoto photo) {
    state.data.certificate = photo;
    state.data.registry = null;
    touch();
  }

  /// The council name as it will be stored — the typed name for "Other".
  String get _stateCouncilName {
    final d = state.data;
    final c = d.nursingCouncil;
    if (c == null) return '';
    return c.isOther ? d.otherCouncilName.trim() : c.name;
  }

  void setAadhaarPhoto({required bool front, required PickedPhoto photo}) {
    if (front) {
      state.data.aadhaarFront = photo;
    } else {
      state.data.aadhaarBack = photo;
    }
    touch();
  }

  /// Whether the registration step has what the check needs.
  bool get registrationReady {
    final d = state.data;
    final number = d.registrationNumber.trim();
    if (isPhysio) return d.registeredName.trim().length >= 2 && d.certificate != null;
    if (isDoctor) return d.registeredName.trim().length >= 2 && number.isNotEmpty;
    if (d.nurseMethod == null) return false;
    if (usesStateCouncil) {
      return d.registeredName.trim().length >= 2 &&
          _stateCouncilName.length >= 3 &&
          d.registrationType != null &&
          (!d.registrationType!.isOther || d.otherRegistrationType.trim().length >= 2) &&
          number.length >= 2 &&
          d.certificate != null;
    }
    return number.length >= 3;
  }

  Future<void> verifyRegistration() async {
    final d = state.data;
    await _run(() async {
      d.portalDown = false;
      try {
        d.registry = isDoctor
            ? await _service.verifyDoctor(
                name: d.registeredName,
                regNo: d.registrationNumber,
                council: d.council,
                year: d.year,
              )
            : await _service.verifyNuid(d.registrationNumber);
      } on VerificationException catch (e) {
        d.portalDown = e.portalDown;
        rethrow;
      }
    });
  }

  /// State Nursing Council path: nothing to look up — record the details
  /// (checked by hand against the certificate) and move on to Aadhaar KYC.
  void saveStateCouncil() {
    final d = state.data;
    final type = d.registrationType;
    if (type == null || d.certificate == null) return;
    try {
      d.registry = _service.stateCouncilRecord(
        name: d.registeredName,
        councilName: _stateCouncilName,
        type: type,
        regNo: d.registrationNumber,
        otherType: d.otherRegistrationType,
      );
    } on VerificationException catch (e) {
      state = state.copyWith(error: e.message);
      return;
    }
    state = state.copyWith(stepIndex: 1, clearError: true);
  }

  /// Physiotherapist: record the name and move on — the certificate is
  /// uploaded with the Aadhaar photos and checked by ALLCURO.
  void savePhysioCertificate() {
    final d = state.data;
    if (d.certificate == null) return;
    try {
      d.registry = _service.physioCertificateRecord(name: d.registeredName);
    } on VerificationException catch (e) {
      state = state.copyWith(error: e.message);
      return;
    }
    state = state.copyWith(stepIndex: 1, clearError: true);
  }

  /// Register unreachable: continue with what the partner typed; ALLCURO
  /// checks it during review.
  void continueWithoutCheck() {
    final d = state.data;
    if (!isDoctor && d.registeredName.trim().length < 2) {
      state = state.copyWith(error: 'Enter your full name as registered with the nursing council to continue.');
      return;
    }
    d.registry = _service.manualRecord(
      isDoctor: isDoctor,
      name: d.registeredName,
      regNo: d.registrationNumber,
      council: d.council,
      year: d.year,
    );
    d.portalDown = false;
    state = state.copyWith(stepIndex: 1, clearError: true);
  }

  bool get kycReady {
    final d = state.data;
    return d.aadhaar.length == 12 && d.aadhaarFront != null && d.aadhaarConsent;
  }

  /// Uploads the Aadhaar photos, creates / updates the partner row and saves
  /// the identity; the router redirect takes it from there.
  Future<void> completeKyc() async {
    final d = state.data;
    final registry = d.registry;
    final role = _role;
    if (registry == null || role == null) return;
    final session = ref.read(authViewModelProvider).valueOrNull;
    final engagement = session?.engagement;
    if (!IdentityService.isValidAadhaar(d.aadhaar)) {
      state = state.copyWith(error: 'That is not a valid Aadhaar number. Check the 12 digits on your card.');
      return;
    }

    await _run(() async {
      final docs = <String, dynamic>{};
      final stateCouncil = usesStateCouncil;
      for (final (id, photo) in [
        (aadhaarFrontDocId, d.aadhaarFront),
        (aadhaarBackDocId, d.aadhaarBack),
        if (stateCouncil) (nursingCertificateDocId, d.certificate),
        if (isPhysio) (physioCertificateDocId, d.certificate),
      ]) {
        if (photo == null) continue;
        final doc = await PartnerRemote.uploadDocument(
          role: role,
          docId: id,
          bytes: photo.bytes,
          fileName: photo.fileName,
        );
        docs[id] = doc.toJson();
      }

      final number = d.registrationNumber.trim().toUpperCase();
      final name = registry.registeredName.isNotEmpty ? registry.registeredName : d.registeredName.trim();
      final identity = VerifiedIdentity(
        fullName: name,
        dob: registry.dob,
        address: registry.address,
        aadhaarLast4: d.aadhaar.substring(8),
        registrationLabel: isPhysio
            ? 'Registration certificate'
            : isDoctor
            ? 'Medical Reg. No.'
            : stateCouncil
            ? 'State Council Reg. No.'
            : 'NUID',
        registrationNumber: number,
        council: registry.council,
        qualification: registry.qualification,
        profession: isPhysio
            ? ClinicianProfession.physiotherapist.name
            : isDoctor
            ? ClinicianProfession.doctor.name
            : null,
        registry: registry.toJson(),
      );

      // Only the last 4 Aadhaar digits are stored; ALLCURO matches them to the card photo.
      await PartnerRemote.save(
        role,
        fields: {
          if (role == ProviderRole.clinician)
            'kind': (isPhysio ? ClinicianProfession.physiotherapist : ClinicianProfession.doctor).kind,
          if (engagement != null) 'employment_type': engagement.label,
          'display_name': name,
          'qualification': registry.qualification,
          'headline': registry.qualification,
          'registration_number': number,
          'council': registry.council,
          if (registry.address.isNotEmpty) 'address': registry.address,
          'identity': identity.toJson(),
        },
        details: {
          if (engagement != null) 'engagement': engagement.name,
          'documents': docs,
          'kyc': {
            'aadhaarLast4': identity.aadhaarLast4,
            'consentAt': DateTime.now().toUtc().toIso8601String(),
            'registryAutoVerified': registry.autoVerified,
            if (isNurse) 'nurseVerifyMethod': stateCouncil ? 'state_council' : 'nuid',
            if (stateCouncil) ...{
              'stateCouncilCode': d.nursingCouncil?.code,
              'registrationType': d.registrationType?.code,
              'registrationCategory': d.registrationType?.category,
              if (d.registrationType?.isOther ?? false) 'registrationTypeOther': d.otherRegistrationType.trim(),
            },
          },
        },
      );

      await ref.read(authViewModelProvider.notifier).saveIdentity(identity);
      if (ref.read(authViewModelProvider).hasError) {
        throw StateError('Could not save your verification. Please try again.');
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await action();
      // On a completed KYC the router replaces this screen and disposes this notifier.
      if (!_disposed) state = state.copyWith(isBusy: false);
    } on Object catch (e) {
      if (_disposed) return;
      state = state.copyWith(isBusy: false, error: e is StateError ? e.message : e.toString());
    }
  }
}
