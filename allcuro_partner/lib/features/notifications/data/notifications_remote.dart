import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_config.dart';
import 'partner_notification.dart';

/// The signed-in user's partner inbox from `public.notifications` (rows are
/// written by the database; clients only read and mark them read). Empty in
/// demo builds without Supabase keys.
class NotificationsRemote {
  NotificationsRemote._();

  static bool get isAvailable => supabaseOrNull != null;

  static Future<List<PartnerNotification>> fetch(String userId) async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    final rows = await client
        .from('notifications')
        .select()
        .eq('user_id', userId)
        .eq('audience', PartnerNotification.audience)
        .order('created_at', ascending: false)
        .limit(100);
    return [for (final r in rows) ?PartnerNotification.tryFromRow(r)];
  }

  /// `mark_notifications_read` — [ids] null marks every one read.
  static Future<void> markRead(List<String>? ids) async {
    final client = supabaseOrNull;
    if (client == null) return;
    try {
      await client.rpc('mark_notifications_read', params: {'p_ids': ids});
    } catch (e) {
      debugPrint('[notifications] mark read failed: $e');
    }
  }

  /// New rows (and read-state updates from other devices) for [userId].
  /// [onStatus] reports whether the channel is live.
  static RealtimeChannel? watch(
    String userId, {
    required void Function(PostgresChangePayload payload) onChange,
    required void Function(bool live) onStatus,
  }) {
    final client = supabaseOrNull;
    if (client == null) return null;
    final filter = PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: userId);
    return client
        .channel('partner-notifications-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: filter,
          callback: onChange,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'notifications',
          filter: filter,
          callback: onChange,
        )
        .subscribe((status, error) {
          if (error != null) debugPrint('[notifications] realtime: $status $error');
          onStatus(status == RealtimeSubscribeStatus.subscribed);
        });
  }

  static Future<void> unwatch(RealtimeChannel channel) async {
    try {
      await supabaseOrNull?.removeChannel(channel);
    } catch (e) {
      debugPrint('[notifications] unwatch failed: $e');
    }
  }
}
