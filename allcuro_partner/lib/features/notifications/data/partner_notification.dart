import 'package:flutter/foundation.dart';

import '../../../core/provider_role.dart';
import '../../../core/router/app_routes.dart';

/// `notifications.kind`.
enum NotificationKind { order, visit, payment, account, sos, payout, general }

NotificationKind notificationKindOf(Object? raw) {
  for (final k in NotificationKind.values) {
    if (k.name == raw) return k;
  }
  return NotificationKind.general;
}

/// A row of `public.notifications` for this app (audience 'partner').
@immutable
class PartnerNotification {
  final String id;
  final NotificationKind kind;
  final String title;
  final String body;
  final String? orderId;
  final String link;
  final DateTime? readAt;
  final DateTime? createdAt;

  const PartnerNotification({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.orderId,
    this.link = '',
    this.readAt,
    this.createdAt,
  });

  static const audience = 'partner';

  /// Null when [row] is for another app's audience or malformed.
  static PartnerNotification? tryFromRow(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is! String || id.isEmpty) return null;
    if ((row['audience'] ?? audience) != audience) return null;
    return PartnerNotification(
      id: id,
      kind: notificationKindOf(row['kind']),
      title: '${row['title'] ?? ''}',
      body: '${row['body'] ?? ''}',
      orderId: row['order_id'] as String?,
      link: '${row['link'] ?? ''}',
      readAt: row['read_at'] == null ? null : DateTime.tryParse('${row['read_at']}')?.toLocal(),
      createdAt: row['created_at'] == null ? null : DateTime.tryParse('${row['created_at']}')?.toLocal(),
    );
  }

  bool get isRead => readAt != null;

  PartnerNotification markedRead([DateTime? at]) => PartnerNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    orderId: orderId,
    link: link,
    readAt: readAt ?? at ?? DateTime.now(),
    createdAt: createdAt,
  );

  /// The in-app route to open for this notification in [role]'s shell, or
  /// null when there's nothing to open. Partner rows link visits as
  /// `/nurse/visits/<order id>` (the app's own route); payouts open earnings.
  String? routeFor(ProviderRole role) {
    final nurseShell = role.usesNurseShell;
    final visitPrefix = AppRoutes.nurseVisit('');
    if (link.startsWith(visitPrefix) && link.length > visitPrefix.length) {
      return nurseShell ? link : null;
    }
    // A new paid admission (supabase/centre_admissions.sql links '/centre/requests').
    if (link.startsWith(AppRoutes.centreRequests)) return nurseShell ? null : AppRoutes.centreRequests;
    if (kind == NotificationKind.payout) return nurseShell ? AppRoutes.nurseEarnings : AppRoutes.centreRevenue;
    if (nurseShell && kind == NotificationKind.visit && link.isNotEmpty && orderId != null) {
      return AppRoutes.nurseVisit(orderId!);
    }
    // Approval / changes requested / suspended — same as the web portal.
    if (kind == NotificationKind.account) return AppRoutes.profile;
    return null;
  }
}
