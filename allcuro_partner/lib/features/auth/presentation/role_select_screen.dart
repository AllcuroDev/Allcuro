import 'package:flutter/material.dart';

import '../../../core/provider_role.dart';
import '../../../core/theme/app_theme.dart';

/// First screen after login/signup — decides which half of the app the
/// signed-in account sees. In the real app this should probably be
/// remembered (from the account record) rather than asked every launch;
/// this screen is here for the case where one account can act as either
/// (or for onboarding a brand-new partner account).
class RoleSelectScreen extends StatelessWidget {
  /// The role, plus doctor / physiotherapist for [ProviderRole.clinician].
  final void Function(ProviderRole role, ClinicianProfession? profession) onSelect;

  const RoleSelectScreen({super.key, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.primaryForeground.withValues(alpha: 0.75);
    return Scaffold(
      backgroundColor: AppColors.primaryDeep,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: AppColors.gradientPrimary),
        child: SafeArea(
          // Compact header, then the four roles as a list that fits one screen.
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      child: Image.asset('assets/brand/logo.png', width: 36, height: 36),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'ALLCURO PARTNER',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.2,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'How will you work with us?',
                  style: appHeadingStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: -0.4,
                    color: AppColors.primaryForeground,
                  ),
                ),
                const SizedBox(height: 6),
                Text('I am a… pick one to start your verification.', style: TextStyle(fontSize: 13.5, color: muted)),
                const SizedBox(height: 16),
                Column(
                  children: [
                    BrandChoiceCard(
                      compact: true,
                      icon: Icons.medical_services_outlined,
                      title: 'Nurse',
                      description: 'Verified with your NUID or State Nursing Council registration',
                      onTap: () => onSelect(ProviderRole.nurse, null),
                    ),
                    const SizedBox(height: 8),
                    BrandChoiceCard(
                      compact: true,
                      icon: Icons.medical_information_outlined,
                      title: 'Doctor',
                      description: 'Verified with your NMC / State Medical Council registration',
                      onTap: () => onSelect(ProviderRole.clinician, ClinicianProfession.doctor),
                    ),
                    const SizedBox(height: 8),
                    BrandChoiceCard(
                      compact: true,
                      icon: Icons.accessibility_new_rounded,
                      title: 'Physiotherapist',
                      description: 'Verified with your physiotherapy registration certificate',
                      onTap: () => onSelect(ProviderRole.clinician, ClinicianProfession.physiotherapist),
                    ),
                    const SizedBox(height: 8),
                    BrandChoiceCard(
                      compact: true,
                      icon: Icons.apartment_rounded,
                      title: 'Care Centre',
                      description: 'List your rooms & beds and receive admissions from families',
                      onTap: () => onSelect(ProviderRole.centre, null),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable option on the dark brand screens (role, freelance / full-time).
class BrandChoiceCard extends StatelessWidget {
  final IconData icon;

  /// Small label above the title, e.g. "FULL-TIME".
  final String? tag;
  final String title;
  final String description;
  final VoidCallback onTap;

  /// Tighter list row (role select), so all four roles fit one screen.
  final bool compact;

  const BrandChoiceCard({
    super.key,
    this.tag,
    this.compact = false,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.xxl),
      side: BorderSide(
        color: AppColors.primaryForeground.withValues(alpha: 0.25),
      ),
    );
    return Material(
      color: AppColors.primaryForeground.withValues(alpha: 0.08),
      shape: shape,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(
          padding: EdgeInsets.all(compact ? 14 : 20),
          child: Row(
            crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              Container(
                width: compact ? 40 : 44,
                height: compact ? 40 : 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primaryForeground.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(icon, size: 22, color: AppColors.primaryForeground),
              ),
              SizedBox(width: compact ? 14 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tag != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primaryForeground.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          tag!.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: AppColors.primaryForeground,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: compact ? 16 : 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                    SizedBox(height: compact ? 2 : 4),
                    Text(
                      description,
                      maxLines: compact ? 2 : null,
                      overflow: compact ? TextOverflow.ellipsis : null,
                      style: TextStyle(
                        fontSize: compact ? 12.5 : 13,
                        height: 1.35,
                        color: AppColors.primaryForeground.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.primaryForeground.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
