import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'surface.dart';

/// "Changes requested" / "Suspended" card with the admin's note
/// (`partners.admin_note`) — shown on home and in the public profile, like the
/// web portal's "Note from ALLCURO".
class AdminNoteCard extends StatelessWidget {
  /// True when the profile is suspended; false when ALLCURO asked for changes.
  final bool suspended;
  final String note;

  /// Optional action under the text (e.g. "Edit public profile").
  final Widget? action;

  const AdminNoteCard({super.key, required this.suspended, required this.note, this.action});

  @override
  Widget build(BuildContext context) {
    final color = suspended ? AppColors.destructive : AppColors.warning;
    final bg = suspended ? AppColors.sosRedSoft : AppColors.warningSoft;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(suspended ? Icons.block_rounded : Icons.edit_note_rounded, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  suspended ? 'Profile suspended' : 'Changes requested',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: Text(
                  suspended ? 'Suspended' : 'Changes requested',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            suspended
                ? 'Your profile is hidden from families. Contact support.'
                : 'ALLCURO reviewed your profile and asked for a few changes. Fix them, then submit again.',
            style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground, height: 1.35),
          ),
          if (note.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Note from ALLCURO: ', style: TextStyle(fontWeight: FontWeight.w800)),
                    TextSpan(text: note.trim()),
                  ],
                ),
                style: const TextStyle(fontSize: 12, color: AppColors.ink, height: 1.35),
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}

/// "Edit public profile" — what families see once ALLCURO approves you.
class PublicProfileButton extends StatelessWidget {
  final VoidCallback onTap;

  const PublicProfileButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.storefront_outlined, size: 16),
        label: const Text('Edit public profile', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.border),
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
        ),
      ),
    );
  }
}
