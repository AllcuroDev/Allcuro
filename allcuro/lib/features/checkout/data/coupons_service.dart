import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../core/network/supabase_config.dart';

// Coupons and automatic discounts created in the admin panel (public.coupons,
// supabase/coupons.sql) — the app twin of allcuro_web/src/lib/coupons.ts. The
// tables aren't readable by customers; checkout asks the database functions,
// which only answer a signed-in user. This is a preview only: the payments
// function re-applies the typed code (or the best automatic discount) itself
// and records the use once the order is paid.

/// What the booking is for; a coupon can be limited to some of these
/// (`p_applies_to`): 'nurse' | 'doctor' | 'physiotherapist' | 'centre' |
/// 'equipment' | 'medicine'.
typedef CouponScope = String;

/// A home visit's kind ('nurse' | 'doctor' | 'physiotherapist'), worked out
/// exactly like the payments function's `kindFrom()`: from the booked
/// partner's kind, or a catalog service's "professional" text + category.
/// Coupons are scoped per visit kind, so the preview must use the same scope.
CouponScope visitKindFrom(String text) {
  final s = text.toLowerCase();
  if (s.contains('physio')) return 'physiotherapist';
  if (s.contains('doctor') || s.contains('physician') || s.startsWith('dr')) return 'doctor';
  return 'nurse';
}

@immutable
class AppliedDiscount {
  final String couponId;

  /// The typed code; null for an automatic discount.
  final String? code;
  final String title;
  final num amount;

  const AppliedDiscount({required this.couponId, required this.code, required this.title, required this.amount});
}

/// A coupon problem with a message fit to show the customer.
class CouponException implements Exception {
  final String message;

  const CouponException([this.message = 'That coupon code isn’t valid.']);

  @override
  String toString() => message;
}

Map<String, dynamic>? _firstRow(Object? data) =>
    data is List && data.isNotEmpty && data.first is Map ? Map<String, dynamic>.from(data.first as Map) : null;

num _num(Object? v) => v is num ? v : (num.tryParse('$v') ?? 0);

class CouponsService {
  const CouponsService();

  /// rpc `validate_coupon(p_code, p_amount, p_applies_to)`; throws [CouponException].
  Future<AppliedDiscount> validate(String code, num amount, CouponScope scope) async {
    final client = supabaseOrNull;
    if (client == null) throw const CouponException('Coupons are unavailable right now.');
    final Object? data;
    try {
      data = await client.rpc<dynamic>('validate_coupon', params: {'p_code': code, 'p_amount': amount, 'p_applies_to': scope});
    } on PostgrestException catch (e) {
      // Postgres `raise exception` text arrives as the message.
      throw CouponException(e.message.isNotEmpty ? e.message : 'That coupon code isn’t valid.');
    }
    final row = _firstRow(data);
    if (row == null) throw const CouponException();
    return AppliedDiscount(
      couponId: '${row['coupon_id']}',
      code: '${row['code']}',
      title: '${row['title'] ?? ''}',
      amount: _num(row['discount']),
    );
  }

  /// rpc `best_auto_discount(p_amount, p_applies_to)`; null when none applies (or on error).
  Future<AppliedDiscount?> bestAuto(num amount, CouponScope scope) async {
    final client = supabaseOrNull;
    if (client == null) return null;
    try {
      final data = await client.rpc<dynamic>('best_auto_discount', params: {'p_amount': amount, 'p_applies_to': scope});
      final row = _firstRow(data);
      if (row == null) return null;
      return AppliedDiscount(
        couponId: '${row['coupon_id']}',
        code: null,
        title: '${row['title'] ?? ''}',
        amount: _num(row['discount']),
      );
    } catch (e) {
      debugPrint('Coupons: best_auto_discount failed — $e');
      return null;
    }
  }
}
