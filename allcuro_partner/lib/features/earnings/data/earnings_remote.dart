import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_config.dart';
import 'earnings_models.dart';

/// Reads `partner_earnings` / `partner_payouts` (see `supabase/FEATURES_API.md`).
/// RLS limits both to the signed-in user's own partner rows. Empty / null in
/// demo builds without Supabase keys.
class EarningsRemote {
  EarningsRemote._();

  static bool get isAvailable => supabaseOrNull != null;

  static Future<PartnerEarningsData> fetch(String partnerId) async {
    final client = supabaseOrNull;
    if (client == null) return PartnerEarningsData.empty;
    final results = await Future.wait([
      client
          .from('partner_earnings')
          .select()
          .eq('partner_id', partnerId)
          .order('earned_at', ascending: false)
          .limit(500),
      client
          .from('partner_payouts')
          .select()
          .eq('partner_id', partnerId)
          .order('created_at', ascending: false)
          .limit(100),
    ]);
    return PartnerEarningsData.from(
      [for (final r in results[0]) PartnerEarning.fromRow(r)],
      [for (final r in results[1]) PartnerPayout.fromRow(r)],
    );
  }

  /// Any change to this partner's earnings or payouts calls [onChange].
  static RealtimeChannel? watch(String partnerId, VoidCallback onChange) {
    final client = supabaseOrNull;
    if (client == null) return null;
    final filter = PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'partner_id', value: partnerId);
    return client
        .channel('partner-earnings-$partnerId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'partner_earnings',
          filter: filter,
          callback: (_) => onChange(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'partner_payouts',
          filter: filter,
          callback: (_) => onChange(),
        )
        .subscribe();
  }

  static Future<void> unwatch(RealtimeChannel channel) async {
    try {
      await supabaseOrNull?.removeChannel(channel);
    } catch (e) {
      debugPrint('[earnings] unwatch failed: $e');
    }
  }
}
