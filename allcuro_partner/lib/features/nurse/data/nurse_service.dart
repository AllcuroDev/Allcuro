import 'models/nurse_performance_model.dart';

/// Nurse-side local state that has no backend yet: the duty toggle and the
/// performance / earnings summary (which starts and stays empty, so screens
/// show honest empty states). Assigned visits come from Supabase — see
/// `visits_remote.dart` and `assignedVisitsProvider`.
class NurseService {
  bool _isOnDuty = false;
  String _currentShiftTiming = 'Not set';

  bool get isOnDuty => _isOnDuty;
  String get currentShiftTiming => _currentShiftTiming;

  Future<bool> setDutyStatus(bool onDuty, String timing) async {
    _isOnDuty = onDuty;
    _currentShiftTiming = timing;
    return _isOnDuty;
  }

  Future<NursePerformance> fetchPerformance() async => NursePerformance.empty;
}
