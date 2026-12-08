import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/centre_repository.dart';
import '../../data/models/placement_request_summary.dart';
import '../centre_providers.dart';

/// The admission numbers `CentreHomeScreen` shows (from `orders`). Bed
/// occupancy is not here: the screen reads the rooms from
/// `partnerOnboardingProvider` (`centre_rooms`), the same list
/// `RoomInventoryScreen` edits, so the two never drift apart.
class CentreHomeSummary {
  final int pendingRequestCount;
  final int admittedThisMonth;
  final List<PlacementRequestSummary> previewRequests;

  const CentreHomeSummary({
    required this.pendingRequestCount,
    required this.admittedThisMonth,
    required this.previewRequests,
  });
}

final centreHomeViewModelProvider =
    AsyncNotifierProvider.autoDispose<CentreHomeViewModel, CentreHomeSummary>(
      CentreHomeViewModel.new,
    );

/// Auto-disposed so admissions reload from Supabase each time the screen opens.
class CentreHomeViewModel extends AutoDisposeAsyncNotifier<CentreHomeSummary> {
  CentreRepository get _repository => ref.read(centreRepositoryProvider);

  @override
  Future<CentreHomeSummary> build() async {
    final results = await Future.wait([
      _repository.pendingRequests(),
      _repository.admittedThisMonth(),
    ]);
    final requests = results[0] as List<PlacementRequestSummary>;
    final admitted = results[1] as int;

    return CentreHomeSummary(
      pendingRequestCount: requests.length,
      admittedThisMonth: admitted,
      previewRequests: requests.take(2).toList(),
    );
  }
}
