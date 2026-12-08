import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'surface.dart';

/// Average rating + review count (web: the "Your rating" card).
class RatingSummaryCard extends StatelessWidget {
  final double rating;
  final int count;

  const RatingSummaryCard({super.key, required this.rating, required this.count});

  @override
  Widget build(BuildContext context) {
    final full = rating.round().clamp(0, 5);
    return Surface(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      child: Column(
        children: [
          Text(
            '${rating.toStringAsFixed(1)} ★',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 5; i++)
                Icon(
                  i < full ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 20,
                  color: AppColors.amber,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'from $count ${count == 1 ? 'review' : 'reviews'}',
            style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
          ),
        ],
      ),
    );
  }
}
