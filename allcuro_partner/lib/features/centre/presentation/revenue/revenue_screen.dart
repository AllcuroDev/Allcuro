import 'package:flutter/material.dart';

import '../../../earnings/presentation/partner_earnings_view.dart';

/// Revenue for a homecare centre, pushed from the centre home tools grid:
/// totals, per-stay earnings and payouts from `partner_earnings` /
/// `partner_payouts` for the centre's partner row, kept live.
class RevenueScreen extends StatelessWidget {
  final VoidCallback onBack;

  const RevenueScreen({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return PartnerEarningsView(
      title: 'Revenue',
      onBack: onBack,
      emptyIcon: Icons.account_balance_wallet_outlined,
      emptyTitle: 'No revenue yet',
      emptyMessage:
          'Settlements appear here after your first completed stay through ALLCURO. '
          'Payouts go to the bank account you add in Bank Payout.',
    );
  }
}
