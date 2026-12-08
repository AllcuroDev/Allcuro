import '../../../core/provider_role.dart';
import 'models/nurse_performance_model.dart';
import 'nurse_service.dart';

class NurseRepository {
  final NurseService _service;

  NurseRepository(this._service);

  bool get isOnDuty => _service.isOnDuty;
  String get currentShiftTiming => _service.currentShiftTiming;

  Future<void> loadDutyStatus(ProviderRole role) => _service.loadDutyStatus(role);

  Future<bool> setDutyStatus(bool onDuty, String timing, {ProviderRole? role}) =>
      _service.setDutyStatus(onDuty, timing, role: role);

  Future<NursePerformance> getPerformance({ProviderRole? role}) => _service.fetchPerformance(role: role);
}
