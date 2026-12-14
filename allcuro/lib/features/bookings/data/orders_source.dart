import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_config.dart';
import 'models/order.dart';

/// The signed-in customer's bookings, straight from Supabase (`orders`,
/// `partners_public`, `partner_locations` and the customer RPCs in
/// supabase/orders.sql). Streams use Supabase Realtime (`postgres_changes`
/// filtered by `customer_id=eq.<uid>` / `id=eq.<order>` / `order_id=eq.<order>`),
/// so status changes made by the admin or the partner show up live.
///
/// Without Supabase keys or a session every stream is empty.
class OrdersSource {
  const OrdersSource();

  String? get _uid => supabaseOrNull?.auth.currentUser?.id;

  Stream<List<Order>> watchMine() {
    final client = supabaseOrNull;
    final uid = _uid;
    if (client == null || uid == null) return Stream.value(const []);
    return client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('customer_id', uid)
        .order('created_at')
        .map((rows) => [
              for (final r in rows)
                // Checkouts that never reached Cashfree's page aren't bookings yet.
                if (r['status'] != OrderStatus.awaitingPayment) Order.fromRow(r),
            ]);
  }

  Stream<Order?> watchOrder(String id) {
    final client = supabaseOrNull;
    if (client == null || _uid == null) return Stream.value(null);
    return client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq('id', id)
        .map((rows) => rows.isEmpty ? null : Order.fromRow(rows.first));
  }

  Stream<PartnerLocation?> watchPartnerLocation(String orderId) {
    final client = supabaseOrNull;
    if (client == null || _uid == null) return Stream.value(null);
    return client
        .from('partner_locations')
        .stream(primaryKey: ['order_id'])
        .eq('order_id', orderId)
        .map((rows) => rows.isEmpty ? null : PartnerLocation.fromRow(rows.first));
  }

  /// Status history (order_events), oldest first — web `useOrderEvents`.
  Future<List<OrderEvent>> fetchEvents(String orderId) async {
    final client = supabaseOrNull;
    if (client == null || _uid == null) return const [];
    try {
      final rows = await client
          .from('order_events')
          .select('id, status, actor, note, created_at')
          .eq('order_id', orderId)
          .order('created_at');
      return [for (final r in rows) OrderEvent.fromRow(r)];
    } catch (e) {
      debugPrint('Orders: events of $orderId not loaded — $e');
      return const [];
    }
  }

  Future<PartnerInfo?> fetchPartner(String partnerId) async {
    final client = supabaseOrNull;
    if (client == null) return null;
    try {
      final row = await client.from('partners_public').select('*').eq('id', partnerId).maybeSingle();
      return row == null ? null : PartnerInfo.fromRow(row);
    } catch (e) {
      debugPrint('Orders: partner $partnerId not loaded — $e');
      return null;
    }
  }

  /// The 4-digit start OTP while the visit is paid…arrived, the end OTP while
  /// it is in progress; null otherwise.
  Future<String?> fetchOtp(String orderId) async {
    final client = supabaseOrNull;
    if (client == null) return null;
    final code = await client.rpc<dynamic>('my_order_otp', params: {'p_order': orderId});
    return code is String && code.isNotEmpty ? code : null;
  }

  Future<void> rate(String orderId, int stars, String review) async {
    final client = supabaseOrNull;
    if (client == null) throw StateError('Ratings need an internet connection.');
    await client.rpc<dynamic>('rate_order', params: {'p_order': orderId, 'p_stars': stars, 'p_review': review});
  }
}

final ordersSourceProvider = Provider<OrdersSource>((ref) => const OrdersSource());
