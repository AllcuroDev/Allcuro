import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../partners/data/nearby.dart';

/// Two choices, like other booking apps: "As soon as possible" or "Schedule a
/// time" (a day from today to +7, then an exact time). Nothing is chosen until
/// the customer taps. A freelancer's hours are shown for the chosen day.
class VisitTimePicker extends StatefulWidget {
  final VisitTime? value;
  final ValueChanged<VisitTime> onChanged;

  /// Booking a chosen partner: their availability applies.
  final bool partner;
  final bool dutyOn;
  final bool isFreelance;
  final List<AvailabilityWindow> windows;
  final String name;

  /// "Delivery" wording for equipment orders.
  final String asapHint;

  const VisitTimePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.partner = false,
    this.dutyOn = true,
    this.isFreelance = false,
    this.windows = const [],
    this.name = 'This professional',
    this.asapHint = 'A professional is assigned right away',
  });

  @override
  State<VisitTimePicker> createState() => _VisitTimePickerState();
}

class _VisitTimePickerState extends State<VisitTimePicker> {
  DateTime? _day;

  @override
  void initState() {
    super.initState();
    final at = widget.value?.at;
    if (at != null) _day = DateTime(at.year, at.month, at.day);
  }

  bool get _asapOpen =>
      !widget.partner ||
      availableAt(dutyOn: widget.dutyOn, isFreelance: widget.isFreelance, windows: widget.windows, at: DateTime.now());

  Future<void> _pickTime(DateTime day) async {
    final now = DateTime.now();
    final current = widget.value?.at;
    final initial = current != null
        ? TimeOfDay.fromDateTime(current)
        : TimeOfDay.fromDateTime(now.add(const Duration(hours: 1)));
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute - initial.minute % 15),
      helpText: 'Arrival time · ${dayName(day)}',
    );
    if (picked == null || !mounted) return;
    widget.onChanged(VisitTime.scheduled(DateTime(day.year, day.month, day.day, picked.hour, picked.minute)));
  }

  void _chooseDay(DateTime day) {
    setState(() => _day = day);
    final at = widget.value?.at;
    // Keep the chosen clock time on the new day; otherwise ask for one.
    if (at != null) {
      widget.onChanged(VisitTime.scheduled(DateTime(day.year, day.month, day.day, at.hour, at.minute)));
    } else {
      widget.onChanged(const VisitTime.scheduled(null));
      _pickTime(day);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final at = v?.at;
    final scheduling = v != null && !v.asap;
    final problem = v == null
        ? null
        : visitTimeProblem(
            v,
            partner: widget.partner,
            dutyOn: widget.dutyOn,
            isFreelance: widget.isFreelance,
            windows: widget.windows,
            name: widget.name,
          );
    final freelancerHints = widget.partner && widget.isFreelance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (freelancerHints) ...[
          Text(
            '${widget.name}: ${availabilityLabel(widget.windows)}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
          ),
          const SizedBox(height: 8),
        ],
        _Choice(
          key: const ValueKey('time-asap'),
          icon: Icons.bolt_rounded,
          title: asapSlotLabel,
          subtitle: _asapOpen
              ? widget.asapHint
              : widget.isFreelance
                  ? "${widget.name} isn't free right now"
                  : "${widget.name} isn't taking visits right now",
          selected: v?.asap == true,
          enabled: _asapOpen,
          onTap: () => widget.onChanged(const VisitTime.asap()),
        ),
        const SizedBox(height: 8),
        _Choice(
          key: const ValueKey('time-schedule'),
          icon: Icons.event_rounded,
          title: 'Schedule a time',
          subtitle: at != null ? scheduleLabel(at) : 'Pick a day and time in the next $scheduleDaysAhead days',
          selected: scheduling,
          onTap: () {
            if (!scheduling) widget.onChanged(VisitTime.scheduled(at));
          },
        ),
        if (scheduling) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 58,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final d in scheduleDays())
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _DayChip(day: d, selected: _day == d, onTap: () => _chooseDay(d)),
                  ),
              ],
            ),
          ),
          if (_day != null) ...[
            if (freelancerHints) ...[
              const SizedBox(height: 6),
              Text(
                dayAvailabilityLabel(widget.windows, _day!),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.mutedForeground),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('time-pick'),
              onPressed: () => _pickTime(_day!),
              icon: const Icon(Icons.schedule_rounded, size: 18),
              label: Text(at != null ? 'Time: ${formatClock(at)} · change' : 'Choose a time'),
            ),
          ],
        ],
        if (problem != null && v?.complete == true) ...[
          const SizedBox(height: 8),
          Text(problem, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.destructive)),
        ],
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.secondary : AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? AppColors.primary : AppColors.mutedForeground,
              size: 18,
            ),
            const SizedBox(width: 10),
            Icon(icon, size: 18, color: enabled ? AppColors.primary : AppColors.mutedForeground),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: enabled ? AppColors.ink : AppColors.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  final DateTime day;
  final bool selected;
  final VoidCallback onTap;

  const _DayChip({required this.day, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = dayName(day);
    final top = name == 'Today' || name == 'Tomorrow' ? name : name.split(' ').first;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        width: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              top,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: selected ? Colors.white : AppColors.ink),
            ),
            Text(
              '${day.day} ${formatDay(day).split(' ').last}',
              style: TextStyle(fontSize: 11, color: selected ? Colors.white : AppColors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}
