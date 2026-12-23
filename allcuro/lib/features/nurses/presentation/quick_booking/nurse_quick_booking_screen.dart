import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/app_shell.dart';
import '../../../../core/ui/care_icon.dart';
import '../../../../core/ui/empty_state.dart';
import '../../../../core/ui/partner_avatar.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../../core/utils/currency.dart';
import '../../../checkout/data/coupons_service.dart';
import '../../../checkout/presentation/checkout_runner.dart';
import '../../../checkout/presentation/coupon_box.dart';
import '../../../location/presentation/location_sheet.dart';
import '../../../location/presentation/location_view_model.dart';
import '../../../location/presentation/visit_address_picker.dart';
import '../../../partners/data/nearby.dart';
import '../../../partners/data/nearby_partners.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../../auth/presentation/quick_login_sheet.dart';
import '../../../services/data/master_services_catalog.dart';
import '../../../services/data/services_repository.dart';
import '../../data/models/nurse.dart';
import '../../data/models/shift_option.dart';
import '../nurse_detail/nurse_detail_view_model.dart';
import 'visit_time_picker.dart';

/// Link to the booking form, carrying whatever has been chosen so far —
/// same params as the website's `bookingPath` (service, nurse, option, slot).
String bookingPath({String? service, String? nurse, String? option, String? slot, String? sub}) {
  final q = <String, String>{
    if (sub != null && sub.isNotEmpty) 'sub': sub,
    if (service != null && service.isNotEmpty) 'service': service,
    if (nurse != null && nurse.isNotEmpty) 'nurse': nurse,
    if (option != null && option.isNotEmpty) 'option': option,
    if (slot != null && slot.isNotEmpty) 'slot': slot,
  };
  return Uri(path: '/nurse-quick-booking', queryParameters: q.isEmpty ? null : q).toString();
}

/// Hospital Companion services are non-clinical: the desk assigns a companion, not a nurse.
const _companionCategory = 'Hospital Companion';

/// One bookable choice: a catalog service, or a chosen partner's own rate
/// (booked as that partner's offering — `offeringId` in the payments request).
class _BookOption {
  final String id;
  final String title;
  final String duration;
  final int price;
  final String iconKey;
  final String? offeringId;
  final int? rank;

  /// Coupon scope = the visit kind the payments function will give this
  /// booking ('nurse' | 'doctor' | 'physiotherapist').
  final CouponScope kind;

  const _BookOption({
    required this.id,
    required this.title,
    required this.duration,
    required this.price,
    required this.iconKey,
    this.offeringId,
    this.rank,
    this.kind = 'nurse',
  });
}

/// Each kind of professional's home category: its services make up the list.
const _kindCategory = {
  'nurse': 'Nursing Care',
  'doctor': 'Doctor Care',
  'physiotherapist': 'Physiotherapy',
  'caregiver': 'Caregivers',
};

const _kindLabel = {
  'nurse': 'Nurse',
  'doctor': 'Doctor',
  'physiotherapist': 'Physiotherapist',
  'caregiver': 'Caregiver',
};

/// Wording that follows who is being booked: (subtitle, trust line).
const _kindCopy = {
  'nurse': (
    'Verified home nursing delivered in 30-45 mins',
    '100% Govt ID & HPR Registered Nurses · Police Checked · Clinical Grade Safety',
  ),
  'doctor': (
    'Verified doctors visiting you at home',
    '100% Govt ID & Medical-Council Registered Doctors · Police Checked',
  ),
  'physiotherapist': (
    'Verified physiotherapy at your doorstep',
    '100% Govt ID & Registered Physiotherapists · Police Checked',
  ),
  'caregiver': ('Trained caregivers at your doorstep', 'Govt ID & Police-Verified Caregivers'),
};

/// Who is being booked: the chosen professional's kind, else the service's.
String _proKind({String? serviceId, Nurse? nurse}) {
  if (nurse != null && _kindCategory.containsKey(nurse.kind)) return nurse.kind;
  for (final x in MasterServicesCatalog.allServices) {
    if (x.id != serviceId) continue;
    final cats = [x.mainCategory, ...x.alsoIn];
    for (final k in const ['doctor', 'physiotherapist', 'caregiver']) {
      if (cats.contains(_kindCategory[k])) return k;
    }
    final v = visitKindFrom('${x.professional} ${x.mainCategory}');
    return _kindCategory.containsKey(v) ? v : 'nurse';
  }
  return 'nurse';
}

/// Every service of the booked kind with a price (plus the one picked in the
/// app, e.g. a companion service). A chosen partner's own rate wins over the
/// catalog price. Mirrors `allcuro_web/src/pages/NurseBookingPage.tsx`.
List<_BookOption> _bookOptions({String? serviceId, Nurse? nurse}) {
  final services = MasterServicesCatalog.allServices;
  final home = _kindCategory[_proKind(serviceId: serviceId, nurse: nurse)]!;
  final out = <_BookOption>[];
  for (final x in services) {
    ShiftOption? shift;
    for (final sh in nurse?.shifts ?? const <ShiftOption>[]) {
      if (sh.serviceId == x.id) {
        shift = sh;
        break;
      }
    }
    final inHome = x.mainCategory == home || x.alsoIn.contains(home);
    if (!inHome && x.id != serviceId && shift == null) continue;
    final price = shift?.price ?? x.finalPrice;
    if (price == null) continue;
    final offeringId = shift == null || shift.offeringId.isEmpty ? null : shift.offeringId;
    out.add(
      _BookOption(
        id: x.id,
        title: x.name,
        duration: x.duration,
        price: price,
        iconKey: x.iconKey,
        offeringId: offeringId,
        rank: x.quickBookRank,
        kind: offeringId != null && nurse != null
            ? visitKindFrom(nurse.kind)
            : visitKindFrom('${x.professional} ${x.mainCategory}'),
      ),
    );
  }
  // The admin's "Quick Book Nurse" picks lead, then the rest in catalog order.
  final ranked = out.where((o) => o.rank != null).toList()..sort((a, b) => a.rank!.compareTo(b.rank!));
  final sorted = [...ranked, ...out.where((o) => o.rank == null)];
  // A partner's own rates that aren't tied to a catalog service ("rate-2").
  final rates = <_BookOption>[];
  final shifts = nurse?.shifts ?? const <ShiftOption>[];
  for (var i = 0; i < shifts.length; i++) {
    final sh = shifts[i];
    if (sh.serviceId != null && services.any((x) => x.id == sh.serviceId)) continue;
    rates.add(
      _BookOption(
        id: 'rate-$i',
        title: sh.label,
        duration: sh.unit,
        price: sh.price,
        iconKey: 'nursing',
        offeringId: sh.offeringId.isEmpty ? null : sh.offeringId,
        kind: visitKindFrom(nurse!.kind),
      ),
    );
  }
  return [...rates.reversed, ...sorted];
}

/// "Any available professional": the care desk assigns one.
const _anyPro = 'any';

/// Partner kinds that can do a category's services when they haven't priced
/// services explicitly (web `canServe` in data/providers.ts).
const _kindsFor = {
  'Nursing Care': ['nurse'],
  'Elder Care': ['nurse', 'caregiver'],
  'Mother & Baby Care': ['nurse', 'caregiver'],
  'Physiotherapy': ['physiotherapist'],
  'Doctor Care': ['doctor'],
  'Caregivers': ['caregiver'],
};

MasterServiceItem? _catalogItem(String id) {
  for (final x in MasterServicesCatalog.allServices) {
    if (x.id == id) return x;
  }
  return null;
}

/// Does [n] do this catalog service: priced it, or the right kind and hasn't
/// narrowed their list to other services.
bool _canServe(Nurse n, MasterServiceItem s) {
  final priced = n.shifts.where((sh) => sh.serviceId != null && sh.serviceId!.isNotEmpty).toList();
  if (priced.any((sh) => sh.serviceId == s.id)) return true;
  return priced.isEmpty && [s.mainCategory, ...s.alsoIn].any((c) => (_kindsFor[c] ?? const []).contains(n.kind));
}

/// Does [n] take the area [subId] of service [serviceId] (ticked it, or ticked none = all)?
bool _coversSub(Nurse n, String serviceId, String? subId) {
  if (subId == null) return true;
  for (final sh in n.shifts) {
    if (sh.serviceId == serviceId) return sh.subServiceIds.isEmpty || sh.subServiceIds.contains(subId);
  }
  return true;
}

/// What [n] charges for [s]: their own rate (booked as their offering), else the catalog price.
({int price, String? offeringId})? _proQuote(Nurse n, MasterServiceItem s) {
  for (final sh in n.shifts) {
    if (sh.serviceId == s.id) return (price: sh.price, offeringId: sh.offeringId.isEmpty ? null : sh.offeringId);
  }
  final catalog = s.finalPrice;
  return _canServe(n, s) && catalog != null ? (price: catalog, offeringId: null) : null;
}

class NurseQuickBookingScreen extends ConsumerStatefulWidget {
  /// Catalog service to start with (`?service=`).
  final String? serviceId;

  /// Partner slug / id to book (`?nurse=`).
  final String? nurseId;

  /// Option chosen on the partner's card: a service id or `rate-<i>` (`?option=`).
  final String? optionId;

  /// Arrival time chosen before arriving (`?slot=`): "As soon as possible"
  /// or an ISO time. Anything else is ignored — the customer picks here.
  final String? slot;

  /// Sub-service to start with (`?sub=`), e.g. 'obstetrician'.
  final String? subId;

  const NurseQuickBookingScreen({super.key, this.serviceId, this.nurseId, this.optionId, this.slot, this.subId});

  @override
  ConsumerState<NurseQuickBookingScreen> createState() => _NurseQuickBookingScreenState();
}

class _NurseQuickBookingScreenState extends ConsumerState<NurseQuickBookingScreen> {
  /// Nothing is preselected: only what the customer tapped before arriving.
  String? _selectedId;
  String? _subId;

  /// The chosen professional's slug, or [_anyPro].
  String? _proId;
  VisitTime? _time;
  AppliedDiscount? _discount;
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _notesController = TextEditingController();
  String? _gender;
  bool _isBooking = false;

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _selectedId = widget.optionId ?? widget.serviceId;
    _subId = widget.subId;
    _proId = widget.nurseId;
    _time = _initialTime(widget.slot);
  }

  /// A time the customer already chose (link from the website / a card).
  static VisitTime? _initialTime(String? slot) {
    final s = slot?.trim() ?? '';
    if (s.isEmpty) return null;
    final l = s.toLowerCase();
    if (l == asapSlotLabel.toLowerCase() || s.startsWith('⚡') || l.contains('instant') || l.contains('immediate')) {
      return const VisitTime.asap();
    }
    final at = DateTime.tryParse(s)?.toLocal();
    return at != null && at.isAfter(DateTime.now()) ? VisitTime.scheduled(at) : null;
  }

  /// What's still missing before paying, in order ("Choose a service", …).
  String? _missing(_Plan p) {
    if (p.option == null) return 'Choose a service';
    if (p.subs.isNotEmpty && p.sub == null) return 'Choose a speciality';
    if (p.quote == null) return 'Choose a professional';
    final timeProblem = _timeProblem(p.pro);
    if (timeProblem != null) return _time?.complete == true ? 'Choose another time' : timeProblem;
    if (_gender == null) return "Choose the patient's gender";
    return null;
  }

  /// The visit time must fit the chosen professional's availability.
  String? _timeProblem(Nurse? pro) => visitTimeProblem(
    _time,
    partner: pro != null,
    dutyOn: pro?.available ?? true,
    isFreelance: pro?.isFreelance ?? false,
    windows: pro?.windows ?? const [],
    name: pro?.name ?? 'This professional',
  );

  /// Everything the customer has chosen, worked out against the live lists.
  _Plan _plan({required Nurse? urlNurse, required List<Nurse> nearby}) {
    final all = _bookOptions(serviceId: widget.serviceId, nurse: urlNurse);
    final option = all.where((s) => s.id == _selectedId).firstOrNull;
    final item = option == null ? null : _catalogItem(option.id);
    final subs = item?.subServices ?? const <SubService>[];
    final sub = subs.where((x) => x.id == _subId).firstOrNull;
    final companion = item != null && item.mainCategory == _companionCategory && item.id == widget.serviceId;
    final ownRate = option != null && option.id.startsWith('rate-');
    final choosesPro = option != null && !companion && !ownRate && item != null;
    final candidates = <Nurse>[];
    if (choosesPro) {
      // Only professionals who take the chosen area (e.g. Gynaecologist → Obstetrician).
      candidates.addAll(nearby.where((n) => _canServe(n, item) && _coversSub(n, item.id, sub?.id)));
      if (urlNurse != null &&
          !candidates.any((n) => n.id == urlNurse.id) &&
          urlNurse.shifts.any((sh) => sh.serviceId == item.id) &&
          _coversSub(urlNurse, item.id, sub?.id)) {
        candidates.insert(0, urlNurse);
      }
      // Top rated first, then most reviewed, then most experienced.
      candidates.sort((a, b) {
        final ra = a.reviews > 0 ? a.rating : 0.0;
        final rb = b.reviews > 0 ? b.rating : 0.0;
        final c = rb.compareTo(ra);
        if (c != 0) return c;
        final r = b.reviews.compareTo(a.reviews);
        return r != 0 ? r : b.experience.compareTo(a.experience);
      });
    }
    // Nobody nearby does it yet: the care desk assigns one.
    final proId = _proId ?? (choosesPro && candidates.isEmpty ? _anyPro : null);
    Nurse? pro;
    ({int price, String? offeringId})? quote;
    if (option == null) {
    } else if (ownRate) {
      pro = urlNurse;
      quote = (price: option.price, offeringId: option.offeringId);
    } else if (companion || proId == _anyPro) {
      final p = item?.finalPrice;
      if (p != null) quote = (price: p, offeringId: null);
    } else if (proId != null && item != null) {
      pro = candidates.where((n) => n.id == proId).firstOrNull;
      if (pro != null) quote = _proQuote(pro, item);
    }
    return _Plan(
      all: all,
      option: option,
      subs: subs,
      sub: sub,
      companion: companion,
      choosesPro: choosesPro,
      candidates: candidates,
      proId: proId,
      pro: pro,
      quote: quote,
      kind: quote?.offeringId != null && pro != null
          ? visitKindFrom(pro.kind)
          : item != null
          ? visitKindFrom('${item.professional} ${item.mainCategory}')
          : (option?.kind ?? 'nurse'),
    );
  }

  bool get _signedIn {
    final s = ref.read(authViewModelProvider).status;
    return s == AuthStatus.onboarded || s == AuthStatus.authenticated;
  }

  /// Quick Login, then [then] (right after the professional is chosen).
  void _askLogin(VoidCallback then, {String? proName}) {
    if (_signedIn) return then();
    QuickLoginSheet.show(
      context,
      title: 'Quick Login to Continue',
      subtitle: proName != null
          ? 'Enter your phone number to book $proName'
          : 'Enter your phone number to continue your booking',
      onSuccess: () {
        if (mounted) setState(then);
      },
    );
  }

  /// Picking a professional (or "Any available") is where a signed-out customer logs in.
  void _choosePro(String id, String? name) {
    setState(() => _proId = id);
    _askLogin(() {}, proName: name);
  }

  void _submitBooking() async {
    final authState = ref.read(authViewModelProvider);
    final isAuthenticated = authState.status == AuthStatus.onboarded || authState.status == AuthStatus.authenticated;

    if (!isAuthenticated) {
      QuickLoginSheet.show(
        context,
        title: 'Quick Login to Confirm',
        subtitle: 'Enter your phone number to complete and track your booking',
        onSuccess: _submitBooking,
      );
      return;
    }

    final plan = _plan(urlNurse: _nurse, nearby: ref.read(nearbyNursesProvider).valueOrNull ?? const []);
    final selectedService = plan.option;
    final quote = plan.quote;
    final missing = _missing(plan);
    if (selectedService == null || quote == null || missing != null) {
      final detail = selectedService == null || quote == null ? null : _timeProblem(plan.pro);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(detail ?? missing ?? 'Choose a service')));
      return;
    }
    final patientName = _nameController.text.trim();
    final age = int.tryParse(_ageController.text.trim());
    if (patientName.length < 2 || age == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please add the patient\'s name and age.')));
      return;
    }
    // A saved, typed address (never the GPS guess) — the first booking adds one.
    final visit = bookingAddressOf(ref.read(locationViewModelProvider));
    if (visit == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please add the full visit address.')));
      LocationSheet.show(context, startAdding: true);
      return;
    }
    final time = _time!;
    final slot = time.label();
    final slotAt = time.slotAt();
    setState(() => _isBooking = true);
    final coupon = _discount?.code;

    // The payments function prices this itself: a partner's offering when one
    // was chosen on their profile, else the catalog service.
    final paid = mounted
        ? await runCheckout(context, ref, {
            'type': 'visit',
            if (quote.offeringId != null)
              'offeringId': quote.offeringId
            else ...{
              'serviceId': selectedService.id,
              if (plan.pro != null) 'partnerId': plan.pro!.partnerId,
            },
            if (plan.sub != null) 'subServiceId': plan.sub!.id,
            'slot': slot,
            'slotAt': slotAt.toUtc().toIso8601String(),
            'instant': time.asap,
            'patient': {'name': patientName, 'age': age, 'gender': _gender, 'notes': _notesController.text.trim()},
            'contactName': ref.read(authViewModelProvider).userProfile['name'] ?? patientName,
            'address': visit.fullAddress,
            'locality': visit.locality,
            'city': visit.city,
            'pincode': visit.pincode,
            // Only the address's own pin — never the phone's position.
            if (visit.lat != null && visit.lng != null) 'lat': visit.lat,
            if (visit.lat != null && visit.lng != null) 'lng': visit.lng,
            if (coupon != null && coupon.isNotEmpty) 'couponCode': coupon,
          })
        : null;

    if (!mounted) return;
    setState(() => _isBooking = false);
    if (paid != null) context.go('/bookings/${paid.order.id}');
  }

  Nurse? get _nurse {
    final id = widget.nurseId;
    if (id == null || id.isEmpty) return null;
    return ref.read(nurseDetailViewModelProvider(id)).valueOrNull;
  }

  /// "Other": every service outside the top five, in a sheet.
  void _pickOther(List<_BookOption> others, String? selectedId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.card,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'All services',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ),
            for (final s in others)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: CareIcon(CareIcons.forItem(s.id, s.iconKey), size: 30),
                title: Text(s.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                subtitle: s.duration.isEmpty ? null : Text(s.duration, style: const TextStyle(fontSize: 11.5)),
                trailing: Text(inr(s.price), style: const TextStyle(fontWeight: FontWeight.w800)),
                selected: s.id == selectedId,
                onTap: () {
                  setState(() => _selectedId = s.id);
                  Navigator.of(sheet).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(servicesCatalogProvider); // rebuild once the live catalog lands
    final nurseId = widget.nurseId ?? '';
    final nurseAsync = nurseId.isEmpty ? null : ref.watch(nurseDetailViewModelProvider(nurseId));
    final nurse = nurseAsync?.valueOrNull;
    final loading = nurseAsync?.isLoading == true;
    final proKind = _proKind(serviceId: widget.serviceId, nurse: nurse);
    final proLabel = _kindLabel[proKind]!;
    final (proSubtitle, proTrust) = _kindCopy[proKind]!;
    final nearbyAsync = ref.watch(nearbyNursesProvider);
    final plan = _plan(urlNurse: nurse, nearby: nearbyAsync.valueOrNull ?? const []);
    final all = plan.all;
    if (all.isEmpty && !loading && MasterServicesCatalog.allServices.isNotEmpty) {
      // Prices for this booking aren't set yet: the care desk confirms them.
      return AppShell(
        currentPath: '/nurse-quick-booking',
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            ScreenHeader(
              title: 'Book a $proLabel',
              subtitle: 'Prices for this booking aren’t set yet',
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
            ),
            const EmptyState(
              icon: Icons.support_agent_outlined,
              title: 'Price on request',
              message: 'Our care desk will confirm the price and assign a verified professional.',
            ),
          ],
        ),
      );
    }
    if (all.isEmpty) {
      return AppShell(
        currentPath: '/nurse-quick-booking',
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            ScreenHeader(
              title: 'Book a $proLabel',
              subtitle: 'Loading services…',
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
            ),
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
        ),
      );
    }
    final quick = all.take(5).toList();
    // Only what the customer chose — never the first option by default.
    final selectedService = plan.option;
    // A service chosen outside the top five stays visible in the grid.
    final inQuick = selectedService == null || quick.any((s) => s.id == selectedService.id);
    final others = all.where((s) => !quick.any((q) => q.id == s.id)).toList();
    final companion = plan.companion;
    final pro = plan.pro;
    final authStatus = ref.watch(authViewModelProvider).status;
    final signedIn = authStatus == AuthStatus.onboarded || authStatus == AuthStatus.authenticated;
    final missing = _missing(plan);
    final basePrice = plan.quote?.price ?? 0;
    final discount = (_discount?.amount ?? 0).round();
    const platformFee = 99;
    final gst = ((basePrice - discount + platformFee) * 0.18).floor();
    final totalPrice = basePrice - discount + platformFee + gst;

    return AppShell(
      currentPath: '/nurse-quick-booking',
      bottomBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.card,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TOTAL PAYABLE',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                  Text(
                    plan.quote == null ? '—' : inr(totalPrice),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                  if (missing != null)
                    Text(
                      missing,
                      key: const ValueKey('booking-missing'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.warning),
                    ),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: _isBooking || missing != null ? null : _submitBooking,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
                elevation: 0,
              ),
              child: _isBooking
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : Text(
                      companion
                          ? 'Pay & Book Companion'
                          : pro != null
                          ? 'Pay & Book ${pro.name.split(' ').first}'
                          : 'Pay & Book $proLabel',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                    ),
            ),
          ],
        ),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ScreenHeader(
            title: companion ? 'Book a Hospital Companion' : 'Book a $proLabel',
            subtitle: companion
                ? 'Non-clinical support during a hospital visit'
                : pro != null
                ? 'With ${pro.name}'
                : proSubtitle,
            onBack: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/');
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Trust banner
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_rounded, color: AppColors.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          companion ? 'Govt ID & police-verified companions · Non-clinical support only' : proTrust,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 1. Select Service Type
                Text(
                  companion ? '1. Select service' : '1. What do you need?',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.92,
                  children: [
                    for (final s in quick)
                      _QuickTile(
                        asset: CareIcons.forItem(s.id, s.iconKey),
                        label: s.title,
                        sub: inr(s.price),
                        selected: s.id == selectedService?.id,
                        onTap: () => setState(() {
                          if (_selectedId != s.id) _subId = null;
                          _selectedId = s.id;
                        }),
                      ),
                    if (others.isNotEmpty)
                      _QuickTile(
                        asset: CareIcons.seeAll,
                        label: inQuick ? 'Other' : selectedService.title,
                        sub: inQuick ? '${others.length} more' : inr(selectedService.price),
                        selected: !inQuick,
                        onTap: () => _pickOther(others, selectedService?.id),
                      ),
                  ],
                ),
                if (plan.subs.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Choose a speciality · ${selectedService!.title}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink),
                  ),
                  const SizedBox(height: 8),
                  for (final x in plan.subs)
                    _ChoiceTile(
                      key: ValueKey('sub-${x.id}'),
                      title: x.name,
                      subtitle: x.detail,
                      selected: x.id == plan.sub?.id,
                      onTap: () => setState(() => _subId = x.id),
                    ),
                ],
                const SizedBox(height: 16),

                // 2. Who
                if (plan.choosesPro) ...[
                  Text(
                    '2. Choose your ${proLabel.toLowerCase()}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    nearbyAsync.isLoading && plan.candidates.isEmpty
                        ? 'Finding professionals near you…'
                        : plan.candidates.isEmpty
                        ? 'No ALLCURO professionals for this service near you yet — our care desk will assign one.'
                        : '${plan.candidates.length} verified near you · sorted by rating',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                  ),
                  const SizedBox(height: 10),
                  for (final n in plan.candidates)
                    _ProTile(
                      key: ValueKey('pro-${n.id}'),
                      nurse: n,
                      price: _proQuote(n, _catalogItem(selectedService!.id)!)?.price,
                      selected: plan.proId == n.id,
                      onTap: () => _choosePro(n.id, n.name),
                      onProfile: () => context.push('/nurses/${n.id}'),
                    ),
                  if (_catalogItem(selectedService!.id)?.finalPrice != null)
                    _ChoiceTile(
                      key: const ValueKey('pro-any'),
                      title: 'Any available ${proLabel.toLowerCase()}',
                      subtitle: 'Our care desk assigns the best verified match near you',
                      trailing: inr(_catalogItem(selectedService.id)!.finalPrice!),
                      selected: plan.proId == _anyPro,
                      onTap: () => _choosePro(_anyPro, null),
                    ),
                  const SizedBox(height: 18),
                ],

                if (signedIn) ...[
                  // 3. When
                  Text(
                    '${plan.choosesPro ? 3 : 2}. When should ${pro != null ? pro.name.split(' ').first : 'we'} come?',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                  ),
                  const SizedBox(height: 10),
                  VisitTimePicker(
                    value: _time,
                    onChanged: (t) => setState(() => _time = t),
                    partner: pro != null,
                    dutyOn: pro?.available ?? true,
                    isFreelance: pro?.isFreelance ?? false,
                    windows: pro?.windows ?? const [],
                    name: pro?.name ?? 'This professional',
                  ),
                  const SizedBox(height: 18),

                  // 4. Patient Details
                  Text(
                    '${plan.choosesPro ? 4 : 3}. Patient Information',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                  ),
                  const SizedBox(height: 10),
                  Surface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _nameController,
                          decoration: const InputDecoration(
                            labelText: 'Patient Full Name',
                            hintText: 'Patient\'s full name',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _ageController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Age',
                                  hintText: 'Age',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                initialValue: _gender,
                                hint: const Text('Select'),
                                decoration: const InputDecoration(
                                  labelText: 'Gender',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'Male', child: Text('Male')),
                                  DropdownMenuItem(value: 'Female', child: Text('Female')),
                                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                                ],
                                onChanged: (val) {
                                  if (val != null) setState(() => _gender = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const VisitAddressPicker(),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _notesController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Medical Condition & Special Instructions',
                            hintText: 'e.g. Post-op knee recovery, IV antibiotics',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // 5. Pricing Breakdown
                  Text(
                    '${plan.choosesPro ? 5 : 4}. Bill Summary',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
                  ),
                  const SizedBox(height: 10),
                  Surface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        if (selectedService == null || plan.quote == null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              selectedService == null
                                  ? 'Choose a service above to see the price.'
                                  : 'Choose who should come to see the price.',
                              style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                            ),
                          )
                        else ...[
                          CouponBox(base: basePrice, scope: plan.kind, onChanged: (d) => setState(() => _discount = d)),
                          const SizedBox(height: 14),
                          _PriceRow(
                            label: [
                              if (pro != null) pro.name,
                              selectedService.title,
                              if (plan.sub != null) plan.sub!.name,
                            ].join(' · '),
                            amount: inr(basePrice),
                          ),
                        ],
                        const SizedBox(height: 6),
                        if (discount > 0) ...[
                          _PriceRow(label: 'Coupon discount', amount: '−${inr(discount)}'),
                          const SizedBox(height: 6),
                        ],
                        _PriceRow(label: 'ALLCURO Quality & Safety Fee', amount: inr(platformFee)),
                        const SizedBox(height: 6),
                        _PriceRow(label: 'GST (18%)', amount: plan.quote == null ? '—' : inr(gst)),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Divider(height: 1, color: AppColors.border),
                        ),
                        _PriceRow(
                          label: 'Total Payable',
                          amount: plan.quote == null ? '—' : inr(totalPrice),
                          isBold: true,
                        ),
                        const SizedBox(height: 12),
                        const SecurePaymentNote(),
                      ],
                    ),
                  ),
                ] else
                  // Signing in comes right after choosing the professional.
                  _LoginGate(
                    ready:
                        selectedService != null &&
                        (plan.subs.isEmpty || plan.sub != null) &&
                        (!plan.choosesPro || plan.quote != null),
                    proName: pro?.name,
                    onLogin: () => _askLogin(() {}),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final String label;
  final String amount;
  final bool isBold;

  const _PriceRow({required this.label, required this.amount, this.isBold = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isBold ? 13.5 : 12,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
              color: isBold ? AppColors.ink : AppColors.mutedForeground,
            ),
          ),
        ),
        Text(
          amount,
          style: TextStyle(
            fontSize: isBold ? 14 : 12,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }
}

/// One minimal service tile: round icon, name, price.
class _QuickTile extends StatelessWidget {
  final String asset;
  final String label;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  const _QuickTile({
    required this.asset,
    required this.label,
    required this.sub,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primarySoft.withValues(alpha: 0.45) : AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                child: CareIcon(asset, size: 32),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Text(sub, style: const TextStyle(fontSize: 10.5, color: AppColors.mutedForeground)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything chosen on the booking form, resolved against the live lists.
class _Plan {
  final List<_BookOption> all;
  final _BookOption? option;
  final List<SubService> subs;
  final SubService? sub;
  final bool companion;

  /// False for a companion (the desk assigns) or a professional's own rate.
  final bool choosesPro;

  /// Professionals near the customer who do this service, best first.
  final List<Nurse> candidates;
  final String? proId;
  final Nurse? pro;
  final ({int price, String? offeringId})? quote;

  /// Coupon scope, as the payments function works it out.
  final CouponScope kind;

  const _Plan({
    required this.all,
    required this.option,
    required this.subs,
    required this.sub,
    required this.companion,
    required this.choosesPro,
    required this.candidates,
    required this.proId,
    required this.pro,
    required this.quote,
    required this.kind,
  });
}

/// A selectable row: title, a line under it, optional price.
class _ChoiceTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? trailing;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceTile({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppColors.primarySoft.withValues(alpha: 0.45) : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  size: 20,
                  color: selected ? AppColors.primary : AppColors.mutedForeground,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground)),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    trailing!,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One professional on the booking form: photo, qualification, rating, availability, price.
class _ProTile extends StatelessWidget {
  final Nurse nurse;
  final int? price;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onProfile;

  const _ProTile({
    super.key,
    required this.nurse,
    required this.price,
    required this.selected,
    required this.onTap,
    required this.onProfile,
  });

  @override
  Widget build(BuildContext context) {
    final n = nurse;
    final meta = [
      if (n.level.isNotEmpty) n.level else _kindLabel[n.kind] ?? 'Professional',
      if (n.experience > 0) '${n.experience} yrs exp',
    ].join(' · ');
    final avail = !n.available
        ? 'Not taking visits right now'
        : n.isFreelance
        ? availabilityLabel(n.windows)
        : 'Available';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? AppColors.primarySoft.withValues(alpha: 0.45) : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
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
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.verified_rounded, size: 14, color: AppColors.primary),
                        ],
                      ),
                      Text(meta, style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground)),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 2),
                          Text(
                            n.reviews > 0 ? '${n.rating.toStringAsFixed(1)} (${n.reviews})' : 'New',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        avail,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: n.available ? AppColors.primary : AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      price == null ? '—' : inr(price!),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: onProfile,
                      child: const Text(
                        'Profile',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown in place of the rest of the form until the customer signs in.
class _LoginGate extends StatelessWidget {
  final bool ready;
  final String? proName;
  final VoidCallback onLogin;

  const _LoginGate({required this.ready, required this.proName, required this.onLogin});

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Text(
                'Log in to continue',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            ready
                ? 'Verify your phone number to pick a time${proName != null ? ' with $proName' : ''} and add the patient\'s details.'
                : 'Choose the service and who should come above, then log in to pick a time and add the patient\'s details.',
            style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground, height: 1.4),
          ),
          if (ready) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('booking-login'),
                onPressed: onLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
                ),
                child: const Text('Log in to continue', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
