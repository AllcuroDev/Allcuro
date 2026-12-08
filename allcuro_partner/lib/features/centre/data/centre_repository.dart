import 'centre_service.dart';
import 'models/placement_request_summary.dart';

/// Thin domain layer over [CentreService] — view models talk to this,
/// never to the data source directly.
class CentreRepository {
  final CentreService _service;

  CentreRepository(this._service);

  Future<List<PlacementRequestSummary>> pendingRequests() =>
      _service.fetchPendingRequests();

  Future<int> admittedThisMonth() => _service.fetchAdmittedThisMonth();

  Future<void> acceptRequest(String id) => _service.acceptRequest(id);

  Future<void> declineRequest(String id, String reason) => _service.declineRequest(id, reason);

  Future<void> waitlistRequest(String id, String note) => _service.waitlistRequest(id, note);
}
