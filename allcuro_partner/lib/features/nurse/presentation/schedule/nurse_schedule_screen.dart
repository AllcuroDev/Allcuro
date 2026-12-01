import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/app_shell.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../data/models/nurse_visit_model.dart';
import '../visits/assigned_visits_provider.dart';
import '../visits/visit_card.dart';

enum _ScheduleFilter { upcoming, ongoing, completed }

/// Assigned and past visits, grouped by day and filterable by status. The
/// filter is transient UI state; the visits come from [assignedVisitsProvider].
class NurseScheduleScreen extends ConsumerStatefulWidget {
  final ValueChanged<int> onTabSelected;
  final VoidCallback onProfileTap;
  final void Function(String visitId) onOpenVisit;

  const NurseScheduleScreen({
    super.key,
    required this.onTabSelected,
    required this.onProfileTap,
    required this.onOpenVisit,
  });

  @override
  ConsumerState<NurseScheduleScreen> createState() => _NurseScheduleScreenState();
}

class _NurseScheduleScreenState extends ConsumerState<NurseScheduleScreen> {
  _ScheduleFilter _filter = _ScheduleFilter.upcoming;

  bool _matches(NurseVisit v) => switch (_filter) {
    _ScheduleFilter.upcoming => v.status.isUpcoming,
    _ScheduleFilter.ongoing => v.status == VisitStatus.inProgress,
    _ScheduleFilter.completed => v.status.isFinished,
  };

  @override
  Widget build(BuildContext context) {
    final visitsAsync = ref.watch(assignedVisitsProvider);

    return ProviderShell(
      role: ref.watch(authViewModelProvider).valueOrNull?.role ?? ProviderRole.nurse,
      currentIndex: 2,
      onTabSelected: widget.onTabSelected,
      onProfileTap: widget.onProfileTap,
      initials: ref.watch(authViewModelProvider).valueOrNull?.initials ?? 'P',
      child: RefreshIndicator(
        onRefresh: () => ref.read(assignedVisitsProvider.notifier).refresh(),
        child: ListView(
          padding: EdgeInsets.zero,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const ScreenHeader(title: 'Schedule', subtitle: 'Your assigned and past visits'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Row(
                children: _ScheduleFilter.values.map((f) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _FilterChip(
                      label: switch (f) {
                        _ScheduleFilter.upcoming => 'Upcoming',
                        _ScheduleFilter.ongoing => 'Ongoing',
                        _ScheduleFilter.completed => 'Completed',
                      },
                      selected: f == _filter,
                      onTap: () => setState(() => _filter = f),
                    ),
                  );
                }).toList(),
              ),
            ),
            visitsAsync.when(
              data: (visits) {
                final filtered = visits.where(_matches).toList();
                if (filtered.isEmpty) {
                  return const EmptyState(
                    icon: Icons.event_available_outlined,
                    title: 'No visits here yet',
                    message: 'Visits ALLCURO assigns to you show up on your schedule here.',
                  );
                }
                final groups = <String, List<NurseVisit>>{};
                for (final v in filtered) {
                  groups.putIfAbsent(_dayLabel(v.scheduleDate), () => []).add(v);
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final entry in groups.entries) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8, top: 4),
                          child: Text(
                            entry.key.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                        ),
                        for (final v in entry.value)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: VisitCard(visit: v, onTap: () => widget.onOpenVisit(v.id)),
                          ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text('Could not load your schedule: $error')),
            ),
          ],
        ),
      ),
    );
  }
}

String _dayLabel(DateTime? d) {
  if (d == null) return 'Date not set';
  final today = DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final diff = day.difference(DateTime(today.year, today.month, today.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == -1) return 'Yesterday';
  if (diff == 1) return 'Tomorrow';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
    );
    return Material(
      color: selected ? AppColors.primary : AppColors.card,
      shape: shape,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.primaryForeground : AppColors.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}
