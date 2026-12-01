import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_config.dart';
import 'models/app_notification.dart';

/// The signed-in customer's inbox: `public.notifications` rows with
/// audience 'customer', `mark_notifications_read`, and a Realtime INSERT
/// subscription filtered `user_id=eq.<uid>` (supabase/features.sql).
///
/// Without Supabase keys or a session everything is empty / a no-op.
class NotificationsSource {
  const NotificationsSource();

  String? get userId => supabaseOrNull?.auth.currentUser?.id;

  Future<List<AppNotification>> fetchMine({int limit = 100}) async {
    final client = supabaseOrNull;
    final uid = userId;
    if (client == null || uid == null) return const [];
    final rows = await client
        .from('notifications')
        .select('*')
        .eq('user_id', uid)
        .eq('audience', 'customer')
        .order('created_at', ascending: false)
        .limit(limit);
    return [for (final r in rows) AppNotification.fromRow(r)];
  }

  /// Marks [ids] read, or every unread row when null.
  Future<void> markRead([List<String>? ids]) async {
    final client = supabaseOrNull;
    if (client == null || userId == null) return;
    await client.rpc<dynamic>('mark_notifications_read', params: {'p_ids': ids});
  }

  /// Calls [onInsert] for each new customer notification. Returns a function
  /// that unsubscribes (a no-op without a session).
  VoidCallback subscribe(void Function(AppNotification n) onInsert) {
    final client = supabaseOrNull;
    final uid = userId;
    if (client == null || uid == null) return () {};
    final channel = client
        .channel('notifications:$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
          callback: (payload) {
            try {
              final n = AppNotification.fromRow(payload.newRecord);
              if (n.isForCustomer) onInsert(n);
            } catch (e) {
              debugPrint('Notifications: bad realtime row — $e');
            }
          },
        )
        .subscribe();
    return () => client.removeChannel(channel);
  }
}

final notificationsSourceProvider = Provider<NotificationsSource>((ref) => const NotificationsSource());
