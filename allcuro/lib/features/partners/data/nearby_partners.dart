import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../centres/data/centres_repository.dart';
import '../../centres/data/models/centre.dart';
import '../../nurses/data/models/nurse.dart';
import '../../nurses/data/nurses_repository.dart';
import 'nearby.dart';

/// Professionals a customer may see: same city as the customer, on duty,
/// and (freelancers) with a current or upcoming availability window.
/// Empty when the customer's city is unknown — screens then ask for it.
List<Nurse> nearbyNurses(List<Nurse> all, String cityKey, {DateTime? now}) {
  if (cityKey.isEmpty) return const [];
  return [
    for (final n in all)
      if (n.cityKey == cityKey &&
          bookableSoon(dutyOn: n.available, isFreelance: n.isFreelance, windows: n.windows, now: now))
        n,
  ];
}

/// Centres in the customer's city (centres have no hours; the "accepting
/// placements" switch is shown on the card and enforced at booking).
List<Centre> nearbyCentres(List<Centre> all, String cityKey) {
  if (cityKey.isEmpty) return const [];
  return [for (final c in all) if (c.cityKey == cityKey) c];
}

final nearbyNursesProvider = FutureProvider<List<Nurse>>((ref) async {
  final key = await ref.watch(customerCityKeyProvider.future);
  final all = await ref.watch(nursesRepositoryProvider).getAll();
  return nearbyNurses(all, key);
});

final nearbyCentresProvider = FutureProvider<List<Centre>>((ref) async {
  final key = await ref.watch(customerCityKeyProvider.future);
  final all = await ref.watch(centresRepositoryProvider).getAll();
  return nearbyCentres(all, key);
});

/// "No ALLCURO professionals in Pune yet" / "…near you yet" when unknown.
String noneNearbyTitle(String city, {String what = 'professionals'}) =>
    city.trim().isEmpty ? 'Set your location to see ALLCURO $what' : 'No ALLCURO $what in ${city.trim()} yet';
