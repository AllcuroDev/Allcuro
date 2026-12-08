import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/partner_remote.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/verification_status.dart';
import '../../../auth/presentation/auth_view_model.dart';

/// Every field the 3-step sign-up collects (same as the web portal's CentreSignupPage).
class CentreSignupData {
  String businessEmail = '';
  String centreName = '';
  String? centreType;
  String yearEstablished = '';

  /// Years the owner / team has run care services (`partners.experience_years`).
  String experienceYears = '';
  String? ownershipType;
}

class CentreSignupState {
  final int stepIndex;
  final CentreSignupData data;
  final bool isSubmitting;
  final String? error;

  const CentreSignupState({
    required this.stepIndex,
    required this.data,
    this.isSubmitting = false,
    this.error,
  });

  CentreSignupState copyWith({
    int? stepIndex,
    bool? isSubmitting,
    String? error,
    bool clearError = false,
  }) {
    return CentreSignupState(
      stepIndex: stepIndex ?? this.stepIndex,
      data: data,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

final centreSignupViewModelProvider =
    NotifierProvider.autoDispose<CentreSignupViewModel, CentreSignupState>(CentreSignupViewModel.new);

/// Streamlined 3-step centre sign-up wizard.
/// Remaining items (Document Vault, Staff Roster, Site Visit, Bank Payout, Bed & Room Listing Photos)
/// are setup progressively from Centre Home, Compliance Hub & Listing Management.
class CentreSignupViewModel extends AutoDisposeNotifier<CentreSignupState> {
  static const stepCount = 3;

  @override
  CentreSignupState build() => CentreSignupState(stepIndex: 0, data: CentreSignupData());

  void next() {
    if (state.stepIndex < stepCount - 1) {
      state = state.copyWith(stepIndex: state.stepIndex + 1, clearError: true);
    }
  }

  void back() {
    if (state.stepIndex > 0) {
      state = state.copyWith(stepIndex: state.stepIndex - 1, clearError: true);
    }
  }

  void touch() => state = state.copyWith();

  /// Saves the centre to `public.partners` (status → onboarding) so it shows
  /// up for the admin, then opens the centre dashboard.
  Future<void> submit() async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    final d = state.data;
    final years = int.tryParse(d.experienceYears.trim()) ?? 0;
    try {
      await PartnerRemote.save(
        ProviderRole.centre,
        fields: {
          'status': 'onboarding',
          'display_name': d.centreName.trim(),
          'centre_type': ?d.centreType,
          'headline': ?d.centreType,
          'year_established': int.tryParse(d.yearEstablished.trim()),
          'experience_years': years,
          'email': d.businessEmail.trim(),
        },
        details: {
          'centreName': d.centreName.trim(),
          'centreType': d.centreType,
          'yearEstablished': d.yearEstablished.trim(),
          'experienceYears': d.experienceYears.trim(),
          'ownershipType': d.ownershipType,
          'businessEmail': d.businessEmail.trim(),
        },
      );
    } on PartnerSaveException catch (e) {
      state = state.copyWith(isSubmitting: false, error: e.message);
      return;
    }
    final auth = ref.read(authViewModelProvider.notifier);
    await auth.saveCentreName(state.data.centreName);
    await auth.setCentreVerificationStatus(CentreVerificationStatus.onboarding);
    state = state.copyWith(isSubmitting: false);
  }
}
