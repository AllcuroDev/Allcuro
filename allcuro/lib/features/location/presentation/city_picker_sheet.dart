import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/content/site_contact.dart';
import '../../../core/theme/app_theme.dart';
import '../../notifications/presentation/notifications_providers.dart';
import 'location_sheet.dart';
import 'location_view_model.dart';

/// The city a signed-out visitor picked from the admin's "Cities served"
/// list (`site_settings.contact.cities`). Mirrors the website's `selectCity` /
/// `useCity` (allcuro_web/src/state/location.ts). [pickedByHand] is true once
/// they chose one this session — a city picked by hand wins over the
/// auto-detected area.
class SelectedCity {
  final String city;
  final bool pickedByHand;

  const SelectedCity({this.city = '', this.pickedByHand = false});
}

class SelectedCityNotifier extends StateNotifier<SelectedCity> {
  static const _key = 'location.selected_city';

  SelectedCityNotifier() : super(const SelectedCity()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key) ?? '';
    if (mounted && saved.isNotEmpty && !state.pickedByHand) state = SelectedCity(city: saved);
  }

  Future<void> select(String city) async {
    state = SelectedCity(city: city, pickedByHand: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, city);
  }
}

final selectedCityProvider = StateNotifierProvider<SelectedCityNotifier, SelectedCity>((ref) => SelectedCityNotifier());

/// What the header shows for a signed-out visitor: the auto-detected area
/// when there is one (and no city was picked by hand), else the chosen city,
/// else the first city served.
final guestPlaceLabelProvider = Provider<String>((ref) {
  final picked = ref.watch(selectedCityProvider);
  final cities = ref.watch(siteContactProvider).valueOrNull?.cities ?? defaultServedCities;
  final city = picked.city.isNotEmpty ? picked.city : (cities.isNotEmpty ? cities.first : 'Bengaluru');
  final current = ref.watch(locationViewModelProvider).currentAddress;
  if (!picked.pickedByHand && current.id == 'gps') {
    final detected = current.shortAddress.trim();
    if (detected.isNotEmpty) return detected;
  }
  return city;
});

/// Opens the right picker for the location header: signed in → saved
/// addresses ([LocationSheet]); signed out → the served-city list.
Future<void> openLocationPicker(BuildContext context) {
  final signedIn = ProviderScope.containerOf(context, listen: false).read(isSignedInProvider);
  return signedIn ? LocationSheet.show(context) : CityPickerSheet.show(context);
}

/// "Select your city" for signed-out visitors (web CityPicker in LocationButton.tsx).
class CityPickerSheet extends ConsumerWidget {
  const CityPickerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CityPickerSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cities = ref.watch(siteContactProvider).valueOrNull?.cities ?? defaultServedCities;
    final picked = ref.watch(selectedCityProvider).city;
    final current = picked.isNotEmpty ? picked : (cities.isNotEmpty ? cities.first : '');
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
              ),
              const Text(
                'Select your city',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
              const SizedBox(height: 4),
              const Text(
                'Sign in to save the exact address for visits and deliveries.',
                style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
              ),
              const SizedBox(height: 14),
              for (final c in cities)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    onTap: () {
                      ref.read(selectedCityProvider.notifier).select(c);
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.of(context).pop();
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('📍 Showing care in $c'),
                          backgroundColor: AppColors.primary,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: c == current ? AppColors.primarySoft : AppColors.card,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(color: c == current ? AppColors.primary : AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.location_on_rounded, size: 20, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              c,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                          ),
                          if (c == current) const Icon(Icons.check_rounded, size: 20, color: AppColors.primary),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
