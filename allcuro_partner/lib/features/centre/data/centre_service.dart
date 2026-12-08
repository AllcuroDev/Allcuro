import 'package:flutter/foundation.dart';

import '../../../core/network/supabase_config.dart';
import 'centre_inventory_remote.dart';
import 'models/placement_request_summary.dart';

/// Centre-side data source for admissions: paid `orders` rows booked with
/// this centre (`type = 'centre'`, `item->>'partnerId'` = the centre's
/// partners.id — readable under RLS, see supabase/centre_admissions.sql).
/// Answers go through the `centre_respond_admission` RPC. Rooms and beds are
/// not here: they come from `centre_rooms` through `partnerOnboardingProvider`
/// (see centre_inventory_remote.dart). Without Supabase keys everything stays
/// empty.
class CentreService {
  Future<String?> _centreId() async {
    try {
      return await CentreInventoryRemote.partnerId();
    } catch (e) {
      debugPrint('[centre] partner id failed: $e');
      return null;
    }
  }

  /// Paid admissions not yet accepted or declined (waitlisted ones included).
  Future<List<PlacementRequestSummary>> fetchPendingRequests() async {
    final client = supabaseOrNull;
    final centreId = await _centreId();
    if (client == null || centreId == null) return const [];
    final rows = await client
        .from('orders')
        .select('id, code, title, item, slot, patient, contact_name, contact_phone, status, centre_response, created_at')
        .eq('type', 'centre')
        .eq('item->>partnerId', centreId)
        .eq('payment_status', 'paid')
        .eq('status', 'paid')
        .order('created_at', ascending: false);
    return [
      for (final r in rows)
        if (r['centre_response'] != 'declined') PlacementRequestSummary.fromOrder(r),
    ];
  }

  /// Admissions this centre accepted (confirmed onwards) since the 1st of the month.
  Future<int> fetchAdmittedThisMonth() async {
    final client = supabaseOrNull;
    final centreId = await _centreId();
    if (client == null || centreId == null) return 0;
    final now = DateTime.now();
    final rows = await client
        .from('orders')
        .select('id')
        .eq('type', 'centre')
        .eq('item->>partnerId', centreId)
        .eq('centre_response', 'accepted')
        .gte('centre_response_at', DateTime(now.year, now.month).toUtc().toIso8601String());
    return rows.length;
  }

  Future<void> acceptRequest(String id) => _respond(id, 'accepted');

  Future<void> declineRequest(String id, String reason) => _respond(id, 'declined', reason);

  Future<void> waitlistRequest(String id, String note) => _respond(id, 'waitlisted', note);

  Future<void> _respond(String id, String response, [String note = '']) async {
    final client = supabaseOrNull;
    if (client == null) return;
    await client.rpc<dynamic>(
      'centre_respond_admission',
      params: {'p_order': id, 'p_response': response, 'p_note': note},
    );
  }
}
