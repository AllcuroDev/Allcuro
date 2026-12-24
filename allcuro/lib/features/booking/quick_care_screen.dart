import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/ui/app_shell.dart';
import '../../core/ui/care_icon.dart';
import '../../core/ui/screen_header.dart';
import '../../core/utils/currency.dart';
import '../services/data/master_services_catalog.dart';
import '../services/data/services_repository.dart';
import 'booking_rules.dart';

/// The "45 Mins" tab: the quick-care services. Tapping one opens its
/// professionals; booking starts from there (no service picking in checkout).
class QuickCareScreen extends ConsumerWidget {
  const QuickCareScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(servicesCatalogProvider);
    final all = MasterServicesCatalog.allServices.where((x) => x.finalPrice != null).toList();
    final ranked = all.where((x) => x.quickBookRank != null).toList()
      ..sort((a, b) => a.quickBookRank!.compareTo(b.quickBookRank!));
    final nursing = all
        .where((x) => x.quickBookRank == null && x.mainCategory == kindCategory['nurse'])
        .toList();
    final services = [...ranked, ...nursing];

    return AppShell(
      currentPath: '/nurse-quick-booking',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const ScreenHeader(
            title: 'Care at home in 45 mins',
            subtitle: 'Choose a service, then a verified professional and a time',
          ),
          if (services.isEmpty)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Center(
                child: catalog.isLoading
                    ? const CircularProgressIndicator(color: AppColors.primary)
                    : const Text('No quick-care services yet.'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Column(
                children: [
                  for (final s in services)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: AppColors.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          side: const BorderSide(color: AppColors.border),
                        ),
                        child: ListTile(
                          key: ValueKey('quick-${s.id}'),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          leading: Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                            child: CareIcon(CareIcons.forItem(s.id, s.iconKey), size: 34),
                          ),
                          title: Text(s.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                          subtitle: s.duration.isEmpty ? null : Text(s.duration, style: const TextStyle(fontSize: 11.5)),
                          trailing: Text(
                            inr(s.finalPrice!),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
                          ),
                          onTap: () => context.push('/services/${s.id}'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
