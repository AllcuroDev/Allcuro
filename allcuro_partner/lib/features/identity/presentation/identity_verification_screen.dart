import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/wizard_scaffold.dart';
import '../../auth/presentation/auth_view_model.dart';
import 'identity_verification_steps.dart';
import 'identity_verification_view_model.dart';

/// After picking their role and freelance / full-time, a nurse / doctor /
/// physiotherapist verifies their registration (nurse: NUID → INC NRTS, or
/// State Nursing Council registration + certificate checked by ALLCURO;
/// doctor → NMC; physiotherapist: registration certificate only, checked by
/// ALLCURO), then completes Aadhaar KYC (number + card photo). Only once both are
/// done does the router let them into the sign-up wizard, which prefills
/// (and locks) the verified details.
class IdentityVerificationScreen extends ConsumerWidget {
  const IdentityVerificationScreen({super.key});

  /// The bottom button's label and action for the current step. A null
  /// action renders the button disabled.
  (String, VoidCallback?) _primaryAction(IdentityVerificationState s, IdentityVerificationViewModel vm) {
    if (s.stepIndex == 0) {
      if (s.data.registry != null) return ('Continue to Aadhaar KYC', vm.next);
      if (vm.isPhysio) {
        return ('Continue to Aadhaar KYC', vm.registrationReady ? vm.savePhysioCertificate : null);
      }
      if (vm.isNurse && s.data.nurseMethod == null) return ('Choose how to verify', null);
      if (vm.usesStateCouncil) {
        return ('Continue to Aadhaar KYC', vm.registrationReady ? vm.saveStateCouncil : null);
      }
      final label = vm.isDoctor ? 'Verify with NMC' : 'Verify NUID';
      return (label, vm.registrationReady ? vm.verifyRegistration : null);
    }
    return ('Complete KYC', vm.kycReady ? vm.completeKyc : null);
  }

  /// Back from the first step returns to the freelance / full-time choice
  /// (and from there to the role screen) — nothing has been saved yet.
  Future<void> _backToWorkType(BuildContext context, WidgetRef ref) async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Go back?'),
        content: const Text('What you have entered here will be cleared.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Go back')),
        ],
      ),
    );
    if (leave == true) await ref.read(authViewModelProvider.notifier).setEngagement(null);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(identityVerificationViewModelProvider);
    final vm = ref.read(identityVerificationViewModelProvider.notifier);
    final (label, action) = _primaryAction(state, vm);

    return WizardScaffold(
      onBack: () {
        if (state.stepIndex > 0) {
          vm.back();
        } else {
          _backToWorkType(context, ref);
        }
      },
      stepIndex: state.stepIndex,
      stepCount: IdentityVerificationViewModel.stepCount,
      step: state.stepIndex == 0 ? const RegistrationStep() : const AadhaarStep(),
      bottomBar: WizardPrimaryButton(label: label, loading: state.isBusy, onPressed: action),
    );
  }
}
