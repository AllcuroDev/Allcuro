import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/partner_avatar.dart';
import '../../../core/utils/currency.dart';
import '../../booking/booking_rules.dart';
import '../../booking/slot_sheet.dart';
import '../../nurses/data/models/nurse.dart';
import '../../partners/data/nearby.dart';
import '../../partners/data/nearby_partners.dart';
import '../data/master_services_catalog.dart';
import '../data/services_repository.dart';

enum _Sort { recommended, rating, experience, price }

const _sortLabels = {
  _Sort.recommended: 'Recommended',
  _Sort.rating: 'Top rated',
  _Sort.experience: 'Most experienced',
  _Sort.price: 'Lowest price',
};

/// A service and the professionals who do it near the customer (like Practo /
/// Tata 1mg): pick a speciality (doctors), then a professional, then a slot in
/// a sheet — Continue leads to the checkout. Back = change the service.
class ServiceDetailScreen extends ConsumerStatefulWidget {
  final String serviceId;

  /// Speciality to start with (`?sub=`), e.g. 'obstetrician'.
  final String? subId;

  const ServiceDetailScreen({super.key, required this.serviceId, this.subId});

  @override
  ConsumerState<ServiceDetailScreen> createState() => _ServiceDetailScreenState();
}

class _ServiceDetailScreenState extends ConsumerState<ServiceDetailScreen> {
  late String? _subId = widget.subId;
  _Sort _sort = _Sort.recommended;
  bool _availableOnly = false;
  bool _showIncluded = false;

  List<Nurse> _candidates(List<Nurse> nearby, MasterServiceItem item) {
    final list = nearby.where((n) => canServe(n, item) && coversSub(n, item.id, _subId)).toList();
    final now = DateTime.now();
    final shown = _availableOnly ? list.where((n) => availableNow(n, now: now)).toList() : list;
    int price(Nurse n) => proQuote(n, item)?.price ?? 1 << 30;
    switch (_sort) {
      case _Sort.recommended:
        // Free now first, then the best rated.
        shown.sort((a, b) {
          final fa = availableNow(a, now: now) ? 0 : 1;
          final fb = availableNow(b, now: now) ? 0 : 1;
          return fa != fb ? fa - fb : compareRecommended(a, b);
        });
      case _Sort.rating:
        shown.sort(compareRecommended);
      case _Sort.experience:
        shown.sort((a, b) => b.experience.compareTo(a.experience));
      case _Sort.price:
        shown.sort((a, b) => price(a).compareTo(price(b)));
    }
    return shown;
  }

  void _book({required MasterServiceItem item, Nurse? pro, SubService? sub, String? proTitle}) {
    final option = optionForService(item, pro);
    if (option == null) return;
    startVisitBooking(
      context,
      ref,
      pro: pro,
      options: [option],
      subId: sub?.id,
      subName: sub?.name,
      proTitle: proTitle,
    );
  }

  void _back() => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(servicesCatalogProvider); // rebuild once live services load
    final found = MasterServicesCatalog.getById(widget.serviceId);
    if (found == null) {
      // Unknown service id: not found, like the website (never a stand-in service).
      return AppShell(
        currentPath: '/services/${widget.serviceId}',
        child: catalog.isLoading
            ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
            : ListView(
                padding: const EdgeInsets.only(top: 40),
                children: [
                  EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Service not found',
                    message:
                        'This service may have been removed or renamed. Browse our services to find what you need.',
                    action: OutlinedButton(onPressed: () => context.go('/'), child: const Text('Back to home')),
                  ),
                ],
              ),
      );
    }
    final item = found;
    final kind = serviceProKind(item);
    final proLabel = (kindLabel[kind] ?? 'Professional').toLowerCase();
    final companion = isCompanionService(item);
    final subs = item.subServices;
    final sub = subs.where((x) => x.id == _subId).firstOrNull;
    final procedures = item.includes
        .split(';')
        .map((e) => e.trim().replaceAll(RegExp(r'\.$'), ''))
        .where((e) => e.isNotEmpty)
        .toList();
    final nearby = ref.watch(nearbyNursesProvider);
    final city = ref.watch(customerCityProvider);
    final candidates = _candidates(nearby.valueOrNull ?? const <Nurse>[], item);
    final needsSub = subs.isNotEmpty && sub == null;

    return AppShell(
      currentPath: '/services/${widget.serviceId}',
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        physics: const BouncingScrollPhysics(),
        children: [
          // The service: name, price, description, what's included.
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: const BoxDecoration(
              color: AppColors.secondary,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    InkWell(
                      key: const ValueKey('service-back'),
                      onTap: _back,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: AppColors.card,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.ink),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
                          ),
                          Text(
                            [if (item.duration.isNotEmpty) item.duration, item.professional].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        item.price,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary),
                      ),
                    ),
                  ],
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    item.description,
                    maxLines: _showIncluded ? null : 3,
                    overflow: _showIncluded ? null : TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, height: 1.45, color: AppColors.mutedForeground),
                  ),
                ],
                if (procedures.isNotEmpty) ...[
                  if (_showIncluded) ...[
                    const SizedBox(height: 12),
                    _IncludedCard(items: procedures, note: item.notes),
                  ],
                  TextButton(
                    key: const ValueKey('service-included'),
                    onPressed: () => setState(() => _showIncluded = !_showIncluded),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                    child: Text(
                      _showIncluded ? 'Show less' : "What's included",
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Doctors: the speciality first, then the doctors who take it.
          if (subs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Choose a speciality',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                  const SizedBox(height: 8),
                  if (sub == null)
                    for (final x in subs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: AppColors.card,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            side: const BorderSide(color: AppColors.border),
                          ),
                          child: ListTile(
                            key: ValueKey('sub-${x.id}'),
                            title: Text(x.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                            subtitle: x.detail.isEmpty ? null : Text(x.detail, style: const TextStyle(fontSize: 11.5)),
                            trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                            onTap: () => setState(() => _subId = x.id),
                          ),
                        ),
                      )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final x in subs)
                          ChoiceChip(
                            key: ValueKey('sub-chip-${x.id}'),
                            label: Text(x.name),
                            selected: x.id == sub.id,
                            onSelected: (_) => setState(() => _subId = x.id),
                          ),
                      ],
                    ),
                ],
              ),
            ),

          if (companion)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F5F2),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.verified_user_outlined, color: Color(0xFF0F766E), size: 22),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'A verified, background-checked ALLCURO companion is assigned to you. '
                            "This is non-clinical support — the hospital's doctors and nurses provide all medical care.",
                            style: TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF134E4A)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    key: const ValueKey('book-companion'),
                    onPressed: item.finalPrice == null ? null : () => _book(item: item, proTitle: 'ALLCURO companion'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                      elevation: 0,
                    ),
                    child: const Text('Choose a time', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            )
          else if (!needsSub) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose your $proLabel',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                  Text(
                    !nearby.hasValue
                        ? 'Finding professionals near you…'
                        : '${candidates.length} verified near you${sub != null ? ' · ${sub.name}' : ''}',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          key: const ValueKey('filter-available'),
                          label: const Text('Available now'),
                          selected: _availableOnly,
                          onSelected: (v) => setState(() => _availableOnly = v),
                        ),
                        const SizedBox(width: 8),
                        for (final s in _Sort.values) ...[
                          ChoiceChip(
                            key: ValueKey('sort-${s.name}'),
                            label: Text(_sortLabels[s]!),
                            selected: _sort == s,
                            onSelected: (_) => setState(() => _sort = s),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!nearby.hasValue)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
              )
            else ...[
              if (candidates.isEmpty)
                EmptyState(
                  icon: Icons.medical_services_outlined,
                  title: _availableOnly ? 'Nobody is free right now' : noneNearbyTitle(city),
                  message:
                      'You can still book — our care desk assigns a verified ALLCURO $proLabel and calls you to confirm.',
                ),
              for (final n in candidates)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: _ProCard(
                    key: ValueKey('pro-${n.id}'),
                    nurse: n,
                    price: proQuote(n, item)?.price,
                    onView: () => context.push('/nurses/${n.id}'),
                    onBook: () => _book(item: item, pro: n, sub: sub),
                  ),
                ),
              if (item.finalPrice != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: _AnyProCard(
                    label: 'Any available $proLabel',
                    price: item.finalPrice!,
                    onBook: () => _book(item: item, sub: sub, proTitle: 'Any available $proLabel'),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// WHAT'S INCLUDED (always visible, plain checklist)
// ─────────────────────────────────────────────────────────────────────────────
class _IncludedCard extends StatelessWidget {
  final List<String> items;
  final String? note;

  const _IncludedCard({required this.items, this.note});

  @override
  Widget build(BuildContext context) {
    final hasNote = note != null && note!.isNotEmpty && note != '—';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "What's included",
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
        ),
        const SizedBox(height: 6),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.check_rounded, size: 15, color: AppColors.primary),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.isEmpty ? item : item[0].toUpperCase() + item.substring(1),
                    style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
        if (hasNote) ...[
          const SizedBox(height: 6),
          Text(note!, style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground)),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PROFESSIONAL CARD
// ─────────────────────────────────────────────────────────────────────────────
class _ProCard extends StatelessWidget {
  final Nurse nurse;
  final int? price;
  final VoidCallback onView;
  final VoidCallback onBook;

  const _ProCard({super.key, required this.nurse, required this.price, required this.onView, required this.onBook});

  @override
  Widget build(BuildContext context) {
    final n = nurse;
    final freeNow = availableNow(n);
    final avail = freeNow
        ? 'Available now'
        : !n.available
        ? 'Not taking visits right now'
        : n.isFreelance
        ? availabilityLabel(n.windows)
        : 'Available';
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        onTap: onBook,
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PartnerAvatar(name: n.name, photoUrl: n.photo, size: 52, radius: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                n.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.verified_rounded, size: 14, color: AppColors.primary),
                          ],
                        ),
                        Text(
                          [
                            if (n.level.isNotEmpty) n.level else kindLabel[n.kind] ?? 'Professional',
                            if (n.experience > 0) '${n.experience} yrs exp',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF59E0B)),
                            const SizedBox(width: 2),
                            Text(
                              n.reviews > 0 ? '${n.rating.toStringAsFixed(1)} (${n.reviews})' : 'New',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: freeNow ? AppColors.success : AppColors.mutedForeground,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                avail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: freeNow ? AppColors.success : AppColors.mutedForeground,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    price == null ? '—' : inr(price!),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onView,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                      child: const Text('View profile', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      key: ValueKey('book-${n.id}'),
                      onPressed: onBook,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                        elevation: 0,
                      ),
                      child: const Text('Book a slot', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Any available …": the care desk assigns the best verified match.
class _AnyProCard extends StatelessWidget {
  final String label;
  final int price;
  final VoidCallback onBook;

  const _AnyProCard({required this.label, required this.price, required this.onBook});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.secondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        key: const ValueKey('pro-any'),
        onTap: onBook,
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                child: const Icon(Icons.support_agent_rounded, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const Text(
                      'Our care desk assigns the best verified match near you',
                      style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                inr(price),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
