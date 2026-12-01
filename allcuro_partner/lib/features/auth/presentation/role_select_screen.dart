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
          // One screen, no scrolling: the header is compact and the four roles
          // share the remaining height as a 2 × 2 grid.
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      child: Image.asset('assets/brand/logo.png', width: 44, height: 44),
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
                const SizedBox(height: 20),
                Text(
                  'How will you work with us?',
                  style: appHeadingStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: -0.4,
                    color: AppColors.primaryForeground,
                  ),
                ),
                const SizedBox(height: 6),
                Text('I am a… pick one to start your verification.', style: TextStyle(fontSize: 13.5, color: muted)),
                const SizedBox(height: 18),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _RoleTile(
                                icon: Icons.medical_services_outlined,
                                title: 'Nurse',
                                description: 'NUID or Nursing Council',
                                onTap: () => onSelect(ProviderRole.nurse, null),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _RoleTile(
                                icon: Icons.medical_information_outlined,
                                title: 'Doctor',
                                description: 'NMC registered',
                                onTap: () => onSelect(ProviderRole.clinician, ClinicianProfession.doctor),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _RoleTile(
                                icon: Icons.accessibility_new_rounded,
                                title: 'Physiotherapist',
                                description: 'Certificate verified',
                                onTap: () => onSelect(ProviderRole.clinician, ClinicianProfession.physiotherapist),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _RoleTile(
                                icon: Icons.apartment_rounded,
                                title: 'Care Centre',
                                description: 'Rooms & beds for families',
                                onTap: () => onSelect(ProviderRole.centre, null),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One role in the 2 × 2 grid: icon, name and a one-line hint.
class _RoleTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _RoleTile({required this.icon, required this.title, required this.description, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.xxl),
      side: BorderSide(color: AppColors.primaryForeground.withValues(alpha: 0.25)),
    );
    return Material(
      color: AppColors.primaryForeground.withValues(alpha: 0.08),
      shape: shape,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primaryForeground.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(icon, size: 22, color: AppColors.primaryForeground),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primaryForeground),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.3,
                  color: AppColors.primaryForeground.withValues(alpha: 0.75),
                ),
              ),
            ],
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

  const BrandChoiceCard({
    super.key,
    this.tag,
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
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primaryForeground.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(icon, size: 22, color: AppColors.primaryForeground),
              ),
              const SizedBox(width: 16),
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
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 13,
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
