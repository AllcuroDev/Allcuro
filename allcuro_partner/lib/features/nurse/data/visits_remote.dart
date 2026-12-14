import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/provider_role.dart';
import 'models/nurse_visit_model.dart';

/// A visit action the server refused; [message] is safe to show as is (the
/// RPCs raise human-readable errors: wrong state, OTP locked, report missing…).
class VisitActionException implements Exception {
  final String message;

  const VisitActionException(this.message);

  @override
  String toString() => message;
}

/// The partner's side of `supabase/orders.sql`: assigned visits from `orders`
/// (RLS lets a partner read only rows assigned to them) and the partner RPCs.
/// Everything is a no-op / empty in demo builds without Supabase keys.
class VisitsRemote {
  VisitsRemote._();

  static bool get isAvailable => supabaseOrNull != null;

  /// This user's `partners.id` for [role], or null (no row yet / demo build).
  static Future<String?> partnerId(ProviderRole role) async {
    final row = await PartnerRemote.fetch(role);
    return row?['id'] as String?;
  }

  static Future<List<NurseVisit>> fetchAssigned(String partnerId) async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    final rows = await client
        .from('orders')
        .select()
        .eq('partner_id', partnerId)
        .eq('type', 'visit')
        .order('created_at', ascending: false)
        .limit(200);
    return [for (final r in rows) ?NurseVisit.tryFromOrder(r)];
  }

  static Future<NurseVisit?> fetchOne(String orderId) async {
    final client = supabaseOrNull;
    if (client == null) return null;
    try {
      final row = await client.from('orders').select().eq('id', orderId).maybeSingle();
      return row == null ? null : NurseVisit.tryFromOrder(row);
    } catch (e) {
      debugPrint('[visits] fetch $orderId failed: $e');
      return null;
    }
  }

  /// Realtime changes to this partner's orders (a new assignment arrives as an
  /// UPDATE that sets `partner_id`). Returns null in demo builds.
  static RealtimeChannel? watch(String partnerId, void Function(PostgresChangePayload payload) onChange) {
    final client = supabaseOrNull;
    if (client == null) return null;
    return client
        .channel('partner-orders-$partnerId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'partner_id', value: partnerId),
          callback: onChange,
        )
        .subscribe();
  }

  static Future<void> unwatch(RealtimeChannel channel) async {
    await supabaseOrNull?.removeChannel(channel);
  }

  /// `partner_trip_update`: 'en_route' or 'arrived'.
  static Future<NurseVisit> tripUpdate(String orderId, String status) =>
      _rpcVisit('partner_trip_update', {'p_order': orderId, 'p_status': status});

  /// `start_visit`. A wrong OTP doesn't raise — the row comes back unchanged
  /// (status not in_progress); after 5 wrong tries it raises "Too many wrong OTPs…".
  static Future<NurseVisit> startVisit(String orderId, String otp) =>
      _rpcVisit('start_visit', {'p_order': orderId, 'p_otp': otp.trim()});

  static Future<void> saveReport(String orderId, VisitReport report) =>
      _rpc('save_visit_report', {'p_order': orderId, 'p_report': report.toJson()});

  /// `complete_visit` with the patient's END OTP. A wrong OTP doesn't raise —
  /// the row comes back unchanged (still in_progress); after 5 wrong tries it
  /// raises "Too many wrong end OTPs…".
  static Future<NurseVisit> completeVisit(String orderId, VisitReport report, String? earlyReason, String endOtp) =>
      _rpcVisit('complete_visit', {
        'p_order': orderId,
        'p_report': report.toJson(),
        'p_early_reason': (earlyReason ?? '').trim().isEmpty ? null : earlyReason!.trim(),
        'p_end_otp': endOtp.trim(),
      });

  static Future<void> sendLocation(
    String orderId, {
    required double lat,
    required double lng,
    double? heading,
    double? accuracy,
  }) => _rpc('update_partner_location', {
    'p_order': orderId,
    'p_lat': lat,
    'p_lng': lng,
    'p_heading': (heading == null || heading < 0) ? null : heading,
    'p_accuracy': accuracy,
  });

  static Future<NurseVisit> _rpcVisit(String fn, Map<String, dynamic> params) async {
    final result = await _rpc(fn, params);
    final row = result is List ? (result.isEmpty ? null : result.first) : result;
    final visit = row is Map ? NurseVisit.tryFromOrder(Map<String, dynamic>.from(row)) : null;
    if (visit == null) throw const VisitActionException('Unexpected reply from the server. Pull to refresh.');
    return visit;
  }

  static Future<dynamic> _rpc(String fn, Map<String, dynamic> params) async {
    final client = supabaseOrNull;
    if (client == null) throw const VisitActionException('Visits need a connection to ALLCURO (demo build).');
    try {
      return await client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      debugPrint('[visits] $fn failed: ${e.code} ${e.message}');
      throw VisitActionException(e.message);
    } catch (e) {
      debugPrint('[visits] $fn failed: $e');
      throw const VisitActionException('Could not reach ALLCURO. Check your connection and try again.');
    }
  }
}
