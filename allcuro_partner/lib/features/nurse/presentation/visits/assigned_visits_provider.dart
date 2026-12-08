import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/provider_role.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../data/models/nurse_visit_model.dart';
import '../../data/visits_remote.dart';

final assignedVisitsProvider = AsyncNotifierProvider<AssignedVisitsNotifier, List<NurseVisit>>(
  AssignedVisitsNotifier.new,
);

/// The latest visit the admin assigned while the app was open — the shell
/// shows a "New visit assigned" banner for it.
final newVisitAssignedProvider = StateProvider<NurseVisit?>((ref) => null);

/// Orders the admin assigned to this partner (for the active role), kept live
/// with realtime: a new assignment, a reassignment away or a cancellation
/// shows up without a refresh. Empty in demo builds or before the partner has
/// a `partners` row.
class AssignedVisitsNotifier extends AsyncNotifier<List<NurseVisit>> {
  String? _partnerId;

  @override
  Future<List<NurseVisit>> build() async {
    final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
    _partnerId = null;
    if (role == null || !role.usesNurseShell || !VisitsRemote.isAvailable) return const [];

    final partnerId = await VisitsRemote.partnerId(role);
    if (partnerId == null) return const [];
    _partnerId = partnerId;

    final channel = VisitsRemote.watch(partnerId, _onChange);
    if (channel != null) ref.onDispose(() => VisitsRemote.unwatch(channel));

    // A reassignment to someone else isn't delivered by realtime (RLS hides
    // the row), so refetch when the app comes back and once a minute while
    // it's in the foreground — same as the web portal (nurse/orders.ts).
    final lifecycle = AppLifecycleListener(onResume: () => unawaited(refresh()));
    final poll = Timer.periodic(const Duration(seconds: 60), (_) {
      final appState = WidgetsBinding.instance.lifecycleState;
      if (appState == null || appState == AppLifecycleState.resumed) unawaited(refresh());
    });
    ref.onDispose(() {
      lifecycle.dispose();
      poll.cancel();
    });
    return sortVisits(await VisitsRemote.fetchAssigned(partnerId));
  }

  Future<void> refresh() async {
    final partnerId = _partnerId;
    if (partnerId == null) {
      ref.invalidateSelf();
      await future;
      return;
    }
    final next = await AsyncValue.guard(() async => sortVisits(await VisitsRemote.fetchAssigned(partnerId)));
    // Keep showing the last good list if a background refetch fails (offline).
    if (next.hasError && state.hasValue) return;
    state = next;
  }

  /// Puts a row an RPC returned into the list straight away.
  void upsert(NurseVisit visit) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncValue.data(sortVisits([visit, ...current.where((v) => v.id != visit.id)]));
  }

  void _onChange(PostgresChangePayload payload) {
    final current = state.valueOrNull ?? const <NurseVisit>[];
    final row = payload.newRecord;
    if (payload.eventType == PostgresChangeEvent.delete || row.isEmpty) {
      final id = payload.oldRecord['id'];
      state = AsyncValue.data(current.where((v) => v.id != id).toList());
      return;
    }
    final visit = NurseVisit.tryFromOrder(row);
    if (visit == null) return;
    if (row['partner_id'] != _partnerId) {
      // Reassigned to someone else.
      state = AsyncValue.data(current.where((v) => v.id != visit.id).toList());
      return;
    }
    final isNew = !current.any((v) => v.id == visit.id);
    state = AsyncValue.data(sortVisits([visit, ...current.where((v) => v.id != visit.id)]));
    if (isNew && visit.status.isUpcoming) {
      debugPrint('[visits] new visit assigned: ${visit.code}');
      ref.read(newVisitAssignedProvider.notifier).state = visit;
    }
  }
}

/// Active first, then upcoming (most advanced trip first, then oldest
/// assignment), then finished (latest first).
List<NurseVisit> sortVisits(Iterable<NurseVisit> visits) {
  int rank(VisitStatus s) => switch (s) {
    VisitStatus.inProgress => 0,
    VisitStatus.arrived => 1,
    VisitStatus.enRoute => 2,
    VisitStatus.assigned => 3,
    VisitStatus.completed || VisitStatus.cancelled => 4,
  };
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  return visits.toList()..sort((a, b) {
    final r = rank(a.status).compareTo(rank(b.status));
    if (r != 0) return r;
    if (a.status.isFinished) {
      return (b.completedAt ?? b.scheduleDate ?? epoch).compareTo(a.completedAt ?? a.scheduleDate ?? epoch);
    }
    return (a.assignedAt ?? a.createdAt ?? epoch).compareTo(b.assignedAt ?? b.createdAt ?? epoch);
  });
}

/// The visit the home card should push: in progress, else the furthest along
/// trip, else the next assigned one.
NurseVisit? currentVisitOf(List<NurseVisit> visits) {
  for (final v in visits) {
    if (!v.status.isFinished) return v;
  }
  return null;
}
