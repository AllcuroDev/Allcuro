import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/network/push_notifications.dart';
import '../core/theme/app_theme.dart';
import '../features/notifications/data/models/app_notification.dart';
import '../features/notifications/presentation/notifications_providers.dart';
import 'router.dart';

/// App-wide messenger so live notifications can show a snackbar on any screen.
final appScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

class AllcuroApp extends ConsumerWidget {
  const AllcuroApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A tapped push notification (app in background or closed) → its screen.
    PushNotifications.onOpen = (data) => _openFromPush(ref, data);

    // A notification arriving live (Realtime INSERT) → in-app snackbar.
    ref.listen<AppNotification?>(
      notificationsProvider.select((s) => s.latestArrival),
      (previous, next) {
        if (next == null || next.id == previous?.id) return;
        final route = next.route;
        appScaffoldMessengerKey.currentState
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                next.body.isEmpty ? next.title : '${next.title}\n${next.body}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              backgroundColor: next.kind == 'sos' ? AppColors.destructive : AppColors.primary,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 5),
              action: route == null
                  ? null
                  : SnackBarAction(
                      label: 'View',
                      textColor: Colors.white,
                      onPressed: () {
                        ref.read(notificationsProvider.notifier).markRead(next.id);
                        appRouter.push(route);
                      },
                    ),
            ),
          );
      },
    );

    return MaterialApp.router(
      title: 'ALLCURO — Healthcare, Made Simple.',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: appRouter,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      // Real phones often run a system font size above 100%. Honour it, but
      // cap it so the compact cards and grids keep their shape; layouts are
      // built to stay overflow-free up to this cap.
      builder: (context, child) =>
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!),
    );
  }
}

/// Opens the screen for a tapped push: the booking it is about, else the
/// inbox. Waits (up to ~15 s) for the splash / sign-in flow to finish first.
void _openFromPush(WidgetRef ref, Map<String, dynamic> data) {
  final n = AppNotification.fromRow({...data, 'id': data['notification_id'] ?? ''});
  final route = n.route ?? '/notifications';
  const notYet = {'/splash', '/welcome', '/auth/phone', '/onboarding'};
  var tries = 0;
  void attempt() {
    final here = appRouter.routeInformationProvider.value.uri.path;
    if (notYet.contains(here)) {
      if (++tries < 50) Future<void>.delayed(const Duration(milliseconds: 300), attempt);
      return;
    }
    if (n.id.isNotEmpty) ref.read(notificationsProvider.notifier).markRead(n.id);
    appRouter.push(route);
  }

  attempt();
}
