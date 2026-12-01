import 'package:flutter/material.dart';

import '../../../earnings/presentation/partner_earnings_view.dart';

/// Nurse / doctor / physio earnings, pushed from the "More tools" grid:
/// totals, per-visit earnings and payouts from `partner_earnings` /
/// `partner_payouts` for the active role's partner row, kept live.
class EarningsScreen extends StatelessWidget {
  final VoidCallback onBack;

  const EarningsScreen({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return PartnerEarningsView(
      title: 'Earnings',
      onBack: onBack,
      emptyIcon: Icons.payments_outlined,
      emptyTitle: 'No earnings yet',
      emptyMessage:
          'Your share of each visit appears here once it is completed. '
          'Payouts go to the bank account you add in Bank Payout.',
    );
  }
}
