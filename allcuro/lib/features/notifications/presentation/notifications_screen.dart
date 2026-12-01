import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../data/models/app_notification.dart';
import 'notifications_providers.dart';

/// The customer's inbox: booking, visit and payment updates, newest first.
/// Tapping one marks it read and opens its booking.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(notificationsProvider);
    final controller = ref.read(notificationsProvider.notifier);
    final signedIn = ref.watch(isSignedInProvider);

    Widget body;
    if (!signedIn) {
      body = const EmptyState(
        icon: Icons.notifications_none_rounded,
        title: 'Sign in to see updates',
        message: 'Booking, visit and payment updates show up here once you sign in.',
        showCareDesk: false,
      );
    } else if (state.loading && state.items.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    } else if (state.items.isEmpty) {
      body = EmptyState(
        icon: Icons.notifications_none_rounded,
        title: state.error == null ? 'No notifications yet' : 'Couldn’t load notifications',
        message: state.error ?? 'Updates about your bookings, visits and payments will appear here.',
        showCareDesk: false,
        action: state.error == null
            ? null
            : OutlinedButton(onPressed: controller.refresh, child: const Text('Try again')),
      );
    } else {
      body = Column(
        children: [
          for (final n in state.items)
            _NotificationTile(
              notification: n,
              onTap: () {
                controller.markRead(n.id);
                final route = n.route;
                if (route != null) context.push(route);
              },
            ),
        ],
      );
    }

    return AppShell(
      currentPath: '/',
      child: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: controller.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(8, 10, 12, 10),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: AppColors.ink),
                    onPressed: () => context.canPop() ? context.pop() : context.go('/'),
                  ),
                  const Expanded(
                    child: Text(
                      'Notifications',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.ink),
                    ),
                  ),
                  if (state.unreadCount > 0)
                    TextButton(
                      onPressed: controller.markAllRead,
                      child: const Text(
                        'Mark all read',
                        style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                      ),
                    ),
                ],
              ),
            ),
            body,
          ],
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final VoidCallback onTap;

  const _NotificationTile({required this.notification, required this.onTap});

  IconData get _icon => switch (notification.kind) {
    'payment' => Icons.payments_outlined,
    'visit' => Icons.medical_services_outlined,
    'sos' => Icons.emergency_outlined,
    'account' => Icons.person_outline,
    'order' => Icons.event_available_outlined,
    _ => Icons.notifications_none_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final unread = !n.isRead;
    final isSos = n.kind == 'sos';
    return Material(
      color: unread ? AppColors.primarySoft.withValues(alpha: 0.35) : AppColors.card,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSos ? AppColors.destructive.withValues(alpha: 0.1) : AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(_icon, size: 19, color: isSos ? AppColors.destructive : AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title.isEmpty ? 'Update' : n.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    if (n.body.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        n.body,
                        style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.mutedForeground),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      relativeTime(n.createdAt),
                      style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ),
              if (unread)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(left: 8, top: 6),
                  decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
