import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/provider_role.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/requirement_tag.dart';
import '../../../core/ui/admin_note_card.dart';
import '../../../core/ui/surface.dart';
import '../../../core/ui/tappable.dart';
import '../../../core/verification_status.dart';
import '../../../core/router/app_routes.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/onboarding_view_model.dart';

class ProfileScreen extends ConsumerWidget {
  final VoidCallback? onBack;

  const ProfileScreen({super.key, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(authViewModelProvider);
    final session = sessionAsync.valueOrNull;
    final notifier = ref.read(authViewModelProvider.notifier);
    final isCentre = session?.role == ProviderRole.centre;
    final isClinician = session?.role == ProviderRole.clinician;
    final identity = session?.practitionerIdentity;
    final onboarding = ref.watch(partnerOnboardingProvider);
    final displayName = session?.displayName ?? 'Partner';
    final practitionerName =
        identity?.profession == 'doctor' ? 'Dr. $displayName' : displayName;
    final initials = session?.initials ?? 'P';
    final roleLabel = isCentre
        ? 'Homecare Centre Partner'
        : (isClinician
            ? (identity?.profession == 'physiotherapist' ? 'Physiotherapist' : 'Doctor')
            : 'Nurse');
    final qualification = identity?.qualification ?? '';

    return Scaffold(
      backgroundColor: AppColors.card,
      appBar: AppBar(
        backgroundColor: AppColors.card,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        leading: onBack != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
                onPressed: onBack,
              )
            : null,
        title: Text(
          isCentre ? 'Centre Profile' : (isClinician ? 'Clinician Profile' : 'Nurse Profile'),
          style: const TextStyle(
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: AppColors.primarySoft,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          initials,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isCentre ? displayName : practitionerName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink,
                              ),
                            ),
                            Text(
                              qualification.isEmpty ? roleLabel : '$roleLabel · $qualification',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (session != null) ...[
                    const SizedBox(height: 20),
                    isCentre
                        ? _CentreVerificationCard(
                            status: session.centreVerificationStatus,
                            onboarding: onboarding,
                            onAdvance: (next) => notifier.setCentreVerificationStatus(next),
                          )
                        : _NurseVerificationCard(
                            status: session.practitionerVerificationStatus,
                            onboarding: onboarding,
                            onAdvance: (next) => notifier.setPractitionerVerificationStatus(next),
                          ),
                    const SizedBox(height: 12),
                    _ApprovalPanel(session: session),
                    const SizedBox(height: 20),
                    const Text(
                      'Account',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink),
                    ),
                    const SizedBox(height: 10),
                    _SetupActionTile(
                      icon: Icons.storefront_outlined,
                      title: 'Public profile',
                      subtitle: 'What families see once ALLCURO approves you',
                      isComplete: false,
                      onTap: () => context.push(AppRoutes.publicProfile),
                    ),
                    const SizedBox(height: 8),
                    _SetupActionTile(
                      icon: Icons.account_balance_outlined,
                      title: 'Bank account & payouts',
                      subtitle: onboarding.bankAccount.isConfigured ? 'Added' : 'Not added',
                      isComplete: onboarding.bankAccount.isConfigured,
                      onTap: () => context.push(AppRoutes.bankAccount),
                    ),
                    const SizedBox(height: 8),
                    _SetupActionTile(
                      icon: Icons.swap_horiz_rounded,
                      title: 'Switch role',
                      subtitle: 'Nurse, doctor / physiotherapist or care centre',
                      isComplete: false,
                      onTap: () => _confirmSwitchRole(context, ref),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'Legal',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink),
                  ),
                  const SizedBox(height: 10),
                  _SetupActionTile(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy Policy',
                    subtitle: 'How we use and protect your data',
                    isComplete: false,
                    onTap: () => context.push(AppRoutes.privacy),
                  ),
                  const SizedBox(height: 8),
                  _SetupActionTile(
                    icon: Icons.description_outlined,
                    title: 'Terms & Conditions',
                    subtitle: 'Rules for partners and customers',
                    isComplete: false,
                    onTap: () => context.push(AppRoutes.terms),
                  ),
                  const SizedBox(height: 8),
                  _SetupActionTile(
                    icon: Icons.delete_outline_rounded,
                    title: 'Delete account',
                    subtitle: 'Permanently delete your account',
                    isComplete: false,
                    onTap: () => context.push(AppRoutes.deleteAccount),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () =>
                          ref.read(authViewModelProvider.notifier).logout(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.destructive,
                        side: const BorderSide(color: AppColors.destructive),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                      ),
                      child: const Text(
                        'Log out',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Same as the web portal: back to role selection; each role's progress is kept.
Future<void> _confirmSwitchRole(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Switch role?'),
      content: const Text("You'll go back to role selection. Your progress for each role is kept."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Switch role')),
      ],
    ),
  );
  if (ok == true) await ref.read(authViewModelProvider.notifier).clearRole();
}

/// Admin note (when changes were requested / suspended), what happens next,
/// "Edit public profile" and — while the partner may still move it —
/// "Submit for approval" (web: profile page verification card).
class _ApprovalPanel extends ConsumerStatefulWidget {
  final AuthSession session;

  const _ApprovalPanel({required this.session});

  @override
  ConsumerState<_ApprovalPanel> createState() => _ApprovalPanelState();
}

class _ApprovalPanelState extends ConsumerState<_ApprovalPanel> {
  bool _busy = false;

  Future<void> _submit() async {
    final isCentre = widget.session.role == ProviderRole.centre;
    setState(() => _busy = true);
    try {
      final onboarding = ref.read(partnerOnboardingProvider.notifier);
      await (isCentre ? onboarding.submitCentreForReview() : onboarding.submitNurseForReview());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Submitted for approval'), backgroundColor: AppColors.success),
        );
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: AppColors.destructive),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final isCentre = s.role == ProviderRole.centre;
    final verified = isCentre
        ? s.centreVerificationStatus == CentreVerificationStatus.verified
        : s.practitionerVerificationStatus == NurseVerificationStatus.verified;
    final inReview = isCentre
        ? s.centreVerificationStatus == CentreVerificationStatus.pendingReview ||
            s.centreVerificationStatus == CentreVerificationStatus.siteVisitScheduled
        : s.practitionerVerificationStatus == NurseVerificationStatus.underReview;
    final canSubmit = isCentre
        ? s.centreVerificationStatus == CentreVerificationStatus.onboarding || s.isRejected
        : s.practitionerVerificationStatus == NurseVerificationStatus.onboarding || s.isRejected;
    final text = verified
        ? 'Approved — families can see and book you.'
        : inReview
            ? 'Submitted. Our team reviews profiles within 2–4 working days.'
            : s.isSuspended
                ? 'Your profile is hidden from families. Contact support.'
                : 'Complete your public profile, then submit it for approval.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ((s.isRejected || s.isSuspended) && s.adminNote.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: s.isSuspended ? AppColors.sosRedSoft : AppColors.warningSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, size: 18, color: s.isSuspended ? AppColors.destructive : AppColors.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Note from ALLCURO: ', style: TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: s.adminNote),
                      ],
                    ),
                    style: const TextStyle(fontSize: 12, color: AppColors.ink, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground, height: 1.35)),
        const SizedBox(height: 10),
        PublicProfileButton(onTap: () => context.push(AppRoutes.publicProfile)),
        if (canSubmit) ...[
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: _busy ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.accentForeground,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
              elevation: 0,
            ),
            child: Text(
              _busy ? 'Submitting…' : 'Submit for approval',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color bg;

  const _StatusBadge({required this.label, required this.color, required this.bg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
    );
  }
}

class _NurseVerificationCard extends StatelessWidget {
  final NurseVerificationStatus status;
  final PartnerOnboardingState onboarding;
  final ValueChanged<NurseVerificationStatus> onAdvance;

  const _NurseVerificationCard({required this.status, required this.onboarding, required this.onAdvance});

  @override
  Widget build(BuildContext context) {
    final (label, color, bg) = switch (status) {
      NurseVerificationStatus.incomplete => ('Incomplete', AppColors.mutedForeground, AppColors.secondary),
      NurseVerificationStatus.onboarding => ('Setup in progress', AppColors.warning, AppColors.warningSoft),
      NurseVerificationStatus.underReview => ('Under review', AppColors.warning, AppColors.warningSoft),
      NurseVerificationStatus.verified => ('Verified', AppColors.success, AppColors.successSoft),
      NurseVerificationStatus.rejected => ('Changes requested', AppColors.warning, AppColors.warningSoft),
      NurseVerificationStatus.suspended => ('Suspended', AppColors.destructive, AppColors.sosRedSoft),
    };

    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Verification status', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
              _StatusBadge(label: label, color: color, bg: bg),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Add your bank details, then submit for ALLCURO review. The rest is optional.',
            style: TextStyle(fontSize: 12.5, color: AppColors.mutedForeground, height: 1.35),
          ),
          const SizedBox(height: 16),

          // Progressive Onboarding Action Links
          _SetupActionTile(
            icon: Icons.account_balance_outlined,
            title: 'Bank Account & Payout Setup',
            subtitle: 'Where your payouts will be sent',
            requirement: true,
            isComplete: onboarding.nurseBankDone,
            onTap: () => context.push(AppRoutes.bankAccount),
          ),
          const SizedBox(height: 8),
          _SetupActionTile(
            icon: Icons.folder_shared_outlined,
            title: 'Document Vault',
            subtitle: 'Registration, degree & medical fitness / TB report',
            requirement: false,
            isComplete: onboarding.nurseDocsDone,
            onTap: () => context.push('/nurse/documents'),
          ),
          const SizedBox(height: 8),
          _SetupActionTile(
            icon: Icons.psychology_outlined,
            title: 'Skills & Availability',
            requirement: false,
            subtitle: onboarding.nurseSkills.isEmpty ? 'The care you are experienced in' : onboarding.nurseSkills.join(', '),
            isComplete: onboarding.nurseSkillsDone,
            onTap: () => context.push('/nurse/availability'),
          ),

          if (AuthService.isDemo && status == NurseVerificationStatus.underReview) ...[
            const SizedBox(height: 14),
            TextButton(
              onPressed: () => onAdvance(NurseVerificationStatus.verified),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: const Text(
                'Demo: mark as verified',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.primary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CentreVerificationCard extends StatelessWidget {
  final CentreVerificationStatus status;
  final PartnerOnboardingState onboarding;
  final ValueChanged<CentreVerificationStatus> onAdvance;

  const _CentreVerificationCard({required this.status, required this.onboarding, required this.onAdvance});

  @override
  Widget build(BuildContext context) {
    final (label, color, bg) = switch (status) {
      CentreVerificationStatus.incomplete => ('Incomplete', AppColors.mutedForeground, AppColors.secondary),
      CentreVerificationStatus.onboarding => ('Setup in progress', AppColors.warning, AppColors.warningSoft),
      CentreVerificationStatus.pendingReview => ('Pending admin review', AppColors.warning, AppColors.warningSoft),
      CentreVerificationStatus.siteVisitScheduled => ('Site-visit scheduled', AppColors.warning, AppColors.warningSoft),
      CentreVerificationStatus.verified => ('Verified & live', AppColors.success, AppColors.successSoft),
      CentreVerificationStatus.rejected => ('Changes requested', AppColors.warning, AppColors.warningSoft),
      CentreVerificationStatus.suspended => ('Suspended', AppColors.destructive, AppColors.sosRedSoft),
    };
    final next = switch (status) {
      CentreVerificationStatus.onboarding => CentreVerificationStatus.siteVisitScheduled,
      CentreVerificationStatus.pendingReview => CentreVerificationStatus.siteVisitScheduled,
      CentreVerificationStatus.siteVisitScheduled => CentreVerificationStatus.verified,
      _ => null,
    };
    final nextLabel = switch (next) {
      CentreVerificationStatus.siteVisitScheduled => 'Demo: submit & schedule site visit',
      CentreVerificationStatus.verified => 'Demo: mark as verified & live',
      _ => null,
    };

    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Verification status', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
              _StatusBadge(label: label, color: color, bg: bg),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Complete facility compliance modules to make beds bookable for patients.',
            style: TextStyle(fontSize: 12.5, color: AppColors.mutedForeground, height: 1.35),
          ),
          const SizedBox(height: 16),

          // Centre Progressive Setup Tiles
          _SetupActionTile(
            icon: Icons.gavel_outlined,
            title: 'Compliance & Legal NOCs',
            subtitle: 'CEA, Fire Safety, Biomedical waste clearance',
            isComplete: onboarding.centreDocsDone,
            onTap: () => context.push('/centre/compliance'),
          ),
          const SizedBox(height: 8),
          _SetupActionTile(
            icon: Icons.people_outline_rounded,
            title: 'Staff Roster & Duty Nurses',
            subtitle: 'Manage nurse-to-patient staff ratios',
            isComplete: onboarding.centreStaffDone,
            onTap: () => context.push('/centre/staff'),
          ),
          const SizedBox(height: 8),
          _SetupActionTile(
            icon: Icons.hotel_outlined,
            title: 'Room Inventory & Pricing',
            subtitle: 'AC private rooms, packages and photos',
            isComplete: onboarding.centreRoomsDone,
            onTap: () => context.push('/centre/rooms'),
          ),
          const SizedBox(height: 8),
          _SetupActionTile(
            icon: Icons.storefront_outlined,
            title: 'Public Listing Management',
            subtitle: 'Facility amenities, photos and brochure',
            isComplete: false,
            onTap: () => context.push('/centre/listing'),
          ),

          if (AuthService.isDemo && next != null && nextLabel != null) ...[
            const SizedBox(height: 14),
            TextButton(
              onPressed: () => onAdvance(next),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: Text(
                nextLabel,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.primary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SetupActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isComplete;
  final VoidCallback onTap;

  /// true → "Required" tag, false → "Optional" tag, null → no tag.
  final bool? requirement;

  const _SetupActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isComplete,
    required this.onTap,
    this.requirement,
  });

  @override
  Widget build(BuildContext context) {
    return Tappable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.secondary.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: isComplete ? AppColors.primarySoft : AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(
                icon,
                size: 17,
                color: isComplete ? AppColors.primary : AppColors.mutedForeground,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  if (requirement case final req?)
                    TaggedSubtitle(
                      text: subtitle,
                      required: req,
                      style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground),
                    )
                  else
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              isComplete ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
              size: 18,
              color: isComplete ? AppColors.primary : AppColors.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}
