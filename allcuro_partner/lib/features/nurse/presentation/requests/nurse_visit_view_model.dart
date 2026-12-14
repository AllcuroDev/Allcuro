import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/nurse_visit_model.dart';
import '../../data/visits_remote.dart';
import '../visits/assigned_visits_provider.dart';

final nurseVisitViewModelProvider = AsyncNotifierProvider.autoDispose.family<NurseVisitViewModel, NurseVisit?, String>(
  NurseVisitViewModel.new,
);

enum ReportSaveState { idle, saving, saved, failed }

/// Whether the last report edit reached the server (per visit).
final reportSaveStateProvider = StateProvider.autoDispose.family<ReportSaveState, String>(
  (ref, _) => ReportSaveState.idle,
);

/// One assigned visit (by order id) and the partner's actions on it, all
/// through the `orders.sql` RPCs. Null when the visit isn't (or is no longer)
/// visible to this partner. Server errors are thrown as
/// [VisitActionException] for the screen to show; the visit stays on screen.
class NurseVisitViewModel extends AutoDisposeFamilyAsyncNotifier<NurseVisit?, String> {
  static const autosaveDelay = Duration(seconds: 1);

  Timer? _saveTimer;
  VisitReport? _unsaved;
  bool _disposed = false;

  String get _id => arg;

  @override
  Future<NurseVisit?> build(String arg) async {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _saveTimer?.cancel();
      final pending = _unsaved;
      if (pending != null) unawaited(VisitsRemote.saveReport(arg, pending).catchError((_) {}));
    });

    // Realtime updates to the list (admin reassigns / cancels…) flow in here.
    ref.listen(assignedVisitsProvider, (_, next) {
      final list = next.valueOrNull;
      final current = state.valueOrNull;
      if (list == null || current == null) return;
      final fresh = list.where((v) => v.id == _id).firstOrNull;
      if (fresh == null) return;
      state = AsyncValue.data(_merge(current, fresh));
    });

    List<NurseVisit> list;
    try {
      list = await ref.read(assignedVisitsProvider.future);
    } catch (_) {
      list = const [];
    }
    return list.where((v) => v.id == arg).firstOrNull ?? await VisitsRemote.fetchOne(arg);
  }

  /// Keeps the partner's local report edits over an older server copy while
  /// the visit is running.
  NurseVisit _merge(NurseVisit local, NurseVisit server) {
    if (local.status == VisitStatus.inProgress && server.status == VisitStatus.inProgress) {
      return server.copyWith(report: local.report);
    }
    return server;
  }

  void _apply(NurseVisit visit) {
    final current = state.valueOrNull;
    state = AsyncValue.data(current == null ? visit : _merge(current, visit));
    ref.read(assignedVisitsProvider.notifier).upsert(visit);
  }

  Future<void> refresh() async {
    final fresh = await VisitsRemote.fetchOne(_id);
    if (fresh != null) _apply(fresh);
  }

  /// "Start travel" → en_route.
  Future<void> startTravel() async => _apply(await VisitsRemote.tripUpdate(_id, VisitStatus.enRoute.db));

  /// "I've arrived" → arrived.
  Future<void> markArrived() async => _apply(await VisitsRemote.tripUpdate(_id, VisitStatus.arrived.db));

  /// Starts the visit with the patient's OTP. False for a wrong OTP (the
  /// server returns the row unchanged); throws [VisitActionException] when
  /// it's locked after 5 wrong tries or can't be started.
  Future<bool> startWithOtp(String otp) async {
    final visit = await VisitsRemote.startVisit(_id, otp);
    _apply(visit);
    return visit.status == VisitStatus.inProgress;
  }

  /// Applies a report edit at once and autosaves it (debounced).
  void updateReport(VisitReport Function(VisitReport report) change) {
    final current = state.valueOrNull;
    if (current == null || current.status != VisitStatus.inProgress) return;
    final report = change(current.report).copyWith(updatedAt: DateTime.now());
    state = AsyncValue.data(current.copyWith(report: report));
    _unsaved = report;
    _saveTimer?.cancel();
    _saveTimer = Timer(autosaveDelay, _flush);
  }

  Future<void> _flush() async {
    final report = _unsaved;
    if (report == null) return;
    _unsaved = null;
    void mark(ReportSaveState s) {
      if (!_disposed) ref.read(reportSaveStateProvider(_id).notifier).state = s;
    }

    mark(ReportSaveState.saving);
    try {
      await VisitsRemote.saveReport(_id, report);
      mark(ReportSaveState.saved);
    } catch (_) {
      _unsaved ??= report; // retried with the next edit
      mark(ReportSaveState.failed);
    }
  }

  /// Completes the visit with the patient's END OTP. False for a wrong OTP
  /// (the server returns the row unchanged). [earlyReason] is required
  /// (≥ 10 chars) before the booked time is up — checked here and again by
  /// the server.
  Future<bool> complete({String? earlyReason, required String endOtp}) async {
    final visit = state.valueOrNull;
    if (visit == null) throw const VisitActionException('This visit is no longer available.');
    final blocker = visit.completionBlocker(DateTime.now(), earlyReason: earlyReason);
    if (blocker != null) throw VisitActionException(blocker);
    _saveTimer?.cancel();
    _unsaved = null;
    // Send a given reason as is: the server decides "early" by its own clock
    // and ignores the reason once the booked time is over.
    final done = await VisitsRemote.completeVisit(_id, visit.report, earlyReason, endOtp);
    _apply(done);
    return done.status == VisitStatus.completed;
  }
}
