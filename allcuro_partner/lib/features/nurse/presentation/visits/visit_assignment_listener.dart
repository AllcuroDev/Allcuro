import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../notifications/presentation/notifications_provider.dart';
import 'assigned_visits_provider.dart';
import 'visit_card.dart';

/// Wraps the nurse / doctor / physio shell: keeps the assigned-visits
/// realtime subscription alive and shows a "New visit assigned" banner when
/// the admin assigns one while the app is open — unless the notifications
/// inbox is live, which announces the same assignment (no duplicate banner).
class VisitAssignmentListener extends ConsumerWidget {
  final Widget child;
  final void Function(String visitId) onOpenVisit;

  const VisitAssignmentListener({super.key, required this.child, required this.onOpenVisit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(assignedVisitsProvider.select((_) => null)); // subscribe while the shell is up
    ref.listen(newVisitAssignedProvider, (_, visit) {
      if (visit == null) return;
      ref.read(newVisitAssignedProvider.notifier).state = null;
      if (ref.read(notificationsLiveProvider)) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(newVisitMessage(visit)),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          action: SnackBarAction(label: 'Open', textColor: Colors.white, onPressed: () => onOpenVisit(visit.id)),
        ),
      );
    });
    return child;
  }
}
