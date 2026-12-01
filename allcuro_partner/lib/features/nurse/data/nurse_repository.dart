import 'models/nurse_performance_model.dart';
import 'nurse_service.dart';

class NurseRepository {
  final NurseService _service;

  NurseRepository(this._service);

  bool get isOnDuty => _service.isOnDuty;
  String get currentShiftTiming => _service.currentShiftTiming;

  Future<bool> setDutyStatus(bool onDuty, String timing) => _service.setDutyStatus(onDuty, timing);

  Future<NursePerformance> getPerformance() => _service.fetchPerformance();
}
