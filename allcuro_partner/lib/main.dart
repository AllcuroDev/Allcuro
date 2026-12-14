import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/network/push_notifications.dart';
import 'core/network/supabase_config.dart';
import 'core/provider_role.dart';
import 'core/router/app_router.dart';
import 'core/router/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/auth_view_model.dart';
import 'features/notifications/data/partner_notification.dart';
import 'features/notifications/presentation/notifications_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.init();
  // Push is off (no-op) until Firebase is configured — see PUSH_SETUP.md.
  await PushNotifications.init();
  runApp(const ProviderScope(child: AllcuroPartnerApp()));
}

class AllcuroPartnerApp extends ConsumerWidget {
  const AllcuroPartnerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    // A tapped push notification (app in background or closed) → its screen.
    PushNotifications.onOpen = (data) => _openFromPush(ref, router, data);
    return MaterialApp.router(
      title: 'ALLCURO Partner',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: router,
    );
  }
}

/// Opens the screen for a tapped push (same mapping as the in-app snackbar),
/// else the shell's inbox. Waits (up to ~15 s) until the partner is in their
/// nurse / centre shell — not on the splash, sign-in or sign-up screens.
void _openFromPush(WidgetRef ref, GoRouter router, Map<String, dynamic> data) {
  final n = PartnerNotification.tryFromRow({...data, 'id': data['notification_id'] ?? ''});
  var tries = 0;
  void attempt() {
    final here = router.routeInformationProvider.value.uri.path;
    final role = ref.read(authViewModelProvider).valueOrNull?.role;
    final inShell = (here.startsWith('/nurse/') || here.startsWith('/centre/')) && !here.contains('signup');
    if (role == null || !inShell) {
      if (++tries < 50) Future<void>.delayed(const Duration(milliseconds: 300), attempt);
      return;
    }
    final route =
        n?.routeFor(role) ?? (role.usesNurseShell ? AppRoutes.nurseNotifications : AppRoutes.centreNotifications);
    if (n != null) ref.read(partnerNotificationsProvider.notifier).markRead(n.id).ignore();
    router.push(route);
  }

  attempt();
}
