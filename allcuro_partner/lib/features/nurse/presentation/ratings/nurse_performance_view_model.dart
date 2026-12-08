import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/auth_view_model.dart';
import '../../data/models/nurse_performance_model.dart';
import '../../data/nurse_repository.dart';
import '../nurse_providers.dart';

final nursePerformanceViewModelProvider =
    AsyncNotifierProvider<NursePerformanceViewModel, NursePerformance>(
      NursePerformanceViewModel.new,
    );

class NursePerformanceViewModel extends AsyncNotifier<NursePerformance> {
  NurseRepository get _repository => ref.read(nurseRepositoryProvider);

  @override
  Future<NursePerformance> build() async {
    final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
    return _repository.getPerformance(role: role);
  }

  Future<void> refresh() async {
    final role = ref.read(authViewModelProvider).valueOrNull?.role;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _repository.getPerformance(role: role));
  }
}
