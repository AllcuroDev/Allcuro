import 'package:flutter/material.dart';

import '../../../core/provider_role.dart';
import '../../../core/theme/app_theme.dart';
import 'role_select_screen.dart';

/// Right after a nurse / doctor / physiotherapist picks their role: do they
/// want to work freelance (pick the requests they like) or full-time (on
/// ALLCURO's roster)? Then on to KYC. Centres skip this.
class EngagementSelectScreen extends StatelessWidget {
  /// "Nurse", "Doctor"… — shown in the heading.
  final String roleLabel;
  final ValueChanged<PartnerEngagement> onSelect;

  /// Back to the role screen.
  final VoidCallback onBack;

  const EngagementSelectScreen({super.key, required this.roleLabel, required this.onSelect, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.primaryForeground.withValues(alpha: 0.75);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack();
      },
      child: Scaffold(
        backgroundColor: AppColors.primaryDeep,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: AppColors.gradientPrimary),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    onPressed: onBack,
                    tooltip: 'Change role',
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.primaryForeground.withValues(alpha: 0.12),
                      foregroundColor: AppColors.primaryForeground,
                    ),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'SIGNING UP AS A ${roleLabel.toUpperCase()}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      color: AppColors.primaryForeground,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'How do you want\nto work?',
                    style: appHeadingStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      letterSpacing: -0.5,
                      color: AppColors.primaryForeground,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Next you will verify your registration and Aadhaar. You can ask ALLCURO to switch this later.',
                    style: TextStyle(fontSize: 14, height: 1.4, color: muted),
                  ),
                  const SizedBox(height: 32),
                  BrandChoiceCard(
                    icon: Icons.badge_outlined,
                    tag: 'Full-time',
                    title: 'Work Full-Time with ALLCURO',
                    description: 'Stable income · Dedicated monthly role with full benefits',
                    onTap: () => onSelect(PartnerEngagement.fullTime),
                  ),
                  const SizedBox(height: 16),
                  BrandChoiceCard(
                    icon: Icons.event_available_outlined,
                    tag: 'Freelance',
                    title: 'Earn Per Visit with ALLCURO',
                    description: 'Block your dates in advance · Accept nearby visits · Get paid per trip',
                    onTap: () => onSelect(PartnerEngagement.freelance),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
