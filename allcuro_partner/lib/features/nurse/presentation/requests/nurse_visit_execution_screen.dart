import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;

import '../../../../core/app_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../../core/ui/tappable.dart';
import '../../data/models/nurse_visit_model.dart';
import '../../data/visit_location_tracker.dart';
import '../../data/visits_remote.dart';
import 'nurse_visit_view_model.dart';
import 'visit_map_card.dart';
import 'visit_report_section.dart';

/// One assigned visit, start to finish:
/// assigned → "Start travel" (live GPS on) → "I've arrived" → patient OTP →
/// in progress (countdown to the booked end, report autosaves) → complete
/// (early only with a reason) → read-only report.
class NurseVisitExecutionScreen extends ConsumerStatefulWidget {
  final String visitId;
  final VoidCallback onBack;

  const NurseVisitExecutionScreen({super.key, required this.visitId, required this.onBack});

  @override
  ConsumerState<NurseVisitExecutionScreen> createState() => _NurseVisitExecutionScreenState();
}

class _NurseVisitExecutionScreenState extends ConsumerState<NurseVisitExecutionScreen> {
  Timer? _clock;
  VisitLocationTracker? _tracker;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Re-render every second so the countdown ticks.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(nurseVisitViewModelProvider(widget.visitId)).valueOrNull?.status == VisitStatus.inProgress) {
        setState(() {});
      }
    });
    ref.listenManual(
      nurseVisitViewModelProvider(widget.visitId),
      (_, next) => _syncTracking(next.valueOrNull),
      fireImmediately: true,
    );
  }

  /// Location is shared while en route / arrived / in progress and this
  /// screen is open; it stops on completion or when the partner leaves.
  void _syncTracking(NurseVisit? visit) {
    if (visit != null && visit.status.sharesLocation && VisitsRemote.isAvailable) {
      if (_tracker == null) {
        _tracker = VisitLocationTracker(visit.id)..addListener(_onTracker);
        unawaited(_tracker!.start());
      }
    } else {
      _stopTracking();
    }
  }

  void _onTracker() {
    if (mounted) setState(() {});
  }

  void _stopTracking() {
    _tracker?.removeListener(_onTracker);
    _tracker?.dispose();
    _tracker = null;
  }

  @override
  void dispose() {
    _clock?.cancel();
    _stopTracking();
    super.dispose();
  }

  NurseVisitViewModel get _vm => ref.read(nurseVisitViewModelProvider(widget.visitId).notifier);

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? error;
    try {
      await action();
    } on VisitActionException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null || success != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error ?? success!),
          backgroundColor: error == null ? AppColors.success : AppColors.destructive,
        ),
      );
    }
  }

  Future<void> _startTravel() async {
    // Ask for location first so the customer sees the partner from the start.
    final access = await VisitLocationTracker.ensurePermission();
    if (!mounted) return;
    if (access != LocationAccess.granted) {
      _showLocationHelp(access);
      return;
    }
    await _run(_vm.startTravel, success: 'Trip started — your live location is shared with the patient.');
  }

  void _showLocationHelp(LocationAccess access) {
    final (title, body, action) = switch (access) {
      LocationAccess.serviceDisabled => (
        'Turn on location',
        'Location services are off. Turn them on so ALLCURO and the patient can follow your trip.',
        Geolocator.openLocationSettings,
      ),
      LocationAccess.deniedForever => (
        'Allow location access',
        'Location access is blocked for ALLCURO Partner. Allow it in Settings to start the trip.',
        Geolocator.openAppSettings,
      ),
      _ => (
        'Location needed',
        'ALLCURO shares your live location with the patient while you travel to and attend a visit.',
        null,
      ),
    };
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Not now')),
          if (action != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                action();
              },
              child: const Text('Open settings'),
            )
          else
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _startTravel();
              },
              child: const Text('Try again'),
            ),
        ],
      ),
    );
  }

  void _showCantMakeIt() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Can't make this visit?"),
        content: Text(
          AppConfig.supportPhone.isEmpty
              ? 'Contact ALLCURO support right away so the visit can be reassigned to another partner.'
              : 'Call ALLCURO right away so the visit can be reassigned to another partner.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          if (AppConfig.supportPhone.isNotEmpty)
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                callNumber(context, AppConfig.supportPhone);
              },
              icon: const Icon(Icons.call, size: 16),
              label: const Text('Call ALLCURO'),
            ),
        ],
      ),
    );
  }

  void _showSos() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.sosRed),
            SizedBox(width: 8),
            Text('Emergency', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.sosRed)),
          ],
        ),
        content: const Text('For a medical or safety emergency, call 112 first. Then inform ALLCURO.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          if (AppConfig.supportPhone.isNotEmpty)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                callNumber(context, AppConfig.supportPhone);
              },
              child: const Text('Call ALLCURO'),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.sosRed),
            onPressed: () {
              Navigator.pop(ctx);
              callNumber(context, '112');
            },
            icon: const Icon(Icons.phone_in_talk, size: 16),
            label: const Text('Call 112'),
          ),
        ],
      ),
    );
  }

  void _showStartOtpSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _OtpSheet(
        onSubmit: _vm.startWithOtp,
        onStarted: () {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Visit started — fill in the vital signs report.'),
              backgroundColor: AppColors.primary,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visitAsync = ref.watch(nurseVisitViewModelProvider(widget.visitId));

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: visitAsync.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
          error: (err, _) => Column(
            children: [
              ScreenHeader(title: 'Visit', onBack: widget.onBack),
              Expanded(child: Center(child: Text('Could not load this visit: $err'))),
            ],
          ),
          data: (visit) => visit == null
              ? Column(
                  children: [
                    ScreenHeader(title: 'Visit', onBack: widget.onBack),
                    const Expanded(
                      child: EmptyState(
                        icon: Icons.medical_services_outlined,
                        title: 'Visit not available',
                        message: 'This visit is no longer assigned to you. Visits ALLCURO assigns to you appear under Requests.',
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    _header(visit),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _vm.refresh,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
                          children: [
                            if (visit.status == VisitStatus.cancelled) ...[
                              const _Notice(
                                icon: Icons.cancel_outlined,
                                color: AppColors.destructive,
                                text: 'ALLCURO cancelled this visit. No action is needed.',
                              ),
                              const SizedBox(height: 14),
                            ],
                            _PatientCard(visit: visit),
                            const SizedBox(height: 14),
                            if (!visit.status.isFinished) ...[
                              VisitMapCard(visit: visit, partnerPosition: _partnerLatLng),
                              const SizedBox(height: 14),
                              _tripCard(visit),
                              const SizedBox(height: 14),
                            ],
                            if (visit.status != VisitStatus.cancelled) ...[
                              _TimerCard(visit: visit),
                              const SizedBox(height: 14),
                            ],
                            if (visit.status == VisitStatus.inProgress || visit.status == VisitStatus.completed)
                              VisitReportSection(visit: visit)
                            else if (visit.status != VisitStatus.cancelled)
                              const VisitReportLocked(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  LatLng? get _partnerLatLng {
    final p = _tracker?.position;
    return p == null ? null : LatLng(p.latitude, p.longitude);
  }

  Widget _header(NurseVisit visit) {
    final (bg, fg) = _statusColors(visit.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          IconButton(icon: const Icon(Icons.arrow_back, color: AppColors.ink), onPressed: widget.onBack),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        visit.code,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
                      child: Text(
                        visit.status.label.toUpperCase(),
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: fg),
                      ),
                    ),
                  ],
                ),
                Text(
                  visit.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
          if (!visit.status.isFinished)
            Tappable(
              onTap: _showSos,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: AppColors.sosRed, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: const Row(
                  children: [
                    Icon(Icons.emergency, color: Colors.white, size: 14),
                    SizedBox(width: 4),
                    Text('SOS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _tripCard(NurseVisit visit) {
    final (icon, title, subtitle) = switch (visit.status) {
      VisitStatus.assigned => (
        Icons.directions_car_outlined,
        'Ready to go?',
        'Tap Start travel when you leave. Your live location is shared with the patient and ALLCURO until the visit ends.',
      ),
      VisitStatus.enRoute => (
        Icons.near_me_outlined,
        'On the way',
        'Tap I\'ve arrived when you reach the patient\'s home.',
      ),
      VisitStatus.arrived => (
        Icons.home_outlined,
        'You have arrived',
        'Ask the patient or family for the 4-digit OTP in their ALLCURO app to start the visit.',
      ),
      _ => (Icons.medical_services_outlined, 'Visit in progress', 'Fill in the report below as you go.'),
    };
    final button = switch (visit.status) {
      VisitStatus.assigned => _primary('Start travel', Icons.directions_car, _startTravel),
      VisitStatus.enRoute => _primary(
        "I've arrived",
        Icons.where_to_vote_outlined,
        () => _run(_vm.markArrived, success: 'Marked as arrived.'),
      ),
      VisitStatus.arrived => _primary('Enter OTP & start visit', Icons.verified_outlined, _showStartOtpSheet),
      _ => null,
    };
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (visit.status.sharesLocation) ...[const SizedBox(height: 10), _locationStatus()],
          if (button != null) ...[const SizedBox(height: 14), button],
          if (visit.status == VisitStatus.enRoute) ...[
            const SizedBox(height: 6),
            TextButton(onPressed: _showStartOtpSheet, child: const Text('Already with the patient? Enter OTP')),
          ],
          if (visit.status == VisitStatus.assigned || visit.status == VisitStatus.enRoute)
            TextButton.icon(
              onPressed: _showCantMakeIt,
              icon: const Icon(Icons.support_agent, size: 16),
              label: const Text("Can't make it? Contact ALLCURO"),
              style: TextButton.styleFrom(foregroundColor: AppColors.mutedForeground),
            ),
        ],
      ),
    );
  }

  Widget _locationStatus() {
    final t = _tracker;
    final (color, text, fix) = switch (t?.access) {
      LocationAccess.granted when t!.lastSentAt != null => (
        AppColors.success,
        'Sharing live location (keep the app open on iPhone)',
        null,
      ),
      LocationAccess.granted || null => (AppColors.mutedForeground, 'Getting your location…', null),
      LocationAccess.serviceDisabled => (
        AppColors.destructive,
        'Location is off — the patient can\'t see you.',
        LocationAccess.serviceDisabled,
      ),
      LocationAccess.deniedForever => (
        AppColors.destructive,
        'Location access is blocked — the patient can\'t see you.',
        LocationAccess.deniedForever,
      ),
      _ => (AppColors.destructive, 'Location not shared — the patient can\'t see you.', LocationAccess.denied),
    };
    return Row(
      children: [
        Icon(Icons.my_location, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color))),
        if (fix != null)
          TextButton(
            onPressed: () {
              if (fix == LocationAccess.denied) {
                _stopTracking();
                _syncTracking(ref.read(nurseVisitViewModelProvider(widget.visitId)).valueOrNull);
              } else {
                _showLocationHelp(fix);
              }
            },
            child: const Text('Fix'),
          ),
      ],
    );
  }

  Widget _primary(String label, IconData icon, VoidCallback onPressed) {
    return ElevatedButton.icon(
      onPressed: _busy ? null : onPressed,
      icon: _busy
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
          : Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
      ),
    );
  }
}

(Color, Color) _statusColors(VisitStatus s) => switch (s) {
  VisitStatus.completed => (AppColors.successSoft, AppColors.success),
  VisitStatus.inProgress => (AppColors.coralSoft, AppColors.coral),
  VisitStatus.cancelled => (AppColors.secondary, AppColors.mutedForeground),
  _ => (AppColors.amberSoft, AppColors.warning),
};

String _clock(Duration d) {
  final s = d.inSeconds.abs();
  final h = (s ~/ 3600).toString().padLeft(2, '0');
  final m = ((s % 3600) ~/ 60).toString().padLeft(2, '0');
  final sec = (s % 60).toString().padLeft(2, '0');
  return '$h:$m:$sec';
}

String _hm(DateTime d) {
  final l = d.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '$h:${l.minute.toString().padLeft(2, '0')} ${l.hour < 12 ? 'am' : 'pm'}';
}

class _PatientCard extends StatelessWidget {
  final NurseVisit visit;

  const _PatientCard({required this.visit});

  @override
  Widget build(BuildContext context) {
    final name = visit.displayPatientName;
    final initials = name.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).map((e) => e[0]).take(2).join().toUpperCase();
    final rows = [
      ('Slot', visit.slot.isEmpty ? (visit.isInstant ? 'Instant' : '—') : visit.slot),
      ('Booked for', visit.durationLabel),
      if (visit.contactName.isNotEmpty) ('Contact', visit.contactName),
      if (visit.patientNotes.isNotEmpty) ('Notes', visit.patientNotes),
    ];
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                child: Text(
                  initials,
                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary, fontSize: 16),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink)),
                    if (visit.patientSummary.isNotEmpty)
                      Text(
                        visit.patientSummary,
                        style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      visit.title,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.coral),
                    ),
                  ],
                ),
              ),
              if (visit.contactPhone.isNotEmpty && !visit.status.isFinished)
                IconButton.filled(
                  tooltip: 'Call ${visit.contactPhone}',
                  onPressed: () => callNumber(context, visit.contactPhone),
                  icon: const Icon(Icons.phone_in_talk, size: 18),
                  style: IconButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 10),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 84,
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
                    ),
                  ),
                  Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5, color: AppColors.ink, height: 1.3))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Before the OTP: the booked length. In progress: a countdown to `ends_at`,
/// then overtime. Completed: how long it actually took.
class _TimerCard extends StatelessWidget {
  final NurseVisit visit;

  const _TimerCard({required this.visit});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final started = visit.startedAt;
    final ends = visit.endsAt;
    String label;
    String value;
    String? detail;
    var color = AppColors.ink;
    var accent = AppColors.primary;
    switch (visit.status) {
      case VisitStatus.inProgress when ends != null:
        final left = ends.difference(now);
        if (left.isNegative) {
          label = 'Booked time is up — overtime';
          value = '+${_clock(left)}';
          color = AppColors.warning;
          accent = AppColors.warning;
        } else {
          label = 'Time left in the booked visit';
          value = _clock(left);
          color = AppColors.coral;
          accent = AppColors.coral;
        }
        detail = '${started == null ? '' : 'Started ${_hm(started)} · '}ends ${_hm(ends)}';
      case VisitStatus.completed when started != null && visit.completedAt != null:
        label = 'Visit duration';
        value = _clock(visit.completedAt!.difference(started));
        detail = '${_hm(started)} – ${_hm(visit.completedAt!)} · booked ${visit.durationLabel}';
      default:
        label = 'Booked duration';
        value = visit.durationLabel;
        detail = 'The timer starts when the patient\'s OTP is accepted.';
    }
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(Icons.timer_outlined, color: accent, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
                Text(detail, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _Notice({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color))),
        ],
      ),
    );
  }
}

/// Enter the patient's 4-digit OTP. A wrong code comes back as `false`; a
/// lock / state error as [VisitActionException] — both shown inline.
class _OtpSheet extends StatefulWidget {
  final Future<bool> Function(String otp) onSubmit;
  final VoidCallback onStarted;

  const _OtpSheet({required this.onSubmit, required this.onStarted});

  @override
  State<_OtpSheet> createState() => _OtpSheetState();
}

class _OtpSheetState extends State<_OtpSheet> {
  static const wrongOtp =
      'Wrong OTP — ask the patient/family for the 4-digit code in their ALLCURO app. After 5 wrong tries the visit locks.';

  final _otp = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _otp.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 4-digit OTP');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      if (!await widget.onSubmit(code)) error = wrongOtp;
    } on VisitActionException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
      widget.onStarted();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
      _otp.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Start visit',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const Text(
            'Ask the patient / family for the 4-digit visit OTP in their ALLCURO app.',
            style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('visit-otp'),
            controller: _otp,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 8),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: '• • • •',
              counterText: '',
              filled: true,
              fillColor: AppColors.background,
              errorText: _error,
              errorMaxLines: 3,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _busy ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.primaryForeground,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('Verify OTP & start visit', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
