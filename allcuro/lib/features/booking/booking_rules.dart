import '../checkout/data/coupons_service.dart';
import '../nurses/data/models/nurse.dart';
import '../partners/data/nearby.dart';
import '../services/data/master_services_catalog.dart';

/// Shared rules of the booking flow (service → professional → slot → checkout).
/// Mirrors the website's `data/providers.ts` and booking pages.

/// Hospital Companion services are non-clinical: the desk assigns a companion.
const companionCategory = 'Hospital Companion';

/// "Any available professional": the care desk assigns one.
const anyPro = 'any';

/// Each kind of professional's home category.
const kindCategory = {
  'nurse': 'Nursing Care',
  'doctor': 'Doctor Care',
  'physiotherapist': 'Physiotherapy',
  'caregiver': 'Caregivers',
};

const kindLabel = {
  'nurse': 'Nurse',
  'doctor': 'Doctor',
  'physiotherapist': 'Physiotherapist',
  'caregiver': 'Caregiver',
};

/// Partner kinds that can do a category's services when they haven't priced
/// services explicitly (web `canServe`).
const _kindsFor = {
  'Nursing Care': ['nurse'],
  'Elder Care': ['nurse', 'caregiver'],
  'Mother & Baby Care': ['nurse', 'caregiver'],
  'Physiotherapy': ['physiotherapist'],
  'Doctor Care': ['doctor'],
  'Caregivers': ['caregiver'],
};

MasterServiceItem? catalogItem(String? id) {
  if (id == null) return null;
  for (final x in MasterServicesCatalog.allServices) {
    if (x.id == id) return x;
  }
  return null;
}

/// Who does this service: doctor / physiotherapist / caregiver / nurse.
String serviceProKind(MasterServiceItem x) {
  final cats = [x.mainCategory, ...x.alsoIn];
  for (final k in const ['doctor', 'physiotherapist', 'caregiver']) {
    if (cats.contains(kindCategory[k])) return k;
  }
  final v = visitKindFrom('${x.professional} ${x.mainCategory}');
  return kindCategory.containsKey(v) ? v : 'nurse';
}

bool isCompanionService(MasterServiceItem x) => x.mainCategory == companionCategory;

/// Does [n] do this catalog service: priced it, or the right kind and hasn't
/// narrowed their list to other services.
bool canServe(Nurse n, MasterServiceItem s) {
  final priced = n.shifts.where((sh) => sh.serviceId != null && sh.serviceId!.isNotEmpty).toList();
  if (priced.any((sh) => sh.serviceId == s.id)) return true;
  return priced.isEmpty && [s.mainCategory, ...s.alsoIn].any((c) => (_kindsFor[c] ?? const []).contains(n.kind));
}

/// Does [n] take the area [subId] of service [serviceId] (ticked it, or ticked none = all)?
bool coversSub(Nurse n, String serviceId, String? subId) {
  if (subId == null) return true;
  for (final sh in n.shifts) {
    if (sh.serviceId == serviceId) return sh.subServiceIds.isEmpty || sh.subServiceIds.contains(subId);
  }
  return true;
}

/// What [n] charges for [s]: their own rate (booked as their offering), else the catalog price.
({int price, String? offeringId})? proQuote(Nurse n, MasterServiceItem s) {
  for (final sh in n.shifts) {
    if (sh.serviceId == s.id) return (price: sh.price, offeringId: sh.offeringId.isEmpty ? null : sh.offeringId);
  }
  final catalog = s.finalPrice;
  return canServe(n, s) && catalog != null ? (price: catalog, offeringId: null) : null;
}

/// Taking visits right now (duty on; a freelancer inside a window).
bool availableNow(Nurse n, {DateTime? now}) =>
    availableAt(dutyOn: n.available, isFreelance: n.isFreelance, windows: n.windows, at: now ?? DateTime.now());

/// Top rated first, then most reviewed, then most experienced.
int compareRecommended(Nurse a, Nurse b) {
  final ra = a.reviews > 0 ? a.rating : 0.0;
  final rb = b.reviews > 0 ? b.rating : 0.0;
  final c = rb.compareTo(ra);
  if (c != 0) return c;
  final r = b.reviews.compareTo(a.reviews);
  return r != 0 ? r : b.experience.compareTo(a.experience);
}

/// One thing that can be booked: a catalog service (maybe at a partner's own
/// rate), or a partner's own rate not tied to the catalog (`rate-<i>`).
class BookOption {
  /// Catalog service id, or `rate-<i>`.
  final String id;
  final String? serviceId;
  final String title;
  final String duration;
  final int price;
  final String? offeringId;
  final CouponScope kind;

  const BookOption({
    required this.id,
    required this.serviceId,
    required this.title,
    required this.duration,
    required this.price,
    this.offeringId,
    this.kind = 'nurse',
  });
}

/// What a professional can be booked for, from their profile: their own rates
/// first, then the catalog services of their kind they can do.
List<BookOption> optionsFor(Nurse n) {
  final out = <BookOption>[];
  for (var i = 0; i < n.shifts.length; i++) {
    final sh = n.shifts[i];
    final item = catalogItem(sh.serviceId);
    out.add(
      BookOption(
        id: item?.id ?? 'rate-$i',
        serviceId: item?.id,
        title: item?.name ?? sh.label,
        duration: item?.duration ?? sh.unit,
        price: sh.price,
        offeringId: sh.offeringId.isEmpty ? null : sh.offeringId,
        kind: visitKindFrom(n.kind),
      ),
    );
  }
  if (out.isNotEmpty) return out;
  final ranked = MasterServicesCatalog.allServices.where((x) => x.finalPrice != null && canServe(n, x)).toList()
    ..sort((a, b) => (a.quickBookRank ?? 999).compareTo(b.quickBookRank ?? 999));
  return [
    for (final x in ranked)
      BookOption(
        id: x.id,
        serviceId: x.id,
        title: x.name,
        duration: x.duration,
        price: x.finalPrice!,
        kind: visitKindFrom('${x.professional} ${x.mainCategory}'),
      ),
  ];
}

/// The option for booking [s] with [pro] (null = any / desk assigns).
BookOption? optionForService(MasterServiceItem s, Nurse? pro) {
  if (pro == null) {
    final p = s.finalPrice;
    if (p == null) return null;
    return BookOption(
      id: s.id,
      serviceId: s.id,
      title: s.name,
      duration: s.duration,
      price: p,
      kind: visitKindFrom('${s.professional} ${s.mainCategory}'),
    );
  }
  final q = proQuote(pro, s);
  if (q == null) return null;
  return BookOption(
    id: s.id,
    serviceId: s.id,
    title: s.name,
    duration: s.duration,
    price: q.price,
    offeringId: q.offeringId,
    kind: q.offeringId != null ? visitKindFrom(pro.kind) : visitKindFrom('${s.professional} ${s.mainCategory}'),
  );
}

/// `at` query value: 'asap' or an ISO time.
String timeParam(VisitTime t) => t.asap ? 'asap' : t.at!.toUtc().toIso8601String();

VisitTime? timeFromParam(String? v) {
  if (v == null || v.isEmpty) return null;
  if (v == 'asap') return const VisitTime.asap();
  final at = DateTime.tryParse(v)?.toLocal();
  return at == null ? null : VisitTime.scheduled(at);
}

/// The visit checkout, with everything chosen so far.
String visitCheckoutPath({
  required String option,
  String? service,
  String? sub,
  required String pro,
  required VisitTime time,
}) {
  return Uri(
    path: '/booking/checkout',
    queryParameters: {
      'service': ?service,
      if (option != service) 'option': option,
      'sub': ?sub,
      'pro': pro,
      'at': timeParam(time),
    },
  ).toString();
}

/// Where an old booking link (`/nurse-quick-booking?…`) goes now.
String? legacyBookingRedirect(Map<String, String> q) {
  final service = q['service'];
  final nurse = q['nurse'];
  if (nurse != null && nurse.isNotEmpty) return '/nurses/${Uri.encodeComponent(nurse)}';
  if (service != null && service.isNotEmpty) {
    final sub = q['sub'];
    return Uri(
      path: '/services/$service',
      queryParameters: sub == null || sub.isEmpty ? null : {'sub': sub},
    ).toString();
  }
  return null;
}
