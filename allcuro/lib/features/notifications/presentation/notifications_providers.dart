import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_config.dart';

import '../../auth/presentation/auth_view_model.dart';
import '../data/models/app_notification.dart';
import '../data/notifications_source.dart';

@immutable
class NotificationsState {
  final List<AppNotification> items; // newest first
  final bool loading;
  final String? error;

  /// The most recent notification that arrived live (drives the snackbar).
  final AppNotification? latestArrival;

  const NotificationsState({this.items = const [], this.loading = false, this.error, this.latestArrival});

  int get unreadCount => items.where((n) => !n.isRead).length;

  NotificationsState copyWith({
    List<AppNotification>? items,
    bool? loading,
    String? error,
    bool clearError = false,
    AppNotification? latestArrival,
  }) => NotificationsState(
    items: items ?? this.items,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    latestArrival: latestArrival ?? this.latestArrival,
  );
}

/// The signed-in customer's inbox, kept live by a Realtime subscription.
/// Recreated on sign-in / sign-out; empty when signed out or without Supabase.
class NotificationsController extends StateNotifier<NotificationsState> {
  final NotificationsSource _source;
  VoidCallback _unsubscribe = () {};

  NotificationsController(this._source, {required bool enabled}) : super(const NotificationsState()) {
    if (!enabled || _source.userId == null) return;
    _unsubscribe = _source.subscribe(_onInsert);
    refresh();
  }

  Future<void> refresh() async {
    if (_source.userId == null) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final rows = await _source.fetchMine();
      if (!mounted) return;
      // Keep anything that arrived live while the fetch was in flight.
      final ids = {for (final r in rows) r.id};
      final live = state.items.where((n) => !ids.contains(n.id));
      state = state.copyWith(items: _sorted([...live, ...rows]), loading: false);
    } catch (e) {
      debugPrint('Notifications: not loaded — $e');
      if (mounted) state = state.copyWith(loading: false, error: 'Could not load notifications. Pull to retry.');
    }
  }

  void _onInsert(AppNotification n) {
    if (!mounted || state.items.any((e) => e.id == n.id)) return;
    state = state.copyWith(items: _sorted([n, ...state.items]), latestArrival: n);
  }

  /// Marks one notification read (optimistically).
  Future<void> markRead(String id) async {
    final target = state.items.where((n) => n.id == id).firstOrNull;
    if (target == null || target.isRead) return;
    state = state.copyWith(items: [for (final n in state.items) n.id == id ? n.markedRead() : n]);
    try {
      await _source.markRead([id]);
    } catch (e) {
      debugPrint('Notifications: not marked read — $e');
    }
  }

  Future<void> markAllRead() async {
    if (state.unreadCount == 0) return;
    final now = DateTime.now();
    // Only this inbox's (audience 'customer') rows: mark_notifications_read(null)
    // would also clear the account's partner-app notifications.
    final ids = [for (final n in state.items) if (!n.isRead) n.id];
    state = state.copyWith(items: [for (final n in state.items) n.markedRead(now)]);
    try {
      await _source.markRead(ids);
    } catch (e) {
      debugPrint('Notifications: not marked read — $e');
    }
  }

  static List<AppNotification> _sorted(List<AppNotification> list) =>
      list..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }
}

bool _signedIn(AuthStatus s) => s == AuthStatus.authenticated || s == AuthStatus.onboarded;

/// Whether the customer is signed in (the bell only shows then).
final isSignedInProvider = Provider<bool>(
  (ref) => ref.watch(authViewModelProvider.select((s) => _signedIn(s.status))),
);

/// The signed-in Supabase user's id, live. The inbox is rebuilt whenever it
/// changes, so signing in to another account never shows the last one's messages.
final _inboxUserIdProvider = StreamProvider<String?>((ref) {
  final client = supabaseOrNull;
  if (client == null) return Stream.value(null);
  return client.auth.onAuthStateChange.map((s) => s.session?.user.id).distinct();
});

final notificationsProvider = StateNotifierProvider<NotificationsController, NotificationsState>((ref) {
  ref.watch(_inboxUserIdProvider.select((v) => v.valueOrNull));
  return NotificationsController(ref.watch(notificationsSourceProvider), enabled: ref.watch(isSignedInProvider));
});

final unreadNotificationsCountProvider = Provider<int>(
  (ref) => ref.watch(notificationsProvider.select((s) => s.unreadCount)),
);
