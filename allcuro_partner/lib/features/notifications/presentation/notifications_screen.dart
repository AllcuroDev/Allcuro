import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/provider_role.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../data/partner_notification.dart';
import 'notifications_provider.dart';

/// The partner's inbox (visits assigned / cancelled, account approval,
/// payouts, SOS updates). Tapping one marks it read and opens its visit.
class NotificationsScreen extends ConsumerWidget {
  final VoidCallback onBack;
  final void Function(String route) onOpen;

  const NotificationsScreen({super.key, required this.onBack, required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(partnerNotificationsProvider);
    final items = async.valueOrNull ?? const <PartnerNotification>[];
    final unread = ref.watch(unreadNotificationsProvider);
    final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role)) ?? ProviderRole.nurse;
    final notifier = ref.read(partnerNotificationsProvider.notifier);

    final List<Widget> children;
    if (async.isLoading && async.valueOrNull == null) {
      children = const [
        Padding(
          padding: EdgeInsets.only(top: 60),
          child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
        ),
      ];
    } else if (items.isEmpty) {
      children = [
        EmptyState(
          icon: async.hasError ? Icons.cloud_off_outlined : Icons.notifications_none_rounded,
          title: async.hasError ? 'Could not load notifications' : 'No notifications yet',
          message: async.hasError
              ? 'Check your connection and pull down to try again.'
              : 'New visits, payouts and account updates from ALLCURO show up here.',
        ),
      ];
    } else {
      children = [
        for (final n in items) ...[
          _NotificationTile(
            notification: n,
            onTap: () {
              notifier.markRead(n.id);
              final route = n.routeFor(role);
              if (route != null) onOpen(route);
            },
          ),
          const SizedBox(height: 10),
        ],
      ];
    }

    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            Stack(
              children: [
                ScreenHeader(title: 'Notifications', onBack: onBack),
                if (unread > 0)
                  Positioned(
                    right: 12,
                    top: 14,
                    child: TextButton(onPressed: notifier.markAllRead, child: const Text('Mark all read')),
                  ),
              ],
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: notifier.refresh,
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

IconData notificationIcon(NotificationKind kind) => switch (kind) {
  NotificationKind.visit || NotificationKind.order => Icons.medical_services_outlined,
  NotificationKind.payment || NotificationKind.payout => Icons.payments_outlined,
  NotificationKind.account => Icons.verified_user_outlined,
  NotificationKind.sos => Icons.emergency_outlined,
  NotificationKind.general => Icons.notifications_none_rounded,
};

String _ago(DateTime? at) {
  if (at == null) return '';
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${at.day} ${months[at.month - 1]}';
}

class _NotificationTile extends StatelessWidget {
  final PartnerNotification notification;
  final VoidCallback onTap;

  const _NotificationTile({required this.notification, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final sos = n.kind == NotificationKind.sos;
    return Surface(
      radius: AppRadius.xl,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: sos ? AppColors.sosRedSoft : AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(notificationIcon(n.kind), size: 18, color: sos ? AppColors.sosRed : AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  n.title,
                  style: TextStyle(fontWeight: n.isRead ? FontWeight.w600 : FontWeight.w800, color: AppColors.ink),
                ),
                if (n.body.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(n.body, style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground, height: 1.35)),
                ],
                const SizedBox(height: 4),
                Text(_ago(n.createdAt), style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
              ],
            ),
          ),
          if (!n.isRead)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(left: 8, top: 6),
              decoration: const BoxDecoration(color: AppColors.destructive, shape: BoxShape.circle),
            ),
        ],
      ),
    );
  }
}
