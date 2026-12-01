import 'package:flutter/foundation.dart';

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

String _str(Object? v) => v == null ? '' : '$v';

/// `partner_earnings.status`.
enum EarningStatus { pending, processing, paid, onHold }

EarningStatus earningStatusOf(Object? raw) => switch ('$raw') {
  'processing' => EarningStatus.processing,
  'paid' => EarningStatus.paid,
  'on_hold' => EarningStatus.onHold,
  _ => EarningStatus.pending,
};

extension EarningStatusX on EarningStatus {
  String get label => switch (this) {
    EarningStatus.pending => 'Pending',
    EarningStatus.processing => 'Processing',
    EarningStatus.paid => 'Paid',
    EarningStatus.onHold => 'On hold',
  };
}

/// `partner_payouts.status`.
enum PayoutStatus { processing, paid, failed }

PayoutStatus payoutStatusOf(Object? raw) => switch ('$raw') {
  'paid' => PayoutStatus.paid,
  'failed' => PayoutStatus.failed,
  _ => PayoutStatus.processing,
};

extension PayoutStatusX on PayoutStatus {
  String get label => switch (this) {
    PayoutStatus.processing => 'Processing',
    PayoutStatus.paid => 'Paid',
    PayoutStatus.failed => 'Failed',
  };
}

/// One completed order's share for the partner (a row of `partner_earnings`,
/// written by the database when the order completes).
@immutable
class PartnerEarning {
  final String id;
  final String orderId;
  final String orderCode;
  final String title;
  final double gross;
  final double commissionPercent;
  final double commission;
  final double amount;
  final EarningStatus status;
  final String? payoutId;
  final DateTime? earnedAt;

  const PartnerEarning({
    required this.id,
    required this.orderId,
    required this.orderCode,
    required this.title,
    required this.gross,
    required this.commissionPercent,
    required this.commission,
    required this.amount,
    required this.status,
    this.payoutId,
    this.earnedAt,
  });

  factory PartnerEarning.fromRow(Map<String, dynamic> row) => PartnerEarning(
    id: _str(row['id']),
    orderId: _str(row['order_id']),
    orderCode: _str(row['order_code']),
    title: _str(row['title']),
    gross: _num(row['gross']),
    commissionPercent: _num(row['commission_percent']),
    commission: _num(row['commission']),
    amount: _num(row['amount']),
    status: earningStatusOf(row['status']),
    payoutId: row['payout_id'] as String?,
    earnedAt: _date(row['earned_at']),
  );
}

/// A bank transfer bundling several earnings (a row of `partner_payouts`).
@immutable
class PartnerPayout {
  final String id;
  final double amount;
  final int earningsCount;
  final String reference;
  final PayoutStatus status;
  final String note;
  final DateTime? createdAt;
  final DateTime? paidAt;

  const PartnerPayout({
    required this.id,
    required this.amount,
    required this.earningsCount,
    required this.reference,
    required this.status,
    this.note = '',
    this.createdAt,
    this.paidAt,
  });

  factory PartnerPayout.fromRow(Map<String, dynamic> row) => PartnerPayout(
    id: _str(row['id']),
    amount: _num(row['amount']),
    earningsCount: _num(row['earnings_count']).toInt(),
    reference: _str(row['reference']),
    status: payoutStatusOf(row['status']),
    note: _str(row['note']),
    createdAt: _date(row['created_at']),
    paidAt: _date(row['paid_at']),
  );
}

/// Earnings + payouts for one partner id, with the totals the screen shows.
@immutable
class PartnerEarningsData {
  final List<PartnerEarning> earnings;
  final List<PartnerPayout> payouts;
  final double pending;
  final double processing;
  final double paid;
  final double onHold;
  final double thisMonth;

  const PartnerEarningsData._({
    required this.earnings,
    required this.payouts,
    required this.pending,
    required this.processing,
    required this.paid,
    required this.onHold,
    required this.thisMonth,
  });

  /// Totals are what the partner receives (`amount`, after commission).
  /// "This month" counts every earning dated in [now]'s calendar month.
  factory PartnerEarningsData.from(List<PartnerEarning> earnings, List<PartnerPayout> payouts, {DateTime? now}) {
    final today = now ?? DateTime.now();
    double sum(bool Function(PartnerEarning e) test) =>
        earnings.where(test).fold(0.0, (total, e) => total + e.amount);
    return PartnerEarningsData._(
      earnings: List.unmodifiable(earnings),
      payouts: List.unmodifiable(payouts),
      pending: sum((e) => e.status == EarningStatus.pending),
      processing: sum((e) => e.status == EarningStatus.processing),
      paid: sum((e) => e.status == EarningStatus.paid),
      onHold: sum((e) => e.status == EarningStatus.onHold),
      thisMonth: sum((e) {
        final d = e.earnedAt;
        return d != null && d.year == today.year && d.month == today.month;
      }),
    );
  }

  static final empty = PartnerEarningsData.from(const [], const []);

  bool get isEmpty => earnings.isEmpty && payouts.isEmpty;
}

/// ₹1,23,456 (Indian grouping); paise only when there are any.
String formatRupees(double value) {
  final negative = value < 0;
  final totalPaise = (value.abs() * 100).round();
  final whole = totalPaise ~/ 100;
  final paise = totalPaise % 100;
  final digits = '$whole';
  String grouped;
  if (digits.length <= 3) {
    grouped = digits;
  } else {
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  final fraction = paise == 0 ? '' : '.${paise.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}₹$grouped$fraction';
}
