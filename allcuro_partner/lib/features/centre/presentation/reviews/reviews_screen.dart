import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/partner_remote.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/rating_summary_card.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';

/// `partners.rating` / `review_count` for the centre — the only real numbers
/// so far (an admin keeps them on the row), same as the web portal.
final centreRatingProvider = FutureProvider.autoDispose<(double, int)?>((ref) async {
  final row = await PartnerRemote.fetch(ProviderRole.centre);
  final rating = num.tryParse('${row?['rating'] ?? ''}')?.toDouble();
  final count = (row?['review_count'] as num?)?.toInt() ?? 0;
  return rating == null || count <= 0 ? null : (rating, count);
});

/// Centre reviews & ratings, pushed from the centre home tools grid. Shows the
/// centre's rating and review count; individual family reviews (and replies)
/// will be listed here once there's a reviews backend.
class ReviewsScreen extends ConsumerWidget {
  final VoidCallback onBack;

  const ReviewsScreen({super.key, required this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rating = ref.watch(centreRatingProvider);
    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(title: 'Reviews & ratings', onBack: onBack),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  switch (rating) {
                    AsyncData(value: (final avg, final count)?) => RatingSummaryCard(rating: avg, count: count),
                    AsyncLoading() => const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                      ),
                    _ => const Surface(
                        child: EmptyState(
                          icon: Icons.star_outline_rounded,
                          title: 'No reviews yet',
                          message:
                              'Families can review your centre after a stay. Their ratings and comments will show up here.',
                        ),
                      ),
                  },
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
