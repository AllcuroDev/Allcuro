import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/surface.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../data/models/nurse_visit_model.dart';
import '../../data/visits_remote.dart';
import 'nurse_visit_view_model.dart';
import 'visit_otp_sheet.dart';

/// ALLCURO's "Vital Signs & Visit Report", filled in after the patient's start
/// OTP: the 3-interval vitals log, services rendered, patient condition,
/// clinical notes and both acknowledgements. Edits are saved as they're made;
/// once the visit is completed the report is shown read-only.
/// Mirrors `allcuro_web/src/partner/nurse/VisitExecutionPage.tsx`.
class VisitReportSection extends ConsumerWidget {
  final NurseVisit visit;

  const VisitReportSection({super.key, required this.visit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = visit.status == VisitStatus.completed;
    final report = visit.report;
    final vm = ref.read(nurseVisitViewModelProvider(visit.id).notifier);
    final panels = <_ReportStep, Widget>{
      _ReportStep.vitals: _VitalsLogCard(visitId: visit.id, report: report, readOnly: readOnly),
      _ReportStep.services: _CheckGroupCard(
        icon: Icons.checklist_rounded,
        title: 'Medical & clinical services rendered',
        items: [for (final s in servicesRendered) (label: s, alert: false)],
        checked: report.services,
        readOnly: readOnly,
        onToggle: (label, on) => vm.updateReport(
          (r) => r.copyWith(services: on ? {...r.services, label} : ({...r.services}..remove(label))),
        ),
      ),
      _ReportStep.condition: _CheckGroupCard(
        icon: Icons.person_search_outlined,
        title: 'Patient condition & assessment',
        items: patientConditions,
        checked: report.conditions,
        readOnly: readOnly,
        onToggle: (label, on) => vm.updateReport(
          (r) => r.copyWith(conditions: on ? {...r.conditions, label} : ({...r.conditions}..remove(label))),
        ),
      ),
      _ReportStep.notes: _NotesAndSignaturesCard(visitId: visit.id, report: report, readOnly: readOnly),
      _ReportStep.finish: _CompletionFooter(visit: visit),
    };

    // A submitted report is read top to bottom.
    if (readOnly) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReportHeaderCard(visit: visit),
          for (final step in _ReportStep.values) ...[
            SizedBox(height: step == _ReportStep.finish ? 20 : 14),
            panels[step]!,
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReportHeaderCard(visit: visit),
        const SizedBox(height: 14),
        _ReportStepper(report: report, panels: panels),
      ],
    );
  }
}

/// The report's sections, filled one at a time.
enum _ReportStep {
  vitals('Vital signs'),
  services('Services'),
  condition('Condition'),
  notes('Notes & signatures'),
  finish('Complete');

  final String label;

  const _ReportStep(this.label);

  /// Whether this section has what completing the visit needs (mirrors
  /// [VisitReport.missing]).
  bool isDone(VisitReport r) => switch (this) {
    _ReportStep.vitals =>
      r.reading(VitalInterval.arrival).isCoreComplete &&
          r.reading(VitalInterval.mid).isValid &&
          r.reading(VitalInterval.departure).isCoreComplete,
    _ReportStep.services => r.services.isNotEmpty,
    _ReportStep.condition => r.conditions.isNotEmpty,
    _ReportStep.notes => r.partnerSignature.trim().length >= 2 && r.patientSignature.trim().length >= 2,
    _ReportStep.finish => false,
  };
}

/// One section of the report on screen at a time, with a step bar on top and
/// Back / Next below, so the partner never has to scroll through the lot.
class _ReportStepper extends StatefulWidget {
  final VisitReport report;
  final Map<_ReportStep, Widget> panels;

  const _ReportStepper({required this.report, required this.panels});

  @override
  State<_ReportStepper> createState() => _ReportStepperState();
}

class _ReportStepperState extends State<_ReportStepper> {
  final _topKey = GlobalKey();
  late _ReportStep _step = _ReportStep.values.firstWhere(
    (s) => s != _ReportStep.finish && !s.isDone(widget.report),
    orElse: () => _ReportStep.finish,
  );

  void _go(_ReportStep step) {
    setState(() => _step = step);
    final ctx = _topKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const steps = _ReportStep.values;
    final index = _step.index;
    final last = _step == _ReportStep.finish;
    return Column(
      key: _topKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              for (final s in steps) Expanded(child: _stepChip(s)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        KeyedSubtree(key: ValueKey(_step), child: widget.panels[_step]!),
        const SizedBox(height: 14),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: index == 0 ? null : () => _go(steps[index - 1]),
              icon: const Icon(Icons.chevron_left_rounded, size: 18),
              label: const Text('Back'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: last
                  ? Text(
                      'Step ${index + 1} of ${steps.length}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                    )
                  : ElevatedButton(
                      onPressed: () => _go(steps[index + 1]),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'Next: ${steps[index + 1].label}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 18),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stepChip(_ReportStep s) {
    final active = s == _step;
    final done = s.isDone(widget.report);
    final (dotBg, dotFg, border) = active
        ? (AppColors.primary, Colors.white, AppColors.primary)
        : done
        ? (AppColors.successSoft, AppColors.success, AppColors.success)
        : (AppColors.card, AppColors.mutedForeground, AppColors.border);
    return Semantics(
      button: true,
      selected: active,
      label: 'Step ${s.index + 1}: ${s.label}${done ? ', done' : ''}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('report-step-${s.name}'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => _go(s),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: dotBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: border, width: 1.5),
                ),
                child: done && !active
                    ? Icon(Icons.check_rounded, size: 16, color: dotFg)
                    : Text(
                        '${s.index + 1}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: dotFg),
                      ),
              ),
              const SizedBox(height: 4),
              Text(
                s.label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? AppColors.primary : AppColors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown until the patient's OTP has started the visit.
class VisitReportLocked extends StatelessWidget {
  const VisitReportLocked({super.key});

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: const Row(
        children: [
          Icon(Icons.lock_outline_rounded, color: AppColors.mutedForeground, size: 20),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Vital signs & visit report',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
                ),
                SizedBox(height: 2),
                Text(
                  "Unlocks once you enter the patient's OTP to start the visit.",
                  style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _date(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
}

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'am' : 'pm'}';
}

Widget _cardTitle(IconData icon, String title, {Color color = AppColors.primary, Widget? trailing}) {
  return Row(
    children: [
      Icon(icon, color: color, size: 18),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
        ),
      ),
      ?trailing,
    ],
  );
}

class _ReportHeaderCard extends ConsumerWidget {
  final NurseVisit visit;

  const _ReportHeaderCard({required this.visit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authViewModelProvider).valueOrNull;
    final name = session?.practitionerIdentity?.fullName.trim() ?? '';
    final rows = [
      ('Patient name', visit.displayPatientName),
      if (visit.patientSummary.isNotEmpty) ('Age / gender', visit.patientSummary),
      ('Address / booking ID', '${visit.fullAddress} · ${visit.code}'),
      ('Date of visit', _date((visit.startedAt ?? DateTime.now()).toLocal())),
      ('Visit type', visit.title),
      if (name.isNotEmpty) ('Attending', name),
      ('Visit time', [visit.slot, visit.durationLabel].where((s) => s.isNotEmpty).join(' · ')),
    ];
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            Icons.assignment_outlined,
            'Vital Signs & Visit Report',
            trailing: visit.status == VisitStatus.inProgress ? _SaveIndicator(visitId: visit.id) : null,
          ),
          const SizedBox(height: 12),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      label.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(value, style: const TextStyle(fontSize: 12.5, color: AppColors.ink, height: 1.3)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "Saving…" / "Saved" / "Not saved" for the report autosave.
class _SaveIndicator extends ConsumerWidget {
  final String visitId;

  const _SaveIndicator({required this.visitId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (text, color) = switch (ref.watch(reportSaveStateProvider(visitId))) {
      ReportSaveState.idle => ('', AppColors.mutedForeground),
      ReportSaveState.saving => ('Saving…', AppColors.mutedForeground),
      ReportSaveState.saved => ('Saved', AppColors.success),
      ReportSaveState.failed => ('Not saved — check connection', AppColors.destructive),
    };
    return Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    );
  }
}

/// The vitals log, one interval at a time (segmented tabs) — a wide 3-column
/// table doesn't fit a phone.
class _VitalsLogCard extends ConsumerStatefulWidget {
  final String visitId;
  final VisitReport report;
  final bool readOnly;

  const _VitalsLogCard({required this.visitId, required this.report, required this.readOnly});

  @override
  ConsumerState<_VitalsLogCard> createState() => _VitalsLogCardState();
}

class _VitalsLogCardState extends ConsumerState<_VitalsLogCard> {
  VitalInterval _active = VitalInterval.arrival;
  final _controllers = <(VitalInterval, VitalField), TextEditingController>{};

  TextEditingController _controller(VitalInterval i, VitalField f) =>
      _controllers.putIfAbsent((i, f), () => TextEditingController(text: widget.report.reading(i)[f]));

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _update(VitalReading Function(VitalReading r) change) {
    final interval = _active;
    ref
        .read(nurseVisitViewModelProvider(widget.visitId).notifier)
        .updateReport((r) => r.withReading(interval, change(r.reading(interval))));
  }

  @override
  Widget build(BuildContext context) {
    final reading = widget.report.reading(_active);
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(
            Icons.monitor_heart_outlined,
            'Vital Signs Monitoring Log',
            color: AppColors.coral,
            trailing: const Text('3 intervals', style: TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: Row(children: [for (final i in VitalInterval.values) Expanded(child: _tab(i))]),
          ),
          const SizedBox(height: 6),
          Text(
            _active.title + (_active.optional ? ' (optional)' : ''),
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 8),
          for (final f in VitalField.values) _row(f, reading),
          if (!widget.readOnly)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                '* BP, pulse, SpO2 and temperature are required at arrival and departure. Mid-visit is optional.',
                style: TextStyle(fontSize: 11, color: AppColors.mutedForeground, height: 1.3),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tab(VitalInterval i) {
    final r = widget.report.reading(i);
    final selected = i == _active;
    final mark = !r.isValid ? ' !' : (r.isCoreComplete ? ' ✓' : '');
    final markColor = !r.isValid ? AppColors.sosRed : AppColors.success;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('vitals-tab-${i.name}'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => setState(() => _active = i),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.card : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Text.rich(
            TextSpan(
              text: i.short,
              children: [
                TextSpan(
                  text: mark,
                  style: TextStyle(color: markColor),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: selected ? AppColors.primary : AppColors.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(VitalField f, VitalReading reading) {
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: f.label,
            children: [
              if (f.core)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(color: AppColors.coral),
                ),
            ],
          ),
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        Text(f.unit, style: const TextStyle(fontSize: 10.5, color: AppColors.mutedForeground)),
      ],
    );

    if (widget.readOnly) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: label),
            Text(
              reading.formatted(f),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
            ),
          ],
        ),
      );
    }

    final error = reading.errorFor(f);
    final (formatters, keyboard) = switch (f) {
      VitalField.bloodPressure => (
        [FilteringTextInputFormatter.allow(RegExp(r'[\d/]')), LengthLimitingTextInputFormatter(7)],
        TextInputType.datetime,
      ),
      VitalField.temperature => (
        [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), LengthLimitingTextInputFormatter(5)],
        const TextInputType.numberWithOptions(decimal: true),
      ),
      _ => ([FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)], TextInputType.number),
    };
    final extra = switch (f) {
      VitalField.pulse => _dropdown(
        reading.pulseRhythm,
        pulseRhythms,
        (v) => _update((r) => r.copyWith(pulseRhythm: v)),
      ),
      VitalField.bloodSugar => _dropdown(
        reading.sugarContext,
        sugarContexts,
        (v) => _update((r) => r.copyWith(sugarContext: v)),
      ),
      VitalField.temperature => _dropdown(
        reading.tempUnit,
        tempUnits,
        (v) => _update((r) => r.copyWith(tempUnit: v)),
        display: (v) => '°$v',
      ),
      _ => null,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Padding(padding: const EdgeInsets.only(top: 6), child: label),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: error != null ? AppColors.sosRed : AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: ValueKey('vital-${_active.name}-${f.name}'),
                          controller: _controller(_active, f),
                          keyboardType: keyboard,
                          inputFormatters: formatters,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 10),
                            border: InputBorder.none,
                            hintText: f == VitalField.temperature && reading.tempUnit == 'C' ? '37.0' : f.hint,
                          ),
                          onChanged: (v) => _update((r) => r.withValue(f, v)),
                        ),
                      ),
                      ?extra,
                    ],
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, left: 2),
                    child: Text(error, style: const TextStyle(fontSize: 10.5, color: AppColors.sosRed)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dropdown(
    String value,
    List<String> options,
    ValueChanged<String> onChanged, {
    String Function(String)? display,
  }) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: value,
        isDense: true,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.mutedForeground),
        items: [for (final o in options) DropdownMenuItem(value: o, child: Text(display?.call(o) ?? o))],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

class _CheckGroupCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<({String label, bool alert})> items;
  final Set<String> checked;
  final bool readOnly;
  final void Function(String label, bool on) onToggle;

  const _CheckGroupCard({
    required this.icon,
    required this.title,
    required this.items,
    required this.checked,
    required this.readOnly,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            icon,
            title,
            trailing: Text(
              '${checked.length} ticked',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primary),
            ),
          ),
          const SizedBox(height: 8),
          for (final item in items)
            _CheckRow(
              title: item.label,
              alert: item.alert,
              isDone: checked.contains(item.label),
              onChanged: readOnly ? null : (v) => onToggle(item.label, v ?? false),
            ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  final String title;
  final bool alert;
  final bool isDone;
  final ValueChanged<bool?>? onChanged;

  const _CheckRow({required this.title, required this.alert, required this.isDone, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final color = alert ? AppColors.sosRed : (isDone ? AppColors.ink : AppColors.mutedForeground);
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!isDone),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: isDone,
                onChanged: onChanged,
                activeColor: alert ? AppColors.sosRed : AppColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 12.5, fontWeight: isDone ? FontWeight.w700 : FontWeight.w500, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotesAndSignaturesCard extends ConsumerStatefulWidget {
  final String visitId;
  final VisitReport report;
  final bool readOnly;

  const _NotesAndSignaturesCard({required this.visitId, required this.report, required this.readOnly});

  @override
  ConsumerState<_NotesAndSignaturesCard> createState() => _NotesAndSignaturesCardState();
}

class _NotesAndSignaturesCardState extends ConsumerState<_NotesAndSignaturesCard> {
  late final _notes = TextEditingController(text: widget.report.notes);
  late final _partner = TextEditingController(text: widget.report.partnerSignature);
  late final _patient = TextEditingController(text: widget.report.patientSignature);

  @override
  void dispose() {
    _notes.dispose();
    _partner.dispose();
    _patient.dispose();
    super.dispose();
  }

  NurseVisitViewModel get _vm => ref.read(nurseVisitViewModelProvider(widget.visitId).notifier);

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(Icons.edit_note_rounded, 'Clinical notes, advice & prescriptions'),
          const SizedBox(height: 10),
          if (widget.readOnly)
            Text(
              r.notes.trim().isEmpty ? 'No notes.' : r.notes,
              style: const TextStyle(fontSize: 12.5, color: AppColors.ink, height: 1.4),
            )
          else
            TextField(
              key: const ValueKey('visit-notes'),
              controller: _notes,
              minLines: 3,
              maxLines: 8,
              maxLength: 2000,
              style: const TextStyle(fontSize: 13, color: AppColors.ink),
              decoration: InputDecoration(
                hintText:
                    'Write doctor/nurse notes, diagnosis, prescribed medicines, dietary advice, or follow-up instructions…',
                hintMaxLines: 3,
                hintStyle: const TextStyle(fontSize: 12),
                filled: true,
                fillColor: AppColors.background,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
              onChanged: (v) => _vm.updateReport((r) => r.copyWith(notes: v)),
            ),
          const Divider(height: 24, color: AppColors.border),
          const Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Acknowledgment: ',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                TextSpan(text: visitAcknowledgment),
              ],
            ),
            style: TextStyle(
              fontSize: 11.5,
              fontStyle: FontStyle.italic,
              color: AppColors.mutedForeground,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          _signature(
            key: const ValueKey('sign-partner'),
            controller: _partner,
            label: 'ATTENDING DOCTOR / NURSE — TYPE YOUR NAME',
            value: r.partnerSignature,
            signedAt: r.partnerSignedAt,
            onChanged: (v) => _vm.updateReport((r) => r.signedByPartner(v)),
          ),
          const SizedBox(height: 16),
          _signature(
            key: const ValueKey('sign-patient'),
            controller: _patient,
            label: 'PATIENT / CAREGIVER — TYPE THEIR NAME',
            value: r.patientSignature,
            signedAt: r.patientSignedAt,
            onChanged: (v) => _vm.updateReport((r) => r.signedByPatient(v)),
          ),
        ],
      ),
    );
  }

  Widget _signature({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String value,
    required DateTime? signedAt,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      children: [
        if (widget.readOnly)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
            ),
          )
        else
          TextField(
            key: key,
            controller: controller,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
            decoration: const InputDecoration(
              hintText: 'Type name',
              isDense: true,
              enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: AppColors.border)),
              focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: AppColors.primary, width: 1.5)),
            ),
            onChanged: onChanged,
          ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.3,
            color: AppColors.primary,
          ),
        ),
        if (signedAt != null && value.trim().isNotEmpty)
          Text(
            'Signed ${_date(signedAt)}, ${_time(signedAt)}',
            style: const TextStyle(fontSize: 10.5, color: AppColors.mutedForeground),
          ),
      ],
    );
  }
}

class _CompletionFooter extends ConsumerStatefulWidget {
  final NurseVisit visit;

  const _CompletionFooter({required this.visit});

  @override
  ConsumerState<_CompletionFooter> createState() => _CompletionFooterState();
}

class _CompletionFooterState extends ConsumerState<_CompletionFooter> {
  bool _busy = false;

  /// Early → reason first. Then the family's END OTP finishes the visit (the
  /// sheet is the confirmation). If the server's clock says the booked time
  /// isn't over (this phone's clock is ahead), ask for a reason and retry
  /// with the code that was just accepted.
  Future<void> _complete() async {
    final visit = widget.visit;
    final vm = ref.read(nurseVisitViewModelProvider(visit.id).notifier);
    String? reason;
    if (visit.isEarlyAt(DateTime.now())) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => _EarlyFinishDialog(endsAt: visit.endsAt!),
      );
      if (reason == null) return;
    }
    if (!mounted) return;
    String? retryCode;
    var done = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VisitOtpSheet.end(
        onSubmit: (code) async {
          try {
            return await vm.complete(earlyReason: reason, endOtp: code);
          } on VisitActionException catch (e) {
            if (reason == null && visit.endsAt != null && e.message.contains('booked time')) {
              retryCode = code;
              return true; // close the sheet; the reason dialog follows
            }
            rethrow;
          }
        },
        onDone: () => done = retryCode == null,
      ),
    );
    if (!mounted) return;
    String? error;
    final code = retryCode;
    if (code != null) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => _EarlyFinishDialog(endsAt: visit.endsAt!),
      );
      if (reason == null || !mounted) return;
      setState(() => _busy = true);
      try {
        done = await vm.complete(earlyReason: reason, endOtp: code);
        if (!done) error = 'Wrong end OTP — try again.';
      } on VisitActionException catch (e) {
        error = e.message;
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }
    if (!done && error == null) return; // sheet closed without finishing
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error ?? 'Visit completed — report submitted.'),
        backgroundColor: error == null ? AppColors.success : AppColors.destructive,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visit = widget.visit;
    if (visit.status == VisitStatus.completed) {
      final out = visit.completedAt?.toLocal();
      final early = visit.earlyFinishReason?.trim() ?? '';
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.successSoft, borderRadius: BorderRadius.circular(AppRadius.xl)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.check_circle, color: AppColors.success, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Visit Completed',
                    style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.success),
                  ),
                  Text(
                    'Your visit report was submitted${out == null ? '' : ' at ${_time(out)}'}.',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                  ),
                  if (early.isNotEmpty)
                    Text(
                      'Finished early: $early',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final missing = visit.report.missing;
    final early = visit.isEarlyAt(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (missing.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.amberSoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Before you can complete the visit:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.ink),
                ),
                const SizedBox(height: 4),
                for (final m in missing)
                  Text('•  $m', style: const TextStyle(fontSize: 12, color: AppColors.ink, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ] else if (early) ...[
          const Text(
            "The booked time isn't over yet — finishing now needs a reason, which ALLCURO reviews.",
            style: TextStyle(fontSize: 12, color: AppColors.mutedForeground, height: 1.35),
          ),
          const SizedBox(height: 10),
        ],
        ElevatedButton.icon(
          key: const ValueKey('complete-visit'),
          onPressed: _busy || missing.isNotEmpty ? null : _complete,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : const Icon(Icons.task_alt_rounded, size: 18),
          label: Text(
            early ? 'Finish Early & Submit Report' : 'Complete Visit & Submit Report',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            elevation: 0,
          ),
        ),
      ],
    );
  }
}

/// Asks why the partner is leaving before the booked time; pops the reason
/// (≥ 10 characters) or null when cancelled.
class _EarlyFinishDialog extends StatefulWidget {
  final DateTime endsAt;

  const _EarlyFinishDialog({required this.endsAt});

  @override
  State<_EarlyFinishDialog> createState() => _EarlyFinishDialogState();
}

class _EarlyFinishDialogState extends State<_EarlyFinishDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = NurseVisit.isValidEarlyReason(_reason.text);
    final left = widget.endsAt.difference(DateTime.now());
    final mins = left.inMinutes < 1 ? 1 : left.inMinutes;
    return AlertDialog(
      title: const Text('Finish before the booked time?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'About $mins min of the booked visit is left. Tell ALLCURO why you are finishing early — '
            'this is shared with the admin team.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('early-reason'),
            controller: _reason,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            maxLength: 300,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'e.g. Patient was shifted to hospital by family',
              helperText: 'At least ${NurseVisit.minEarlyReasonLength} characters',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, _reason.text.trim()) : null,
          child: const Text('Finish early'),
        ),
      ],
    );
  }
}
