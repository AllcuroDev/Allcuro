import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../data/earnings_models.dart';
import 'earnings_provider.dart';

/// The earnings & payouts screen body, shared by the nurse / doctor / physio
/// Earnings screen and the centre Revenue screen: totals, the per-order
/// earnings list and the payouts list, live and pull-to-refresh. Shows
/// [emptyTitle] / [emptyMessage] until there's anything to list.
class PartnerEarningsView extends ConsumerWidget {
  final String title;
  final VoidCallback onBack;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptyMessage;

  const PartnerEarningsView({
    super.key,
    required this.title,
    required this.onBack,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(partnerEarningsProvider);
    final data = async.valueOrNull;

    Widget empty() => EmptyState(icon: emptyIcon, title: emptyTitle, message: emptyMessage);

    final List<Widget> children;
    if (data == null && async.isLoading) {
      children = const [
        Padding(
          padding: EdgeInsets.only(top: 60),
          child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
        ),
      ];
    } else if (data == null && async.hasError) {
      children = [
        const EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load earnings',
          message: 'Check your connection and pull down to try again.',
        ),
      ];
    } else if (data == null || data.isEmpty) {
      children = [empty()];
    } else {
      children = [
        _Totals(data: data),
        const SizedBox(height: 24),
        const _SectionTitle('Earnings'),
        const SizedBox(height: 10),
        if (data.earnings.isEmpty)
          const EmptyState(message: 'No completed orders yet.')
        else
          for (final e in data.earnings) ...[_EarningTile(earning: e), const SizedBox(height: 10)],
        const SizedBox(height: 16),
        const _SectionTitle('Payouts'),
        const SizedBox(height: 10),
        if (data.payouts.isEmpty)
          const EmptyState(message: 'Payouts to your bank account will be listed here.')
        else
          for (final p in data.payouts) ...[_PayoutTile(payout: p), const SizedBox(height: 10)],
      ];
    }

    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(title: title, onBack: onBack),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => ref.read(partnerEarningsProvider.notifier).refresh(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink));
}

class _Totals extends StatelessWidget {
  final PartnerEarningsData data;

  const _Totals({required this.data});

  @override
  Widget build(BuildContext context) {
    Widget tile(String label, double value, Color color) => Expanded(
      child: Surface(
        radius: AppRadius.xl,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.mutedForeground),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatRupees(value),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color),
              ),
            ),
          ],
        ),
      ),
    );

    return Column(
      children: [
        Row(
          children: [
            tile('This month', data.thisMonth, AppColors.primary),
            const SizedBox(width: 10),
            tile('Pending', data.pending, AppColors.ink),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            tile('Processing', data.processing, AppColors.ink),
            const SizedBox(width: 10),
            tile('Paid', data.paid, AppColors.success),
          ],
        ),
        if (data.onHold > 0) ...[
          const SizedBox(height: 10),
          Text(
            '${formatRupees(data.onHold)} on hold — contact the ALLCURO care desk.',
            style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
          ),
        ],
      ],
    );
  }
}

String _date(DateTime? d) {
  if (d == null) return '';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String _percent(double p) => p == p.roundToDouble() ? '${p.toInt()}%' : '${p.toStringAsFixed(1)}%';

class _StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;

  const _StatusChip({required this.label, required this.color, required this.background});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(AppRadius.pill)),
    child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
  );
}

class _EarningTile extends StatelessWidget {
  final PartnerEarning earning;

  const _EarningTile({required this.earning});

  @override
  Widget build(BuildContext context) {
    final (color, bg) = switch (earning.status) {
      EarningStatus.paid => (AppColors.success, AppColors.successSoft),
      EarningStatus.processing => (AppColors.primary, AppColors.primarySoft),
      EarningStatus.onHold => (AppColors.destructive, AppColors.sosRedSoft),
      EarningStatus.pending => (AppColors.amber, AppColors.amberSoft),
    };
    return Surface(
      radius: AppRadius.xl,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  earning.title.isEmpty ? 'Order' : earning.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatRupees(earning.amount),
                style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (earning.orderCode.isNotEmpty) earning.orderCode,
              _date(earning.earnedAt),
            ].where((s) => s.isNotEmpty).join(' · '),
            style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatRupees(earning.gross)} − ${_percent(earning.commissionPercent)} ALLCURO fee',
                  style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                ),
              ),
              _StatusChip(label: earning.status.label, color: color, background: bg),
            ],
          ),
        ],
      ),
    );
  }
}

class _PayoutTile extends StatelessWidget {
  final PartnerPayout payout;

  const _PayoutTile({required this.payout});

  @override
  Widget build(BuildContext context) {
    final (color, bg) = switch (payout.status) {
      PayoutStatus.paid => (AppColors.success, AppColors.successSoft),
      PayoutStatus.processing => (AppColors.primary, AppColors.primarySoft),
      PayoutStatus.failed => (AppColors.destructive, AppColors.sosRedSoft),
    };
    final visits = '${payout.earningsCount} ${payout.earningsCount == 1 ? 'order' : 'orders'}';
    final when = payout.status == PayoutStatus.paid && payout.paidAt != null
        ? 'Paid ${_date(payout.paidAt)}'
        : 'Created ${_date(payout.createdAt)}';
    return Surface(
      radius: AppRadius.xl,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatRupees(payout.amount),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink),
                ),
                const SizedBox(height: 4),
                Text('$visits · $when', style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
                if (payout.reference.isNotEmpty)
                  Text(
                    'Ref ${payout.reference}',
                    style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                  ),
              ],
            ),
          ),
          _StatusChip(label: payout.status.label, color: color, background: bg),
        ],
      ),
    );
  }
}
