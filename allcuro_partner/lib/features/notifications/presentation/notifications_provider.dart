import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/phone_auth.dart';
import '../../../core/network/supabase_config.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../data/notifications_remote.dart';
import '../data/partner_notification.dart';

final partnerNotificationsProvider = AsyncNotifierProvider<PartnerNotificationsNotifier, List<PartnerNotification>>(
  PartnerNotificationsNotifier.new,
);

/// Unread count for the shell's bell badge.
final unreadNotificationsProvider = Provider<int>(
  (ref) => ref.watch(partnerNotificationsProvider).valueOrNull?.where((n) => !n.isRead).length ?? 0,
);

/// The latest notification that arrived while the app was open — the shell
/// shows a snackbar for it, then clears it.
final incomingNotificationProvider = StateProvider<PartnerNotification?>((ref) => null);

/// Whether the realtime inbox is live. While it is, the shell's snackbar for
/// "New visit assigned" comes from the notification (not the orders feed), so
/// the partner never sees two.
final notificationsLiveProvider = StateProvider<bool>((ref) => false);

/// The signed-in Supabase user's id, live: the inbox is rebuilt when it changes,
/// so signing in to another account never shows the last one's messages.
final _inboxUserIdProvider = StreamProvider<String?>((ref) {
  final client = supabaseOrNull;
  if (client == null) return Stream.value(null);
  return client.auth.onAuthStateChange.map((s) => s.session?.user.id).distinct();
});

/// The signed-in user's partner inbox, newest first, kept live with realtime.
/// Empty in demo builds.
class PartnerNotificationsNotifier extends AsyncNotifier<List<PartnerNotification>> {
  String? _userId;

  @override
  Future<List<PartnerNotification>> build() async {
    final loggedIn = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.isLoggedIn ?? false));
    ref.watch(_inboxUserIdProvider.select((v) => v.valueOrNull));
    _userId = null;
    final uid = PhoneAuth.currentUserId;
    if (!loggedIn || uid == null || !NotificationsRemote.isAvailable) return const [];
    _userId = uid;

    // A closing channel may still call back after this build is disposed.
    var disposed = false;
    final channel = NotificationsRemote.watch(
      uid,
      onChange: (payload) {
        if (!disposed) _onChange(payload);
      },
      onStatus: (live) {
        if (!disposed) ref.read(notificationsLiveProvider.notifier).state = live;
      },
    );
    ref.onDispose(() {
      disposed = true;
      if (channel != null) NotificationsRemote.unwatch(channel);
    });
    return NotificationsRemote.fetch(uid);
  }

  Future<void> refresh() async {
    final uid = _userId;
    if (uid == null) {
      ref.invalidateSelf();
      await future;
      return;
    }
    final next = await AsyncValue.guard(() => NotificationsRemote.fetch(uid));
    if (next.hasError && state.hasValue) return;
    state = next;
  }

  /// Marks one read (optimistically) and tells the server.
  Future<void> markRead(String id) async {
    final current = state.valueOrNull;
    if (current == null || !current.any((n) => n.id == id && !n.isRead)) return;
    state = AsyncValue.data([for (final n in current) n.id == id ? n.markedRead() : n]);
    await NotificationsRemote.markRead([id]);
  }

  Future<void> markAllRead() async {
    final current = state.valueOrNull;
    if (current == null || current.every((n) => n.isRead)) return;
    final now = DateTime.now();
    // Explicit ids: a null list would also mark this account's customer-app
    // notifications read (mark_notifications_read ignores the audience).
    final unread = [for (final n in current) if (!n.isRead) n.id];
    state = AsyncValue.data([for (final n in current) n.markedRead(now)]);
    await NotificationsRemote.markRead(unread);
  }

  void _onChange(PostgresChangePayload payload) {
    final n = PartnerNotification.tryFromRow(payload.newRecord);
    if (n == null) return; // another audience (e.g. a customer row on the same account)
    final current = state.valueOrNull ?? const <PartnerNotification>[];
    final isNew = !current.any((c) => c.id == n.id);
    state = AsyncValue.data([n, ...current.where((c) => c.id != n.id)]..sort(_newestFirst));
    if (isNew && payload.eventType == PostgresChangeEvent.insert) {
      ref.read(incomingNotificationProvider.notifier).state = n;
    }
  }

  static int _newestFirst(PartnerNotification a, PartnerNotification b) {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch);
  }
}
