import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart';
import 'location_view_model.dart';

const _askedKey = 'location.asked_once';

/// On the first launch, explains why the location helps and then asks for the
/// permission (the system prompt only appears after "Allow"). Asked once:
/// later launches read the location silently when it was granted.
Future<void> askLocationOnce(BuildContext context, WidgetRef ref) async {
  final SharedPreferences prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {
    return;
  }
  if (prefs.getBool(_askedKey) == true) return;
  final notifier = ref.read(locationViewModelProvider.notifier);
  if (await LocationViewModel.locationPermissionGranted()) {
    await prefs.setBool(_askedKey, true);
    return;
  }
  if (!await LocationViewModel.locationPermissionAskable()) return;
  await prefs.setBool(_askedKey, true);
  if (!context.mounted) return;
  final allow = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
              child: const Icon(Icons.my_location_rounded, color: AppColors.primary, size: 28),
            ),
            const SizedBox(height: 14),
            const Text(
              'Find care near you',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            const Text(
              'Allow your location to see nurses and doctors in your city and to fill in '
              'your address for you. You can always edit it.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.mutedForeground),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('location-allow'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Allow location'),
              ),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          ],
        ),
      ),
    ),
  );
  if (allow != true) return;
  try {
    await notifier.useCurrentGpsLocation(requestPermission: true, onlyIfUnset: true);
  } catch (_) {}
}
