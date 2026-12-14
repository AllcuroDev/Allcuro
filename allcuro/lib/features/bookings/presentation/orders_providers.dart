import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_view_model.dart';
import '../data/models/order.dart';
import '../data/orders_source.dart';

/// The signed-in customer's bookings, newest first, live. Re-subscribes when
/// the user signs in or out.
final myOrdersProvider = StreamProvider<List<Order>>((ref) {
  ref.watch(authViewModelProvider.select((s) => s.status));
  return ref.watch(ordersSourceProvider).watchMine();
});

/// One booking by its id (orders.id), live.
final orderProvider = StreamProvider.autoDispose.family<Order?, String>((ref, id) {
  ref.watch(authViewModelProvider.select((s) => s.status));
  return ref.watch(ordersSourceProvider).watchOrder(id);
});

/// Status history of a booking (order_events), refetched whenever the order
/// row changes (keyed on its status / updated_at, like the website).
final orderEventsProvider = FutureProvider.autoDispose.family<List<OrderEvent>, String>((ref, orderId) {
  ref.watch(orderProvider(orderId).select((o) => (o.valueOrNull?.status, o.valueOrNull?.updatedAt)));
  return ref.watch(ordersSourceProvider).fetchEvents(orderId);
});

/// The partner assigned to a booking (partners_public by orders.partner_id).
final partnerInfoProvider = FutureProvider.family<PartnerInfo?, String>((ref, partnerId) {
  return ref.watch(ordersSourceProvider).fetchPartner(partnerId);
});

/// Latest GPS fix of the partner travelling to [orderId], live.
final partnerLocationProvider = StreamProvider.autoDispose.family<PartnerLocation?, String>((ref, orderId) {
  return ref.watch(ordersSourceProvider).watchPartnerLocation(orderId);
});

/// The visit's OTP: the start code while paid / assigned / en route /
/// arrived, then the end code while in progress. Re-read whenever the
/// booking's status changes (and on reassignment, which issues a new one).
final orderOtpProvider = FutureProvider.autoDispose.family<String?, String>((ref, orderId) async {
  // Keyed on the partner too, so a reassignment refetches the code.
  final (status, _) = ref.watch(orderProvider(orderId).select((o) => (o.valueOrNull?.status, o.valueOrNull?.partnerId)));
  if (status == null || !OrderStatus.otpVisible.contains(status)) return null;
  return ref.watch(ordersSourceProvider).fetchOtp(orderId);
});

/// The visit currently under way (paid, not yet completed), if any — shown as
/// the floating live-visit card above the bottom nav.
final activeVisitProvider = Provider<Order?>((ref) {
  final orders = ref.watch(myOrdersProvider).valueOrNull ?? const <Order>[];
  for (final o in orders) {
    if (o.isVisit && o.isPaid && !o.isClosed) return o;
  }
  return null;
});
