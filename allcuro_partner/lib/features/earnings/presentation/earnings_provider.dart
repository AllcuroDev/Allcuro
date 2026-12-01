import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;

import '../../../core/network/partner_remote.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../data/earnings_models.dart';
import '../data/earnings_remote.dart';

final partnerEarningsProvider = AsyncNotifierProvider.autoDispose<PartnerEarningsNotifier, PartnerEarningsData>(
  PartnerEarningsNotifier.new,
);

/// Earnings and payouts for the active role's `partners` row (nurse, doctor,
/// physio or centre), refreshed live while a screen shows them. Empty in demo
/// builds or before the partner has a row.
class PartnerEarningsNotifier extends AutoDisposeAsyncNotifier<PartnerEarningsData> {
  String? _partnerId;
  Timer? _debounce;

  @override
  Future<PartnerEarningsData> build() async {
    final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
    _partnerId = null;
    var disposed = false;
    RealtimeChannel? channel;
    ref.onDispose(() {
      disposed = true;
      _debounce?.cancel();
      final c = channel;
      if (c != null) EarningsRemote.unwatch(c);
    });
    if (role == null || !EarningsRemote.isAvailable) return PartnerEarningsData.empty;
    final row = await PartnerRemote.fetch(role);
    final partnerId = row?['id'] as String?;
    if (partnerId == null || disposed) return PartnerEarningsData.empty;
    _partnerId = partnerId;

    channel = EarningsRemote.watch(partnerId, () {
      if (!disposed) _onChange();
    });
    return EarningsRemote.fetch(partnerId);
  }

  /// Pull-to-refresh.
  Future<void> refresh() async {
    final partnerId = _partnerId;
    if (partnerId == null) {
      ref.invalidateSelf();
      await future;
      return;
    }
    final next = await AsyncValue.guard(() => EarningsRemote.fetch(partnerId));
    // Keep the last good numbers on a failed refresh.
    if (next.hasError && state.hasValue) return;
    state = next;
  }

  /// A payout settles several earnings at once — coalesce the burst of events.
  void _onChange() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => refresh());
  }
}
