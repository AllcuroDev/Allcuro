import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/centre_repository.dart';
import '../../data/models/placement_request_summary.dart';
import '../centre_providers.dart';
import '../home/centre_home_view_model.dart';

final centreRequestsViewModelProvider =
    AsyncNotifierProvider.autoDispose<CentreRequestsViewModel, List<PlacementRequestSummary>>(
      CentreRequestsViewModel.new,
    );

/// Auto-disposed so admissions reload from Supabase each time the screen opens.
class CentreRequestsViewModel extends AutoDisposeAsyncNotifier<List<PlacementRequestSummary>> {
  CentreRepository get _repository => ref.read(centreRepositoryProvider);

  @override
  Future<List<PlacementRequestSummary>> build() => _repository.pendingRequests();

  Future<void> accept(String id) => _mutate(() => _repository.acceptRequest(id));

  Future<void> decline(String id, String reason) => _mutate(() => _repository.declineRequest(id, reason));

  Future<void> waitlist(String id, String note) => _mutate(() => _repository.waitlistRequest(id, note));

  Future<void> _mutate(Future<void> Function() action) async {
    try {
      await action();
    } finally {
      state = await AsyncValue.guard(_repository.pendingRequests);
      ref.invalidate(centreHomeViewModelProvider);
    }
  }
}
