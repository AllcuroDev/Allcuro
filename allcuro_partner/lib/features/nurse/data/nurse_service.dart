import '../../../core/network/partner_remote.dart';
import '../../../core/provider_role.dart';
import 'models/nurse_performance_model.dart';

/// The duty switch ("Taking visits" / "Paused") — saved as
/// `partners.is_available` (what the admin sees when assigning, shared with
/// the web portal) — plus the performance /
/// earnings summary, which has no backend yet and stays empty. Assigned visits
/// come from Supabase — see `visits_remote.dart` and `assignedVisitsProvider`.
class NurseService {
  bool _isOnDuty = false;
  ProviderRole? _loadedFor;
  String _currentShiftTiming = 'Not set';

  bool get isOnDuty => _isOnDuty;
  String get currentShiftTiming => _currentShiftTiming;

  /// Reads the saved duty status once per role.
  Future<void> loadDutyStatus(ProviderRole role) async {
    if (_loadedFor == role) return;
    _loadedFor = role;
    final row = await PartnerRemote.fetch(role);
    final saved = row?['is_available'];
    if (saved is bool) _isOnDuty = saved;
  }

  Future<bool> setDutyStatus(bool onDuty, String timing, {ProviderRole? role}) async {
    _isOnDuty = onDuty;
    _currentShiftTiming = timing;
    if (role != null) {
      await PartnerRemote.saveQuietly(role, fields: {'is_available': onDuty});
    }
    return _isOnDuty;
  }

  Future<NursePerformance> fetchPerformance() async => NursePerformance.empty;
}
