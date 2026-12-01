import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
