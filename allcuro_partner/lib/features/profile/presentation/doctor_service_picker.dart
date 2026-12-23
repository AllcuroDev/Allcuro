import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/offerings_remote.dart';

// Doctors choose the Doctor Care services they offer and, under each, the
// areas of specialisation (sub-services) they take — at sign-up and in their
// public profile. Saved as `partner_offerings` (+ `sub_service_ids`); customers
// only see a doctor for what they ticked. Same rules as the web portal
// (allcuro_web/src/partner/doctorServices.ts).

const doctorCategory = 'Doctor Care';

/// serviceId → ticked sub-service ids.
typedef ServicePicks = Map<String, List<String>>;

/// Live Doctor Care services with their areas.
final doctorCatalogProvider = FutureProvider<List<CatalogService>>((ref) async {
  final all = await OfferingsRemote.catalog();
  return all.where((s) => s.inCategory(doctorCategory)).toList();
});

/// What's still missing (null = fine): a service, and an area under each service that has areas.
String? picksProblem(List<CatalogService> catalog, ServicePicks picks) {
  final chosen = catalog.where((s) => picks.containsKey(s.id)).toList();
  if (chosen.isEmpty) return 'Choose at least one service you offer.';
  for (final s in chosen) {
    if (s.subServices.isNotEmpty && (picks[s.id] ?? const []).isEmpty) {
      return 'Tick at least one area under ${s.name}.';
    }
  }
  return null;
}

/// Tags for `partners.specialisations` (shown to families): the ticked areas, else the service.
List<String> picksToTags(List<CatalogService> catalog, ServicePicks picks) => [
      for (final s in catalog.where((s) => picks.containsKey(s.id)))
        ...(() {
          final ticked = s.subServices.where((x) => (picks[s.id] ?? const []).contains(x.id)).map((x) => x.name).toList();
          return ticked.isEmpty ? [s.name] : ticked;
        })(),
    ];

/// Tick-list of services; a ticked service with areas opens them (several can be ticked).
class DoctorServicePicker extends StatelessWidget {
  final List<CatalogService> catalog;
  final ServicePicks picks;
  final ValueChanged<ServicePicks> onChanged;

  const DoctorServicePicker({super.key, required this.catalog, required this.picks, required this.onChanged});

  void _toggle(String id) {
    final next = {...picks};
    if (next.containsKey(id)) {
      next.remove(id);
    } else {
      next[id] = const [];
    }
    onChanged(next);
  }

  void _toggleSub(String id, String sub) {
    final cur = picks[id] ?? const <String>[];
    onChanged({...picks, id: cur.contains(sub) ? cur.where((x) => x != sub).toList() : [...cur, sub]});
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final s in catalog)
          Padding(
            key: ValueKey('ds-${s.id}'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              decoration: BoxDecoration(
                color: picks.containsKey(s.id) ? AppColors.primarySoft.withValues(alpha: 0.35) : AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(
                  color: picks.containsKey(s.id) ? AppColors.primary : AppColors.border,
                  width: picks.containsKey(s.id) ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CheckboxListTile(
                    value: picks.containsKey(s.id),
                    onChanged: (_) => _toggle(s.id),
                    activeColor: AppColors.primary,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: Text(s.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: s.subServices.isEmpty
                        ? null
                        : Text(
                            picks.containsKey(s.id) ? 'Tick the areas you take' : '${s.subServices.length} areas of specialisation',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                  ),
                  if (picks.containsKey(s.id) && s.subServices.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 28, right: 4, bottom: 6),
                      child: Column(
                        children: [
                          for (final x in s.subServices)
                            CheckboxListTile(
                              key: ValueKey('ds-${s.id}-${x.id}'),
                              value: (picks[s.id] ?? const []).contains(x.id),
                              onChanged: (_) => _toggleSub(s.id, x.id),
                              activeColor: AppColors.primary,
                              controlAffinity: ListTileControlAffinity.leading,
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              title: Text(x.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                              subtitle: x.detail.isEmpty ? null : Text(x.detail, style: const TextStyle(fontSize: 11)),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
