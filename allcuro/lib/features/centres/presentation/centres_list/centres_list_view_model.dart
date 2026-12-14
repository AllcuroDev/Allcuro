import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../partners/data/nearby_partners.dart';
import '../../data/models/centre.dart';

class CentresListViewModel extends AsyncNotifier<List<Centre>> {
  @override
  Future<List<Centre>> build() {
    return ref.watch(nearbyCentresProvider.future);
  }
}

final centresListViewModelProvider =
    AsyncNotifierProvider<CentresListViewModel, List<Centre>>(CentresListViewModel.new);
