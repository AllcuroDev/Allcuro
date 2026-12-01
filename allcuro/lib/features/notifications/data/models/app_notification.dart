import 'package:flutter/foundation.dart';

/// One row of `public.notifications` (supabase/features.sql).
@immutable
class AppNotification {
  final String id;
  final String audience; // 'customer' | 'partner' | 'admin'
  final String kind; // 'order' | 'visit' | 'payment' | 'account' | 'sos' | 'payout' | 'general'
  final String title;
  final String body;
  final String? orderId;
  final String link;
  final DateTime? readAt;
  final DateTime createdAt;

  const AppNotification({
    required this.id,
    required this.audience,
    required this.kind,
    required this.title,
    required this.body,
    required this.orderId,
    required this.link,
    required this.readAt,
    required this.createdAt,
  });

  bool get isRead => readAt != null;

  /// Rows the customer app shows.
  bool get isForCustomer => audience == 'customer';

  factory AppNotification.fromRow(Map<String, dynamic> row) {
    String s(String k) => (row[k] ?? '').toString();
    final orderId = s('order_id');
    return AppNotification(
      id: s('id'),
      audience: s('audience').isEmpty ? 'customer' : s('audience'),
      kind: s('kind').isEmpty ? 'general' : s('kind'),
      title: s('title'),
      body: s('body'),
      orderId: orderId.isEmpty ? null : orderId,
      link: s('link'),
      readAt: DateTime.tryParse(s('read_at'))?.toLocal(),
      createdAt: DateTime.tryParse(s('created_at'))?.toLocal() ?? DateTime.now(),
    );
  }

  AppNotification markedRead([DateTime? at]) => AppNotification(
    id: id,
    audience: audience,
    kind: kind,
    title: title,
    body: body,
    orderId: orderId,
    link: link,
    readAt: readAt ?? at ?? DateTime.now(),
    createdAt: createdAt,
  );

  /// The customer-app route to open: `link` when it is one of ours
  /// (`/bookings/<order id>`), else the booking itself, else null.
  String? get route {
    final l = link.trim();
    final m = RegExp(r'^/bookings/([^/?#]+)').firstMatch(l);
    if (m != null) return '/bookings/${m.group(1)}';
    if (l == '/bookings') return l;
    if (orderId != null) return '/bookings/$orderId';
    return null;
  }
}

/// "just now", "5 min ago", "3 h ago", "yesterday", "4 days ago", else a date.
String relativeTime(DateTime when, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = n.difference(when);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays == 1) return 'yesterday';
  if (d.inDays < 7) return '${d.inDays} days ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final date = '${when.day} ${months[when.month - 1]}';
  return when.year == n.year ? date : '$date ${when.year}';
}
