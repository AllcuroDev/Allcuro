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
          content: Text(value ? 'You are taking visits on the dates you picked.' : 'Paused — you won’t be assigned new visits.'),
          backgroundColor: value ? AppColors.success : AppColors.mutedForeground,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullTime = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.engagement)) == PartnerEngagement.fullTime;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: fullTime ? 'Skills & Roster' : 'My Availability',
              subtitle: fullTime ? 'ALLCURO sets your full-time shifts' : 'Choose the dates and times you can take visits',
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
                      ? 'ALLCURO assigns nearby visits on your open dates.'
                      : 'Turn on to get visits on your open dates.',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: _isOnDuty,
            onChanged: _toggleDuty,
            activeTrackColor: AppColors.success,
          ),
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
            onChanged: (v) => ref
                .read(partnerOnboardingProvider.notifier)
                .setNurseDailyRate(double.tryParse(v.trim()) ?? 0),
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

  /// Next 30 days as a strip; tap a date, then the time slots you're free. Saves as you tap.
  Widget _buildFreelanceSchedule() {
    final saved = ref.watch(freelanceAvailabilityProvider);
    final notifier = ref.read(freelanceAvailabilityProvider.notifier);
    final dates = upcomingDates();
    final selectedKey = isoDate(_selectedDate);
    final slots = saved[selectedKey] ?? const <String>[];
    final wholeDay = slots.length == timeSlots.length;
    final openDays = saved.length;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Dates & times you're free",
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
          ),
          const SizedBox(height: 4),
          Text(
            'Block your dates in advance — ALLCURO assigns nearby visits only in these slots. '
            '${openDays == 0 ? 'No dates open yet.' : '$openDays day${openDays == 1 ? '' : 's'} open in the next 30 days.'}',
            style: const TextStyle(fontSize: 11.5, height: 1.35, color: AppColors.mutedForeground),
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
                final open = saved.containsKey(key);
                final fg = selected ? AppColors.primaryForeground : AppColors.ink;
                return Semantics(
                  selected: selected,
                  button: true,
                  label: '${shortDate(d)}${open ? ', ${saved[key]!.length} slots open' : ''}',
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
                          Text('${d.day}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg)),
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  shortDate(_selectedDate),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppColors.ink),
                ),
              ),
              TextButton(
                onPressed: () => notifier.setDay(_selectedDate, wholeDay ? const [] : timeSlots.map((t) => t.key).toList()),
                child: Text(wholeDay ? 'Clear day' : 'Whole day', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.6,
            children: [
              for (final t in timeSlots)
                _TimeSlotTile(
                  slot: t,
                  selected: slots.contains(t.key),
                  onTap: () => notifier.setDay(
                    _selectedDate,
                    slots.contains(t.key) ? slots.where((k) => k != t.key).toList() : [...slots, t.key],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimeSlotTile extends StatelessWidget {
  final TimeSlot slot;
  final bool selected;
  final VoidCallback onTap;

  const _TimeSlotTile({required this.slot, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.primarySoft : AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(slot.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink)),
              Text(slot.time, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SlotChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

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
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.ink,
          ),
        ),
      ),
    );
  }
}
