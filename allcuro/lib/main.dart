import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/network/push_notifications.dart';
import 'core/network/supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.init();
  // Push is off (no-op) until Firebase is configured — see PUSH_SETUP.md.
  await PushNotifications.init();
  runApp(const ProviderScope(child: AllcuroApp()));
}
