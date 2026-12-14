import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_config.dart';
import 'nearby.dart' show formatMonth;

/// One `partner_reviews_public` row: stars, the text, and the month only —
/// never who wrote it.
@immutable
class PartnerReview {
  final int rating;
  final String text;
  final DateTime? month;

  const PartnerReview({required this.rating, required this.text, this.month});

  factory PartnerReview.fromRow(Map<String, dynamic> r) => PartnerReview(
        rating: (r['rating'] as num?)?.round().clamp(1, 5) ?? 0,
        text: (r['review'] ?? '').toString().trim(),
        month: DateTime.tryParse('${r['reviewed_month'] ?? ''}')?.toLocal(),
      );

  String get monthLabel => month == null ? '' : formatMonth(month!);
}

/// Newest reviews of a partner (`partners.id`); empty when offline / none.
final partnerReviewsProvider = FutureProvider.family<List<PartnerReview>, String>((ref, partnerId) async {
  final client = supabaseOrNull;
  if (client == null || partnerId.isEmpty) return const [];
  try {
    final rows = await client
        .from('partner_reviews_public')
        .select('rating, review, reviewed_month')
        .eq('partner_id', partnerId)
        .order('reviewed_month', ascending: false)
        .limit(30);
    return [for (final r in rows) PartnerReview.fromRow(r)];
  } catch (e) {
    debugPrint('partner_reviews_public: $e');
    return const [];
  }
});
