import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/app_config.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../auth/presentation/auth_view_model.dart';

/// Nurse's referral screen, pushed from the "More tools" grid. Like the web
/// portal, "Share invite" sends the partner sign-up link (via WhatsApp, which
/// opens the share flow). There's no referral programme backend yet, so no
/// codes are issued and the referrals list stays empty.
class ReferralScreen extends ConsumerWidget {
  final VoidCallback onBack;

  const ReferralScreen({super.key, required this.onBack});

  Future<void> _share(BuildContext context) async {
    final message = 'Join ALLCURO as a home care partner: ${AppConfig.partnerSignupUrl}';
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open WhatsApp. Share this link: ${AppConfig.partnerSignupUrl}')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
    final noun = role == ProviderRole.clinician ? 'clinician' : 'nurse';
    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Refer a $noun',
              subtitle: 'Invite colleagues to join ALLCURO',
              onBack: onBack,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  Surface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(
                          'Know a $noun who’d be a good fit? Send them the partner sign-up link.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, color: AppColors.mutedForeground, height: 1.35),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () => _share(context),
                            icon: const Icon(Icons.card_giftcard_outlined, size: 18),
                            label: const Text('Share invite', style: TextStyle(fontWeight: FontWeight.w800)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.accentForeground,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                              elevation: 0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Your referrals',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                  const EmptyState(
                    icon: Icons.people_outline_rounded,
                    title: 'No referrals yet',
                    message: 'Colleagues who join through your invite will be listed here.',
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
