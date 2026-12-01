import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/surface.dart';
import '../../data/models/nurse_visit_model.dart';

/// One assigned visit in a list (requests, schedule, home preview).
class VisitCard extends StatelessWidget {
  final NurseVisit visit;
  final VoidCallback onTap;

  const VisitCard({super.key, required this.visit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final v = visit;
    final (bg, fg) = switch (v.status) {
      VisitStatus.inProgress => (AppColors.coralSoft, AppColors.coral),
      VisitStatus.completed => (AppColors.successSoft, AppColors.success),
      VisitStatus.cancelled => (AppColors.secondary, AppColors.mutedForeground),
      VisitStatus.assigned => (AppColors.primarySoft, AppColors.primary),
      _ => (AppColors.amberSoft, AppColors.warning),
    };
    return Surface(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                    Text(
                      [v.displayPatientName, if (v.area.isNotEmpty) v.area].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: Text(
                  v.status.label.toUpperCase(),
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Row(
              children: [
                const Icon(Icons.schedule_outlined, size: 14, color: AppColors.mutedForeground),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    [if (v.slot.isNotEmpty) v.slot else if (v.isInstant) 'Instant', v.durationLabel].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondaryForeground,
                    ),
                  ),
                ),
                Text(
                  v.code,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.mutedForeground),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown in the nurse shell: a banner when the admin assigns a new visit.
String newVisitMessage(NurseVisit v) =>
    'New visit assigned: ${v.title}${v.area.isEmpty ? '' : ' · ${v.area}'}${v.slot.isEmpty ? '' : ' · ${v.slot}'}';
