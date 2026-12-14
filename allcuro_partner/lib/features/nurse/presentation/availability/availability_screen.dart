import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../../core/provider_role.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../../auth/presentation/onboarding_view_model.dart';
import '../../data/freelance_schedule.dart';
import '../signup/nurse_signup_steps_b.dart' show skillTags;
import '../home/nurse_home_view_model.dart';
import '../nurse_providers.dart';

/// Availability. Freelancers pick the dates and times they can take visits;
/// full-time partners are rostered by ALLCURO, so they only see their skills.

class AvailabilityScreen extends ConsumerStatefulWidget {
  final VoidCallback onBack;

  const AvailabilityScreen({super.key, required this.onBack});

  @override
  ConsumerState<AvailabilityScreen> createState() => _AvailabilityScreenState();
}

class _AvailabilityScreenState extends ConsumerState<AvailabilityScreen> {
  late bool _isOnDuty;
  late String _selectedTiming;
  late DateTime _selectedDate = upcomingDates().first;
  late final TextEditingController _rateController;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(nurseRepositoryProvider);
    _isOnDuty = repo.isOnDuty;
    _selectedTiming = repo.currentShiftTiming;
    final rate = ref.read(partnerOnboardingProvider).nurseDailyRate;
    _rateController = TextEditingController(text: rate > 0 ? rate.toInt().toString() : '');
  }

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  void _toggleSkill(String skill) {
    final current = [...ref.read(partnerOnboardingProvider).nurseSkills];
    if (current.contains(skill)) {
      current.remove(skill);
    } else {
      current.add(skill);
    }
    ref.read(partnerOnboardingProvider.notifier).setNurseSkills(current);
  }

  void _toggleDuty(bool value) async {
    setState(() => _isOnDuty = value);
    await ref.read(nurseHomeViewModelProvider.notifier).toggleDutyStatus(value, timing: _selectedTiming);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            value
                ? 'You are taking visits during the times you set.'
                : 'Paused — families can’t book you and you won’t be assigned new visits.',
          ),
          backgroundColor: value ? AppColors.success : AppColors.mutedForeground,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullTime =
        ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.engagement)) == PartnerEngagement.fullTime;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: fullTime ? 'Skills & Roster' : 'My Availability',
              subtitle: fullTime ? 'ALLCURO sets your full-time shifts' : 'Set the times families can book you',
              onBack: widget.onBack,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  if (fullTime)
                    _buildRosterNote()
                  else ...[
                    _buildDutyToggleCard(),
                    const SizedBox(height: 14),
                    _buildFreelanceSchedule(),
                  ],
                  const SizedBox(height: 14),
                  _buildSkillsCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDutyToggleCard() {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _isOnDuty ? AppColors.successSoft : AppColors.secondary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              _isOnDuty ? Icons.radar_rounded : Icons.pause_circle_outline,
              color: _isOnDuty ? AppColors.success : AppColors.mutedForeground,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _isOnDuty ? 'Taking visits' : 'Paused',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _isOnDuty ? AppColors.success : AppColors.mutedForeground,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _isOnDuty
                      ? 'Families can book you during the times you set below.'
                      : 'Paused — hidden from families even during your times.',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
          Switch.adaptive(value: _isOnDuty, onChanged: _toggleDuty, activeTrackColor: AppColors.success),
        ],
      ),
    );
  }

  Widget _buildSkillsCard() {
    final skills = ref.watch(partnerOnboardingProvider).nurseSkills;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Skills & Daily Rate (optional)',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            'Optional. Pick what you are experienced in — it helps match you with the right requests.',
            style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: skillTags
                .map((tag) => _SlotChip(label: tag, selected: skills.contains(tag), onTap: () => _toggleSkill(tag)))
                .toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _rateController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Expected rate per day (₹)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) =>
                ref.read(partnerOnboardingProvider.notifier).setNurseDailyRate(double.tryParse(v.trim()) ?? 0),
          ),
        ],
      ),
    );
  }

  Widget _buildRosterNote() {
    return const Surface(
      padding: EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.badge_outlined, color: AppColors.primary, size: 24),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Full-time with ALLCURO',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                ),
                SizedBox(height: 4),
                Text(
                  'Your monthly roster is set by ALLCURO and visits are assigned to you. '
                  'To change your shifts or take leave, contact the care desk.',
                  style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Next 30 days as a strip; tap a date to see and edit the times you're free that day.
  Widget _buildFreelanceSchedule() {
    final saved = ref.watch(freelanceAvailabilityProvider);
    final dates = upcomingDates();
    final selectedKey = isoDate(_selectedDate);
    final dayWindows = windowsOn(saved, selectedKey);
    final openDays = upcoming(saved).map((w) => w.day).toSet().length;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "When you're available",
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 16, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Families can book you only during these times. Outside them you are hidden from the app and website.',
                    style: TextStyle(fontSize: 11.5, height: 1.35, color: AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            openDays == 0
                ? 'No times set yet.'
                : '$openDays day${openDays == 1 ? '' : 's'} open in the next $freelanceDaysAhead days.',
            style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 74,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: dates.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final d = dates[i];
                final key = isoDate(d);
                final selected = key == selectedKey;
                final open = saved.any((w) => w.day == key);
                final fg = selected ? AppColors.primaryForeground : AppColors.ink;
                return Semantics(
                  selected: selected,
                  button: true,
                  label: '${shortDate(d)}${open ? ', times set' : ''}',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _selectedDate = d),
                    child: Container(
                      width: 56,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.primary : AppColors.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: selected ? AppColors.primary : AppColors.border),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(weekdayShort(d), style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.75))),
                          Text(
                            '${d.day}',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                          ),
                          Text(monthShort(d), style: TextStyle(fontSize: 10.5, color: fg.withValues(alpha: 0.75))),
                          const SizedBox(height: 3),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: !open
                                  ? Colors.transparent
                                  : selected
                                  ? AppColors.primaryForeground
                                  : AppColors.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Text(
            shortDate(_selectedDate),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppColors.ink),
          ),
          const SizedBox(height: 8),
          if (dayWindows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Not available this day.', style: TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
            ),
          for (final w in dayWindows)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.schedule, size: 16, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      w.label,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit',
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    onPressed: () => _editWindow(existing: w),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.destructive),
                    onPressed: () => _removeWindow(w),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const ValueKey('add-availability'),
            onPressed: () => _editWindow(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add a time', style: TextStyle(fontWeight: FontWeight.w800)),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editWindow({AvailabilityWindow? existing}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _WindowEditor(date: existing?.start ?? _selectedDate, existing: existing),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved — families can book you during this time.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _removeWindow(AvailabilityWindow w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this time?'),
        content: Text('${shortDate(w.start)}, ${w.label}. Families won’t be able to book you then.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(freelanceAvailabilityProvider.notifier).remove(w);
    } on AvailabilityException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: AppColors.destructive));
      }
    }
  }
}

/// Pick a start and end time for one date. An end before the start means the
/// time runs overnight into the next day (up to 24 hours).
class _WindowEditor extends ConsumerStatefulWidget {
  final DateTime date;
  final AvailabilityWindow? existing;

  const _WindowEditor({required this.date, this.existing});

  @override
  ConsumerState<_WindowEditor> createState() => _WindowEditorState();
}

class _WindowEditorState extends ConsumerState<_WindowEditor> {
  late TimeOfDay _start;
  late TimeOfDay _end;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _start = e == null ? const TimeOfDay(hour: 9, minute: 0) : TimeOfDay(hour: e.start.hour, minute: e.start.minute);
    _end = e == null ? const TimeOfDay(hour: 18, minute: 0) : TimeOfDay(hour: e.end.hour, minute: e.end.minute);
  }

  int _mins(TimeOfDay t) => t.hour * 60 + t.minute;

  /// End on or before the start → it ends the next day.
  bool get _overnight => _mins(_end) <= _mins(_start);

  AvailabilityWindow get _window {
    final startMins = _mins(_start);
    final endMins = _mins(_end) + (_overnight ? 24 * 60 : 0);
    return AvailabilityWindow(
      id: widget.existing?.id,
      start: istAt(widget.date, startMins),
      end: istAt(widget.date, endMins),
    );
  }

  Future<void> _pick(bool start) async {
    final picked = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(freelanceAvailabilityProvider.notifier).save(_window);
      if (mounted) Navigator.pop(context, true);
    } on AvailabilityException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _window;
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
          Text(
            '${widget.existing == null ? 'Add a time' : 'Edit time'} · ${shortDate(widget.date)}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            'India time. Families can book you between these times.',
            style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _TimeButton(label: 'From', value: clock(w.start), onTap: () => _pick(true)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _TimeButton(label: 'To', value: clock(w.end), onTap: () => _pick(false)),
              ),
            ],
          ),
          if (_overnight) ...[
            const SizedBox(height: 8),
            const Text(
              'Ends the next day (overnight).',
              style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 12, color: AppColors.destructive)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const ValueKey('save-availability'),
              onPressed: _busy ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.primaryForeground,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
              child: Text(
                _busy ? 'Saving…' : 'Save',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimeButton extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  const _TimeButton({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SlotChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.secondary,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.ink),
        ),
      ),
    );
  }
}
