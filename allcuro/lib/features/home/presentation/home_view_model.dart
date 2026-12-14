import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../centres/data/models/centre.dart';
import '../../nurses/data/models/nurse.dart';
import '../../partners/data/nearby_partners.dart';

class HomeData {
  final List<Centre> centres;
  final List<Nurse> nurses;

  const HomeData({required this.centres, required this.nurses});
}

/// Composes two feature repositories — the home dashboard has no data of
/// its own, it's a curated view over centres and nurses in the customer's
/// city (see nearby_partners.dart).
class HomeViewModel extends AsyncNotifier<HomeData> {
  @override
  Future<HomeData> build() async {
    final results = await Future.wait([
      ref.watch(nearbyCentresProvider.future),
      ref.watch(nearbyNursesProvider.future),
    ]);
    return HomeData(centres: results[0] as List<Centre>, nurses: results[1] as List<Nurse>);
  }
}

final homeViewModelProvider = AsyncNotifierProvider<HomeViewModel, HomeData>(HomeViewModel.new);
