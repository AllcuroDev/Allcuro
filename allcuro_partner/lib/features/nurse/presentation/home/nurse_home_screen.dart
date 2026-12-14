import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/app_config.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/requirement_tag.dart';
import '../../../../core/ui/admin_note_card.dart';
import '../../../../core/ui/app_shell.dart';
import '../../../../core/ui/surface.dart';
import '../../../../core/ui/tappable.dart';
import '../../../../core/ui/tool_tile.dart';
import '../../../../core/verification_status.dart';
import '../../../auth/data/auth_service.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../../auth/presentation/onboarding_view_model.dart';
import '../../../identity/data/verified_identity.dart';
import '../../data/freelance_schedule.dart';
import '../../data/models/nurse_visit_model.dart';
import '../../../sos/presentation/sos_sheet.dart';
import '../visits/visit_card.dart';
import '../requests/visit_map_card.dart';
import 'nurse_home_view_model.dart';

class NurseHomeScreen extends ConsumerWidget {
  final ValueChanged<int> onTabSelected;
  final VoidCallback onProfileTap;
  final VoidCallback onSeeAllRequests;
  final VoidCallback onSeeSchedule;
  final void Function(String visitId) onOpenRequest;
  final VoidCallback onOpenAvailability;
  final VoidCallback onOpenEarnings;
  final VoidCallback onOpenTraining;
  final VoidCallback onOpenRatings;
  final VoidCallback onOpenDocuments;
  final VoidCallback onOpenReferral;
  final VoidCallback onOpenSupport;
  final VoidCallback onOpenBankAccount;
  final VoidCallback onOpenPublicProfile;

  const NurseHomeScreen({
    super.key,
    required this.onTabSelected,
    required this.onProfileTap,
    required this.onSeeAllRequests,
    required this.onSeeSchedule,
    required this.onOpenRequest,
    required this.onOpenAvailability,
    required this.onOpenEarnings,
    required this.onOpenTraining,
    required this.onOpenRatings,
    required this.onOpenDocuments,
    required this.onOpenReferral,
    required this.onOpenSupport,
    required this.onOpenBankAccount,
    required this.onOpenPublicProfile,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(nurseHomeViewModelProvider);
    final session = ref.watch(authViewModelProvider).valueOrNull;
    final onboardingState = ref.watch(partnerOnboardingProvider);
    final status = session?.practitionerVerificationStatus ?? NurseVerificationStatus.incomplete;
    final identity = session?.practitionerIdentity;
    final name = session?.displayName ?? 'Partner';

    return ProviderShell(
      role: session?.role ?? ProviderRole.nurse,
      currentIndex: 0,
      onTabSelected: onTabSelected,
      onProfileTap: onProfileTap,
      initials: session?.initials ?? 'P',
      child: summary.when(
        data: (data) => _NurseHomeContent(
          status: status,
          adminNote: session?.adminNote ?? '',
          name: name,
          identity: identity,
          onboardingState: onboardingState,
          summary: data,
          onSeeAllRequests: onSeeAllRequests,
          onSeeSchedule: onSeeSchedule,
          onOpenRequest: onOpenRequest,
          onOpenAvailability: onOpenAvailability,
          onOpenEarnings: onOpenEarnings,
          onOpenTraining: onOpenTraining,
          onOpenRatings: onOpenRatings,
          onOpenDocuments: onOpenDocuments,
          onOpenReferral: onOpenReferral,
          onOpenSupport: onOpenSupport,
          onOpenBankAccount: onOpenBankAccount,
          onOpenPublicProfile: onOpenPublicProfile,
        ),
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
        error: (error, _) => Center(child: Text('Could not load dashboard: $error')),
      ),
    );
  }
}

class _NurseHomeContent extends ConsumerWidget {
  final NurseVerificationStatus status;
  final String adminNote;
  final String name;
  final VerifiedIdentity? identity;
  final PartnerOnboardingState onboardingState;
  final NurseHomeSummary summary;
  final VoidCallback onSeeAllRequests;
  final VoidCallback onSeeSchedule;
  final void Function(String visitId) onOpenRequest;
  final VoidCallback onOpenAvailability;
  final VoidCallback onOpenEarnings;
  final VoidCallback onOpenTraining;
  final VoidCallback onOpenRatings;
  final VoidCallback onOpenDocuments;
  final VoidCallback onOpenReferral;
  final VoidCallback onOpenSupport;
  final VoidCallback onOpenBankAccount;
  final VoidCallback onOpenPublicProfile;

  const _NurseHomeContent({
    required this.status,
    required this.adminNote,
    required this.name,
    required this.identity,
    required this.onboardingState,
    required this.summary,
    required this.onSeeAllRequests,
    required this.onSeeSchedule,
    required this.onOpenRequest,
    required this.onOpenAvailability,
    required this.onOpenEarnings,
    required this.onOpenTraining,
    required this.onOpenRatings,
    required this.onOpenDocuments,
    required this.onOpenReferral,
    required this.onOpenSupport,
    required this.onOpenBankAccount,
    required this.onOpenPublicProfile,
  });

  /// SOS from the dashboard: tied to the visit in progress, if any.
  void _showEmergencySosDialog(BuildContext context) {
    final visit = summary.currentVisit;
    showSosSheet(context, orderId: visit != null && visit.status.sharesLocation ? visit.id : null);
  }

  void _showPoliceConsentDialog(BuildContext context, WidgetRef ref, bool current) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Police background check'),
        content: const Text(
          'I consent to ALLCURO running a police background verification using my verified identity '
          'before my profile goes live.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(partnerOnboardingProvider.notifier).setNursePoliceConsent(false);
              Navigator.pop(ctx);
            },
            child: Text(current ? 'Withdraw' : 'Not now'),
          ),
          ElevatedButton(
            onPressed: () {
              ref.read(partnerOnboardingProvider.notifier).setNursePoliceConsent(true);
              Navigator.pop(ctx);
            },
            child: const Text('I consent'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isVerified = status == NurseVerificationStatus.verified;
    final isUnderReview = status == NurseVerificationStatus.underReview;
    final isRejected = status == NurseVerificationStatus.rejected;
    final isSuspended = status == NurseVerificationStatus.suspended;
    final activeVisit = summary.currentVisit;
    // Full-time partners are rostered by ALLCURO: no duty switch or date picker.
    final fullTime =
        ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.engagement)) == PartnerEngagement.fullTime;
    final nextFree = nextAvailable(ref.watch(freelanceAvailabilityProvider));
    final city = ref.watch(partnerCityProvider).valueOrNull;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // ========================================================
        // 1. TOP HEADER & DUTY SWITCH BAR
        // ========================================================
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Good morning,',
                        style: TextStyle(fontSize: 13, color: AppColors.mutedForeground),
                      ),
                      Text(
                        name,
                        style: appHeadingStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                      ),
                    ],
                  ),
                  // Emergency Panic SOS Button
                  Tappable(
                    onTap: () => _showEmergencySosDialog(context),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppColors.sosRed,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.sosRed.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.emergency, color: Colors.white, size: 15),
                          SizedBox(width: 4),
                          Text(
                            'SOS',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Duty Status & Shift Timing Quick Toggle
              if (isVerified && !fullTime)
                _DutyStatusQuickBar(
                  isOnDuty: summary.isOnDuty,
                  shiftTiming: nextFree == null ? 'No times set — families can’t book you' : 'Available: $nextFree',
                  onToggleDuty: (val) {
                    ref.read(nurseHomeViewModelProvider.notifier).toggleDutyStatus(val);
                  },
                  onTapTiming: onOpenAvailability,
                ),
            ],
          ),
        ),

        // ========================================================
        // STAGE 1: ONBOARDING & ACTIVATION HUB (INCOMPLETE ONLY)
        // (Excluded from daily view when verified)
        // ========================================================
        // Families are matched by city, and freelancers are bookable only in their times.
        if (isVerified && city != null && city.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: _SetupNudge(
              icon: Icons.location_city_outlined,
              title: 'Add your city',
              message: 'Families only see partners in their own city. Add yours so they can find you.',
              action: 'Edit profile',
              onTap: onOpenPublicProfile,
            ),
          ),
        if (isVerified && !fullTime && nextFree == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: _SetupNudge(
              icon: Icons.event_available_outlined,
              title: 'Set when you’re available',
              message: 'Families can book you only during the times you set, e.g. today 12:00 PM – 9:00 PM.',
              action: 'Set times',
              onTap: onOpenAvailability,
            ),
          ),
        if (isRejected || isSuspended)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: AdminNoteCard(
              suspended: isSuspended,
              note: adminNote,
              action: PublicProfileButton(onTap: onOpenPublicProfile),
            ),
          ),
        if (!isVerified && !isUnderReview) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: _NurseSetupHub(
              onboarding: onboardingState,
              // Partners may resubmit after a rejection; a suspension is ALLCURO's to lift.
              resubmit: isRejected,
              canSubmitStatus: !isSuspended,
              identity: identity,
              onOpenDocuments: onOpenDocuments,
              onOpenBankAccount: onOpenBankAccount,
              onOpenAvailability: onOpenAvailability,
              onPoliceConsent: () => _showPoliceConsentDialog(context, ref, onboardingState.nursePoliceDone),
              onSubmitForReview: () async {
                try {
                  await ref.read(partnerOnboardingProvider.notifier).submitNurseForReview();
                } on Object catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('$e'), backgroundColor: AppColors.destructive),
                    );
                  }
                  return;
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Profile submitted. ALLCURO will review it and let you know.'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              },
            ),
          ),
        ],

        // ========================================================
        // STAGE 2: UNDER REVIEW BANNER
        // ========================================================
        if (isUnderReview) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: _NurseUnderReviewCard(
              onboarding: onboardingState,
              onOpenPublicProfile: onOpenPublicProfile,
              onAdvanceToVerified: () {
                ref.read(authViewModelProvider.notifier).setPractitionerVerificationStatus(
                      NurseVerificationStatus.verified,
                    );
              },
            ),
          ),
        ],

        // ========================================================
        // STAGE 3: ACTIONABLE PRIORITY DASHBOARD (VERIFIED)
        // ========================================================
        if (isVerified) ...[
          // Priority Actionable Task Card (Urban Clap style)
          if (activeVisit != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: _ActiveVisitActionCard(
                visit: activeVisit,
                onOpenExecution: () => onOpenRequest(activeVisit.id),
              ),
            ),

          // Stat Cards (Coral / soft amber highlights)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: _StatCard(
                    label: 'Upcoming visits',
                    value: '${summary.upcomingCount}',
                    color: AppColors.coral,
                    bg: AppColors.coralSoft,
                    badge: summary.upcomingCount > 0 ? 'Assigned' : 'None yet',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    label: 'Visits completed',
                    value: '${summary.completedCount}',
                    color: AppColors.primary,
                    bg: AppColors.primarySoft,
                    badge: summary.completedCount > 0 ? 'Done' : 'None yet',
                  ),
                ),
              ],
            ),
          ),

          // Assigned visits
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Assigned to you',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink),
                  ),
                ),
                Tappable(
                  onTap: onSeeSchedule,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'View schedule',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: summary.previewVisits.isEmpty
                ? Surface(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      activeVisit == null
                          ? 'No visits assigned yet. When ALLCURO assigns you a visit it appears here right away.'
                          : 'No other visits assigned right now.',
                      style: const TextStyle(color: AppColors.mutedForeground),
                    ),
                  )
                : Column(
                    children: [
                      for (final v in summary.previewVisits)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: VisitCard(visit: v, onTap: () => onOpenRequest(v.id)),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(onPressed: onSeeAllRequests, child: const Text('See all')),
                      ),
                    ],
                  ),
          ),
        ],

        // ========================================================
        // 4. NURSING TOOLS & PRACTICE GRID
        // ========================================================
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Text(
            isVerified ? 'Nursing Tools & Practice' : 'Setup Modules',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.82,
            children: [
              ToolTile(
                icon: fullTime ? Icons.workspace_premium_outlined : Icons.event_available_outlined,
                label: fullTime ? 'Skills & Roster' : 'My Availability',
                onTap: onOpenAvailability,
              ),
              ToolTile(icon: Icons.analytics_outlined, label: 'Performance', onTap: onOpenRatings),
              ToolTile(icon: Icons.account_balance_outlined, label: 'Bank Payout', onTap: onOpenBankAccount),
              ToolTile(icon: Icons.payments_outlined, label: 'Earnings', onTap: onOpenEarnings),
              ToolTile(icon: Icons.folder_outlined, label: 'Documents', onTap: onOpenDocuments),
              ToolTile(icon: Icons.school_outlined, label: 'Training', onTap: onOpenTraining),
              ToolTile(icon: Icons.card_giftcard_outlined, label: 'Referral', onTap: onOpenReferral),
              ToolTile(icon: Icons.support_agent_outlined, label: '24x7 SOS', onTap: onOpenSupport),
            ],
          ),
        ),
      ],
    );
  }
}

class _DutyStatusQuickBar extends StatelessWidget {
  final bool isOnDuty;
  final String shiftTiming;
  final ValueChanged<bool> onToggleDuty;
  final VoidCallback onTapTiming;

  const _DutyStatusQuickBar({
    required this.isOnDuty,
    required this.shiftTiming,
    required this.onToggleDuty,
    required this.onTapTiming,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isOnDuty ? AppColors.successSoft.withValues(alpha: 0.7) : AppColors.secondary,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: isOnDuty ? AppColors.success.withValues(alpha: 0.4) : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: isOnDuty ? AppColors.success : AppColors.mutedForeground,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isOnDuty ? 'TAKING VISITS' : 'PAUSED',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isOnDuty ? AppColors.success : AppColors.mutedForeground,
                  ),
                ),
                InkWell(
                  onTap: onTapTiming,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          shiftTiming,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: AppColors.ink, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.edit_outlined, size: 12, color: AppColors.primary),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: isOnDuty,
            onChanged: onToggleDuty,
            activeTrackColor: AppColors.success,
          ),
        ],
      ),
    );
  }
}

class _ActiveVisitActionCard extends StatelessWidget {
  final NurseVisit visit;
  final VoidCallback onOpenExecution;

  const _ActiveVisitActionCard({
    required this.visit,
    required this.onOpenExecution,
  });

  @override
  Widget build(BuildContext context) {
    final badge = switch (visit.status) {
      VisitStatus.inProgress => 'VISIT IN PROGRESS',
      VisitStatus.arrived => 'ARRIVED AT LOCATION',
      VisitStatus.enRoute => 'ON THE WAY',
      _ => 'NEXT ASSIGNED VISIT',
    };

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        border: Border.all(color: AppColors.coral.withValues(alpha: 0.4), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.coral.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.coralSoft,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColors.coral,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: AppColors.coral,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                visit.code,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.person_pin_circle_outlined, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [visit.displayPatientName, if (visit.patientSummary.isNotEmpty) '(${visit.patientSummary})'].join(' '),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      visit.title,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.coral),
                    ),
                    Text(
                      [if (visit.area.isNotEmpty) visit.area, if (visit.slot.isNotEmpty) visit.slot].join(' · '),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => openDirections(context, visit),
                  icon: const Icon(Icons.navigation_outlined, size: 14),
                  label: const Text('Maps', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                // Partners never get the family's number: questions go through the care desk.
                child: OutlinedButton.icon(
                  onPressed: () => callNumber(context, AppConfig.careDeskPhone),
                  icon: const Icon(Icons.support_agent, size: 14),
                  label: const Text('ALLCURO', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.ink,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: onOpenExecution,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(
                    switch (visit.status) {
                      VisitStatus.inProgress => 'Visit report',
                      VisitStatus.assigned => 'Start travel',
                      _ => 'Open visit',
                    },
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final Color bg;
  final String badge;

  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
    required this.bg,
    required this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                value,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  badge,
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _NurseSetupHub extends StatelessWidget {
  final PartnerOnboardingState onboarding;
  final VerifiedIdentity? identity;
  final VoidCallback onOpenDocuments;
  final VoidCallback onOpenBankAccount;
  final VoidCallback onOpenAvailability;
  final VoidCallback onSubmitForReview;
  final bool resubmit;
  final bool canSubmitStatus;

  const _NurseSetupHub({
    required this.onboarding,
    this.resubmit = false,
    this.canSubmitStatus = true,
    required this.identity,
    required this.onOpenDocuments,
    required this.onOpenBankAccount,
    required this.onOpenAvailability,
    required this.onSubmitForReview,
    required this.onPoliceConsent,
  });

  final VoidCallback onPoliceConsent;

  @override
  Widget build(BuildContext context) {
    final completedCount = onboarding.nurseCompletedStepsCount;
    final percentage = (onboarding.nurseCompletionPercentage * 100).toInt();
    final canSubmit = canSubmitStatus && onboarding.canSubmitNurseForReview;

    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.assignment_turned_in_outlined, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Profile & KYC Activation',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  '$completedCount of ${PartnerOnboardingState.nurseStepCount} Done ($percentage%)',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: onboarding.nurseCompletionPercentage,
              minHeight: 7,
              backgroundColor: AppColors.secondary,
              valueColor: const AlwaysStoppedAnimation(AppColors.primary),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            identity == null
                ? 'Add your bank details, then submit your profile for ALLCURO review. Everything else is optional.'
                : 'Your identity is verified. Add your bank details, then submit for ALLCURO review. Everything else is optional.',
            style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground, height: 1.35),
          ),
          const SizedBox(height: 14),

          _NurseCheckTile(
            stepNumber: 1,
            title: 'Identity & Basic Profile',
            subtitle: identity == null
                ? 'Aadhaar & registration verification pending'
                : 'Aadhaar & ${identity!.registrationLabel} ${identity!.registrationNumber} added at sign-up',
            isComplete: onboarding.nurseProfileDone && identity != null,
            statusLabel: identity == null ? 'Pending' : 'Verified',
            onTap: () {},
          ),
          const SizedBox(height: 8),
          _NurseCheckTile(
            stepNumber: 2,
            title: 'Bank Account & Payout Setup',
            subtitle: 'Payouts straight to your bank account',
            isComplete: onboarding.nurseBankDone,
            statusLabel: onboarding.nurseBankDone ? 'Configured' : 'Add Bank Info',
            onTap: onOpenBankAccount,
          ),
          const SizedBox(height: 8),
          _NurseCheckTile(
            stepNumber: 3,
            title: 'Documents & Certificates',
            subtitle: 'Registration, degree & medical fitness / TB report',
            optional: true,
            isComplete: onboarding.nurseDocsDone,
            statusLabel: onboarding.nurseDocsDone ? 'Uploaded' : 'Add',
            onTap: onOpenDocuments,
          ),
          const SizedBox(height: 8),
          _NurseCheckTile(
            stepNumber: 4,
            title: 'Skills, Availability & Rates',
            subtitle: onboarding.nurseSkills.isEmpty
                ? 'Your skills, free times and daily rate'
                : '${onboarding.nurseSkills.length} skills selected'
                    '${onboarding.nurseDailyRate > 0 ? ' · ₹${onboarding.nurseDailyRate.toInt()}/day' : ''}',
            optional: true,
            isComplete: onboarding.nurseSkillsDone,
            statusLabel: onboarding.nurseSkillsDone ? 'Configured' : 'Add',
            onTap: onOpenAvailability,
          ),
          const SizedBox(height: 8),
          _NurseCheckTile(
            stepNumber: 5,
            title: 'Police Verification',
            subtitle: 'Background check using your verified Aadhaar',
            optional: true,
            isComplete: onboarding.nursePoliceDone,
            statusLabel: onboarding.nursePoliceDone ? 'Consented' : 'Add',
            onTap: onPoliceConsent,
          ),
          const SizedBox(height: 16),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: canSubmit ? onSubmitForReview : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentForeground,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                elevation: 0,
              ),
              child: Text(
                resubmit ? 'Resubmit Profile for Admin Verification' : 'Submit Profile for Admin Verification',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NurseUnderReviewCard extends StatelessWidget {
  final PartnerOnboardingState onboarding;
  final VoidCallback onAdvanceToVerified;
  final VoidCallback onOpenPublicProfile;

  const _NurseUnderReviewCard({
    required this.onboarding,
    required this.onAdvanceToVerified,
    required this.onOpenPublicProfile,
  });

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shield_outlined, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Profile Under Verification',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.warningSoft,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: const Text(
                  'Under Review',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.warning),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Your profile has been submitted. ALLCURO will review your certificates and run the background check, '
            "then let you know. You'll start receiving visit requests once you're approved.",
            style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground, height: 1.35),
          ),
          const SizedBox(height: 14),
          const _AuditStepRow(title: 'Profile & documents submitted', isDone: true, time: 'Submitted'),
          _AuditStepRow(
            title: 'Registration & documents review',
            isDone: false,
            time: 'Awaiting ALLCURO review',
          ),
          _AuditStepRow(
            title: 'Police background verification',
            isDone: false,
            time: onboarding.nursePoliceDone ? 'Consent given · awaiting check' : 'Optional · not requested',
          ),
          const _AuditStepRow(title: 'Approval & visit matching', isDone: false, time: 'Awaiting ALLCURO review'),
          const SizedBox(height: 6),
          PublicProfileButton(onTap: onOpenPublicProfile),
          if (AuthService.isDemo) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.secondary,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Demo build only: simulate admin approval.',
                    style: TextStyle(fontSize: 11, color: AppColors.mutedForeground),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onAdvanceToVerified,
                  style: TextButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.primaryForeground,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                  ),
                  child: const Text('Approve & Go Live', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
          ],
        ],
      ),
    );
  }
}

class _AuditStepRow extends StatelessWidget {
  final String title;
  final bool isDone;
  final String time;

  const _AuditStepRow({required this.title, required this.isDone, required this.time});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 14,
              color: isDone ? AppColors.success : AppColors.mutedForeground,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: isDone ? FontWeight.w700 : FontWeight.w500,
                    color: isDone ? AppColors.ink : AppColors.mutedForeground,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  time,
                  style: const TextStyle(fontSize: 10, color: AppColors.mutedForeground, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NurseCheckTile extends StatelessWidget {
  final int stepNumber;
  final String title;
  final String subtitle;
  final bool isComplete;
  final String statusLabel;
  final VoidCallback onTap;

  /// Not needed to submit: shown without the "to do" warning tint.
  final bool optional;

  const _NurseCheckTile({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
    required this.isComplete,
    required this.statusLabel,
    required this.onTap,
    this.optional = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tappable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: isComplete ? AppColors.card : AppColors.secondary.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: isComplete || optional ? AppColors.border : AppColors.warning.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isComplete
                    ? AppColors.successSoft
                    : optional
                    ? AppColors.secondary
                    : AppColors.warningSoft,
                shape: BoxShape.circle,
              ),
              child: isComplete
                  ? const Icon(Icons.check_rounded, size: 13, color: AppColors.success)
                  : Text(
                      '$stepNumber',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: optional ? AppColors.mutedForeground : AppColors.warning,
                      ),
                    ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  TaggedSubtitle(
                    text: subtitle,
                    required: !optional,
                    style: const TextStyle(fontSize: 10.5, color: AppColors.mutedForeground),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: isComplete ? AppColors.successSoft : AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: isComplete ? AppColors.success : AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right_rounded, size: 15, color: AppColors.mutedForeground),
          ],
        ),
      ),
    );
  }
}

/// A one-line "finish this to get bookings" card on home.
class _SetupNudge extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String action;
  final VoidCallback onTap;

  const _SetupNudge({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(color: AppColors.amberSoft, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: AppColors.warning),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink)),
                const SizedBox(height: 2),
                Text(message, style: const TextStyle(fontSize: 11.5, height: 1.35, color: AppColors.mutedForeground)),
              ],
            ),
          ),
          TextButton(onPressed: onTap, child: Text(action, style: const TextStyle(fontWeight: FontWeight.w800))),
        ],
      ),
    );
  }
}
