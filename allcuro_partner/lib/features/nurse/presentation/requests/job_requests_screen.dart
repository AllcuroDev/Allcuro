import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/app_shell.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../visits/assigned_visits_provider.dart';
import '../visits/visit_card.dart';

/// Visits ALLCURO has assigned to this partner and not yet finished. There is
/// no accept / decline: the admin assigns, and a partner who can't make it
/// contacts ALLCURO from the visit screen to have it reassigned.
class JobRequestsScreen extends ConsumerWidget {
  final ValueChanged<int> onTabSelected;
  final VoidCallback onProfileTap;
  final void Function(String visitId) onOpenRequest;

  const JobRequestsScreen({
    super.key,
    required this.onTabSelected,
    required this.onProfileTap,
    required this.onOpenRequest,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visitsAsync = ref.watch(assignedVisitsProvider);

    return ProviderShell(
      role: ref.watch(authViewModelProvider).valueOrNull?.role ?? ProviderRole.nurse,
      currentIndex: 1,
      onTabSelected: onTabSelected,
      onProfileTap: onProfileTap,
      initials: ref.watch(authViewModelProvider).valueOrNull?.initials ?? 'P',
      child: RefreshIndicator(
        onRefresh: () => ref.read(assignedVisitsProvider.notifier).refresh(),
        child: ListView(
          padding: EdgeInsets.zero,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const ScreenHeader(title: 'Requests', subtitle: 'Visits ALLCURO has assigned to you'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: visitsAsync.when(
                data: (visits) {
                  final open = visits.where((v) => !v.status.isFinished).toList();
                  if (open.isEmpty) {
                    return const EmptyState(
                      icon: Icons.inbox_outlined,
                      title: 'No visits assigned yet',
                      message: "When ALLCURO assigns you a home visit it appears here right away.",
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                          'ASSIGNED TO YOU',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ),
                      for (final v in open)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: VisitCard(visit: v, onTap: () => onOpenRequest(v.id)),
                        ),
                      const Text(
                        "Can't make a visit? Open it and tap \"Contact ALLCURO\" so it can be reassigned.",
                        style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                      ),
                    ],
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(child: Text('Could not load your visits: $error')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
