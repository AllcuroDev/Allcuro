import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../../../core/utils/currency.dart';
import '../data/models/order.dart';
import 'order_widgets.dart';
import 'orders_providers.dart';

/// The signed-in customer's bookings from Supabase `orders`, updating live.
class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(myOrdersProvider);

    return AppShell(
      currentPath: '/bookings',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const ScreenHeader(title: 'My Bookings', subtitle: 'Nurses, centres, equipment & medicines'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: ordersAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
              ),
              error: (error, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    const Text('Could not load bookings', style: TextStyle(color: AppColors.mutedForeground)),
                    TextButton(onPressed: () => ref.invalidate(myOrdersProvider), child: const Text('Try again')),
                  ],
                ),
              ),
              data: (orders) => orders.isEmpty
                  ? EmptyState(
                      icon: Icons.event_note_outlined,
                      title: 'No bookings yet',
                      message: 'Nurse visits, centre admissions, equipment rentals and medicine orders '
                          'you book will show up here.',
                      action: ElevatedButton(
                        onPressed: () => context.go('/'),
                        child: const Text('Explore services'),
                      ),
                    )
                  : Column(children: [for (final o in orders) _OrderCard(order: o)]),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends ConsumerWidget {
  final Order order;

  const _OrderCard({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final partner = o.isVisit && o.partnerId != null ? ref.watch(partnerInfoProvider(o.partnerId!)).valueOrNull : null;
    final live = o.isVisit && o.isPaid && !o.isClosed;
    final when = [
      if (o.slot.isNotEmpty) o.slot,
      if (o.createdAt != null) 'Booked ${formatWhen(o.createdAt!)}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Surface(
        padding: const EdgeInsets.all(16),
        onTap: () => context.push('/bookings/${o.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: o.isVisit ? AppColors.primarySoft : AppColors.secondary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(orderIcon(o), color: AppColors.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        when.isEmpty ? orderTypeLabel(o) : when,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(child: OrderStatusPill(order: o, partnerName: partner?.name)),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    o.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.mutedForeground),
                  ),
                ),
                Text(
                  inr(o.amount),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                ),
              ],
            ),
            if (live) ...[
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => context.push('/bookings/${o.id}'),
                icon: const Icon(Icons.radar_rounded, size: 16),
                label: Text(
                  o.status == OrderStatus.inProgress ? 'View visit' : 'Track visit & view OTP',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
