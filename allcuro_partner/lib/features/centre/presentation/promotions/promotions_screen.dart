import 'package:flutter/material.dart';

import '../../../../core/network/partner_remote.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';

/// A discount campaign option (reference content).
class _Campaign {
  /// Same ids as the web portal (`centre/data.ts` CAMPAIGNS).
  final String id;
  final String name;
  final String description;

  const _Campaign({required this.id, required this.name, required this.description});
}

const _campaigns = <_Campaign>[
  _Campaign(
    id: 'first-booking',
    name: '10% off first booking',
    description: 'Applies automatically to a family\'s first placement.',
  ),
  _Campaign(id: 'free-assessment', name: 'Free assessment visit', description: 'Waive the initial in-home assessment fee.'),
  _Campaign(id: 'referral', name: 'Referral bonus', description: 'Discount for families referred by an existing client.'),
];

/// Promotions & paid visibility, pushed from the centre home tools grid.
/// Promotions aren't live yet: the toggles record the centre's interest on its
/// partner row (`details.promotionInterest`, same shape as the web portal) so
/// ALLCURO can follow up. Nothing is billed or activated.
class PromotionsScreen extends StatefulWidget {
  final VoidCallback onBack;

  const PromotionsScreen({super.key, required this.onBack});

  @override
  State<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends State<PromotionsScreen> {
  bool _featured = false;
  Map<String, bool> _campaignEnabled = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final row = await PartnerRemote.fetch(ProviderRole.centre);
    final details = (row?['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    final interest = (details['promotionInterest'] as Map?)?.cast<String, dynamic>() ?? const {};
    final campaigns = (interest['campaigns'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (!mounted) return;
    setState(() {
      _featured = interest['featured'] == true;
      _campaignEnabled = {for (final e in campaigns.entries) e.key: e.value == true};
    });
  }

  void _persist() {
    PartnerRemote.saveQuietly(
      ProviderRole.centre,
      details: {
        'promotionInterest': {'featured': _featured, 'campaigns': _campaignEnabled},
      },
    );
  }

  void _toast(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Promotions',
              subtitle: 'Opt into paid visibility and discount campaigns',
              onBack: widget.onBack,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  Surface(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Featured placement',
                                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Appear at the top of search results in your area. ALLCURO confirms pricing before anything is billed.',
                                style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.mutedForeground),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Switch(
                          value: _featured,
                          activeThumbColor: AppColors.primary,
                          onChanged: (v) {
                            setState(() => _featured = v);
                            _persist();
                            _toast(
                              v
                                  ? 'Noted — ALLCURO will contact you about featured placement.'
                                  : 'Featured placement interest removed',
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'Discount campaigns',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < _campaigns.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _CampaignRow(
                        campaign: _campaigns[i],
                        enabled: _campaignEnabled[_campaigns[i].id] ?? false,
                        onChanged: (v) {
                          setState(() => _campaignEnabled = {..._campaignEnabled, _campaigns[i].id: v});
                          _persist();
                          _toast(v ? 'Noted your interest in “${_campaigns[i].name}”' : 'Removed “${_campaigns[i].name}”');
                        },
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Campaign results',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  const EmptyState(
                    message: 'No campaign results yet. Views and bookings from promotions will appear here once a campaign runs.',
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

class _CampaignRow extends StatelessWidget {
  final _Campaign campaign;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _CampaignRow({
    required this.campaign,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  campaign.name,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  campaign.description,
                  style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: enabled,
            activeThumbColor: AppColors.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
