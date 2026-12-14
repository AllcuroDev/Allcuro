import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/nurse.dart';
import '../../../partners/data/nearby_partners.dart';

class NursesListViewModel extends AsyncNotifier<List<Nurse>> {
  @override
  Future<List<Nurse>> build() {
    return ref.watch(nearbyNursesProvider.future);
  }
}

final nursesListViewModelProvider =
    AsyncNotifierProvider<NursesListViewModel, List<Nurse>>(NursesListViewModel.new);
