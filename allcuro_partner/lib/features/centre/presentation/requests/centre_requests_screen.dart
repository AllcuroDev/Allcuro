import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/auth_view_model.dart';
import '../../../auth/presentation/onboarding_view_model.dart';
import '../../../../core/verification_status.dart';
import '../../../../core/provider_role.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/app_shell.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../data/models/placement_request_summary.dart';
import 'centre_requests_view_model.dart';

/// Paid admissions booked with this centre (`orders`, type 'centre'): accept,
/// decline (reason required) or waitlist (optional note) through
/// `centre_respond_admission` — same rules as the web portal's Requests page.
class CentreRequestsScreen extends ConsumerWidget {
  final ValueChanged<int> onTabSelected;
  final VoidCallback onProfileTap;

  const CentreRequestsScreen({
    super.key,
    required this.onTabSelected,
    required this.onProfileTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(centreRequestsViewModelProvider);
    final notifier = ref.read(centreRequestsViewModelProvider.notifier);
    final session = ref.watch(authViewModelProvider).valueOrNull;
    final isLive = session?.centreVerificationStatus == CentreVerificationStatus.verified;
    // Beds from centre_rooms (the same list Rooms & Beds edits), like the web portal.
    final rooms = ref.watch(partnerOnboardingProvider).rooms;
    final totalBeds = rooms.fold<int>(0, (n, r) => n + r.beds.length);
    final vacantBeds = rooms.fold<int>(0, (n, r) => n + r.beds.where((b) => !b.occupied).length);

    return ProviderShell(
      role: ProviderRole.centre,
      currentIndex: 1,
      onTabSelected: onTabSelected,
      onProfileTap: onProfileTap,
      initials: ref.watch(authViewModelProvider).valueOrNull?.initials ?? 'P',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const ScreenHeader(
            title: 'Requests',
            subtitle: 'Placement requests waiting for your response',
          ),
          if (!isLive)
            const _Note(
              icon: Icons.schedule_outlined,
              text: "Your centre isn't live yet. Families can send placement requests once ALLCURO verifies your facility.",
            ),
          _Note(
            icon: Icons.hotel_outlined,
            positive: vacantBeds > 0,
            text: totalBeds == 0
                ? 'No beds added yet — add your rooms so families can see availability.'
                : vacantBeds > 0
                ? '$vacantBeds bed${vacantBeds == 1 ? '' : 's'} vacant right now.'
                : 'All beds are occupied — consider waitlisting new requests.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: requestsAsync.when(
              data: (requests) => requests.isEmpty
                  ? const EmptyState(
                      icon: Icons.inbox_outlined,
                      title: 'No placement requests yet',
                      message: "You'll see them here once families start booking.",
                    )
                  : Column(
                      children: requests
                          .map(
                            (r) => Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: _PlacementCard(
                                request: r,
                                onAccept: () => _run(context, () => notifier.accept(r.id), 'Admission accepted'),
                                onDecline: () async {
                                  final reason = await _askNote(context, title: 'Decline admission', label: 'Why are you declining?', required: true);
                                  if (reason == null || !context.mounted) return;
                                  await _run(context, () => notifier.decline(r.id, reason), 'Admission declined');
                                },
                                onWaitlist: r.isWaitlisted
                                    ? null
                                    : () async {
                                        final note = await _askNote(context, title: 'Waitlist admission', label: 'Note for the family (optional)');
                                        if (note == null || !context.mounted) return;
                                        await _run(context, () => notifier.waitlist(r.id, note), 'Added to waitlist');
                                      },
                              ),
                            ),
                          )
                          .toList(),
                    ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) =>
                  Center(child: Text('Could not load requests: $error')),
            ),
          ),
        ],
      ),
    );
  }
}

/// A one-line status note above the list (web `.p-note`).
class _Note extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool positive;

  const _Note({required this.icon, required this.text, this.positive = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: positive ? AppColors.primarySoft : AppColors.secondary,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: positive ? AppColors.primary : AppColors.mutedForeground),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.ink, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _run(BuildContext context, Future<void> Function() action, String done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    messenger.showSnackBar(SnackBar(content: Text(done), backgroundColor: AppColors.success));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not update: ${_cleanError(e)}')));
  }
}

String _cleanError(Object e) {
  final s = e.toString();
  final m = RegExp(r'message: ([^,]+)').firstMatch(s);
  return (m?.group(1) ?? s).trim();
}

/// A note for decline / waitlist. Null when cancelled.
Future<String?> _askNote(BuildContext context, {required String title, required String label, bool required = false}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          maxLength: 500,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: required && controller.text.trim().isEmpty
                ? null
                : () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ),
  ).whenComplete(controller.dispose);
}

class _PlacementCard extends StatelessWidget {
  final PlacementRequestSummary request;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback? onWaitlist;

  const _PlacementCard({
    required this.request,
    required this.onAccept,
    required this.onDecline,
    this.onWaitlist,
  });

  @override
  Widget build(BuildContext context) {
    final r = request;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.careType,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
              ),
              if (r.isWaitlisted)
                const Text(
                  'Waitlisted',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            r.familyContact,
            style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.secondary,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: AppColors.mutedForeground,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    r.preference,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondaryForeground,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.schedule_outlined,
                size: 14,
                color: AppColors.mutedForeground,
              ),
              const SizedBox(width: 6),
              Text(
                r.duration,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onDecline,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                  child: const Text(
                    'Decline',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: onAccept,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.accentForeground,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Accept',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          if (onWaitlist != null)
            Center(
              child: TextButton(
                onPressed: onWaitlist,
                child: const Text(
                  'Waitlist',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
