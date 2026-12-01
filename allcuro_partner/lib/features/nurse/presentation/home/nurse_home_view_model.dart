import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/provider_role.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../data/models/nurse_visit_model.dart';
import '../../data/nurse_repository.dart';
import '../nurse_providers.dart';
import '../visits/assigned_visits_provider.dart';

/// Aggregated view of everything `NurseHomeScreen` shows — derived from the
/// live assigned-visits list plus the local duty toggle.
class NurseHomeSummary {
  /// Assigned visits not started yet.
  final int upcomingCount;
  final int completedCount;

  /// The visit to act on now (in progress, else furthest along, else next).
  final NurseVisit? currentVisit;

  /// A few upcoming visits for the "Assigned to you" preview.
  final List<NurseVisit> previewVisits;
  final bool isOnDuty;
  final String shiftTiming;

  const NurseHomeSummary({
    required this.upcomingCount,
    required this.completedCount,
    required this.currentVisit,
    required this.previewVisits,
    required this.isOnDuty,
    required this.shiftTiming,
  });
}

final nurseHomeViewModelProvider = AsyncNotifierProvider<NurseHomeViewModel, NurseHomeSummary>(
  NurseHomeViewModel.new,
);

class NurseHomeViewModel extends AsyncNotifier<NurseHomeSummary> {
  NurseRepository get _repository => ref.read(nurseRepositoryProvider);

  @override
  Future<NurseHomeSummary> build() async {
    final visits = await ref.watch(assignedVisitsProvider.future);
    final role = ref.read(authViewModelProvider).valueOrNull?.role;
    if (role != null && role.usesNurseShell) await _repository.loadDutyStatus(role);
    final current = currentVisitOf(visits);
    final upcoming = visits.where((v) => v.status.isUpcoming).toList();
    return NurseHomeSummary(
      upcomingCount: upcoming.length,
      completedCount: visits.where((v) => v.status == VisitStatus.completed).length,
      currentVisit: current,
      previewVisits: upcoming.where((v) => v.id != current?.id).take(2).toList(),
      isOnDuty: _repository.isOnDuty,
      shiftTiming: _repository.currentShiftTiming,
    );
  }

  Future<void> toggleDutyStatus(bool onDuty, {String? timing}) async {
    final t = timing ?? _repository.currentShiftTiming;
    final role = ref.read(authViewModelProvider).valueOrNull?.role;
    await _repository.setDutyStatus(onDuty, t, role: role != null && role.usesNurseShell ? role : null);
    ref.invalidateSelf();
  }
}
