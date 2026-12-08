import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/provider_role.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/router/app_routes.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../centre/presentation/home/centre_home_view_model.dart';
import '../../centre/presentation/requests/centre_requests_view_model.dart';
import '../data/partner_notification.dart';
import 'notifications_provider.dart';

/// Wraps a partner shell (nurse / doctor / physio or centre): keeps the inbox
/// subscription alive for the bell badge and shows a snackbar for each
/// notification that arrives while the app is open.
class PartnerNotificationsListener extends ConsumerWidget {
  final Widget child;
  final void Function(String route) onOpen;

  const PartnerNotificationsListener({super.key, required this.child, required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(partnerNotificationsProvider.select((_) => null)); // subscribe while the shell is up
    ref.listen(incomingNotificationProvider, (_, n) {
      if (n == null) return;
      ref.read(incomingNotificationProvider.notifier).state = null;
      final role = ref.read(authViewModelProvider).valueOrNull?.role ?? ProviderRole.nurse;
      final route = n.routeFor(role);
      // A new paid admission: reload the centre's requests and home stats.
      if (route == AppRoutes.centreRequests) {
        ref.invalidate(centreRequestsViewModelProvider);
        ref.invalidate(centreHomeViewModelProvider);
      }
      final sos = n.kind == NotificationKind.sos;
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(n.body.isEmpty ? n.title : '${n.title}\n${n.body}', maxLines: 3),
          backgroundColor: sos ? AppColors.sosRed : AppColors.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          action: route == null
              ? null
              : SnackBarAction(
                  label: 'Open',
                  textColor: Colors.white,
                  onPressed: () {
                    ref.read(partnerNotificationsProvider.notifier).markRead(n.id);
                    onOpen(route);
                  },
                ),
        ),
      );
    });
    return child;
  }
}
