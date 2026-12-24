import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/ui/empty_state.dart';
import '../../core/utils/currency.dart';
import '../auth/presentation/auth_view_model.dart';
import '../auth/presentation/quick_login_sheet.dart';
import '../checkout/data/coupons_service.dart';
import '../checkout/presentation/checkout_runner.dart';
import '../checkout/presentation/coupon_box.dart';
import '../location/presentation/location_sheet.dart';
import '../location/presentation/location_view_model.dart';
import '../location/presentation/visit_address_picker.dart';
import '../nurses/data/models/nurse.dart';
import '../nurses/presentation/nurse_detail/nurse_detail_view_model.dart';
import '../partners/data/nearby.dart';
import '../services/data/master_services_catalog.dart';
import '../services/data/services_repository.dart';
import 'booking_rules.dart';
import 'checkout_parts.dart';
import 'slot_sheet.dart';

/// ALLCURO quality & safety fee and GST, as the payments function adds them.
const _platformFee = 99;
const _gstRate = 0.18;

/// The visit checkout: location, what was booked (service, professional,
/// time), the patient, the bill, Pay. Everything else was chosen before.
class VisitCheckoutScreen extends ConsumerStatefulWidget {
  final String? serviceId;
  final String? optionId;
  final String? subId;

  /// Professional's slug, or [anyPro].
  final String? proId;

  /// 'asap' or an ISO time.
  final String? at;

  const VisitCheckoutScreen({super.key, this.serviceId, this.optionId, this.subId, this.proId, this.at});

  @override
  ConsumerState<VisitCheckoutScreen> createState() => _VisitCheckoutScreenState();
}

class _VisitCheckoutScreenState extends ConsumerState<VisitCheckoutScreen> {
  late VisitTime? _time = timeFromParam(widget.at);
  AppliedDiscount? _discount;
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _notes = TextEditingController();
  String? _gender;
  bool _paying = false;

  @override
  void initState() {
    super.initState();
    final name = ref.read(authViewModelProvider).userProfile['name'];
    if (name is String) _name.text = name;
  }

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _anyPro => widget.proId == null || widget.proId!.isEmpty || widget.proId == anyPro;

  /// What was booked, resolved against the live catalogue and profile.
  ({BookOption option, MasterServiceItem? item, SubService? sub})? _resolve(Nurse? pro) {
    final item = catalogItem(widget.serviceId);
    final optionId = widget.optionId ?? widget.serviceId;
    BookOption? option;
    if (optionId != null && optionId.startsWith('rate-')) {
      if (pro != null) option = optionsFor(pro).where((o) => o.id == optionId).firstOrNull;
    } else if (item != null) {
      option = optionForService(item, pro);
    }
    if (option == null) return null;
    final sub = item?.subServices.where((x) => x.id == widget.subId).firstOrNull;
    return (option: option, item: item, sub: sub);
  }

  String? _timeProblem(Nurse? pro) {
    final t = _time;
    if (t == null) return 'Choose a time';
    if (!t.asap && !t.at!.isAfter(DateTime.now())) return 'That time has passed — choose another';
    return null;
  }

  String? _missing(Nurse? pro) {
    final t = _timeProblem(pro);
    if (t != null) return t;
    if (bookingAddressOf(ref.read(locationViewModelProvider)) == null) return 'Add the visit address';
    if (_name.text.trim().length < 2) return "Add the patient's name";
    if (int.tryParse(_age.text.trim()) == null) return "Add the patient's age";
    if (_gender == null) return "Choose the patient's gender";
    return null;
  }

  Future<void> _changeTime(Nurse? pro, BookOption option, String? subName) async {
    final picked = await showModalBottomSheet<({BookOption option, VisitTime time})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VisitSlotSheet(pro: pro, options: [option], initial: option, subName: subName),
    );
    if (picked != null && mounted) setState(() => _time = picked.time);
  }

  Future<void> _pay(Nurse? pro, BookOption option, SubService? sub) async {
    final auth = ref.read(authViewModelProvider);
    if (auth.status != AuthStatus.onboarded && auth.status != AuthStatus.authenticated) {
      await QuickLoginSheet.show(
        context,
        title: 'Quick Login to Confirm',
        subtitle: 'Enter your phone number to complete and track your booking',
      );
      return;
    }
    final visit = bookingAddressOf(ref.read(locationViewModelProvider));
    if (visit == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please add the full visit address.')));
      LocationSheet.show(context, startAdding: true);
      return;
    }
    final missing = _missing(pro);
    if (missing != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(missing)));
      return;
    }
    final time = _time!;
    final patientName = _name.text.trim();
    final coupon = _discount?.code;
    setState(() => _paying = true);
    // The payments function prices this itself: the partner's offering when
    // they have their own rate, else the catalog service.
    final paid = await runCheckout(context, ref, {
      'type': 'visit',
      if (option.offeringId != null)
        'offeringId': option.offeringId
      else ...{
        'serviceId': option.serviceId,
        if (pro != null) 'partnerId': pro.partnerId,
      },
      if (sub != null) 'subServiceId': sub.id,
      'slot': time.label(),
      'slotAt': time.slotAt().toUtc().toIso8601String(),
      'instant': time.asap,
      'patient': {
        'name': patientName,
        'age': int.parse(_age.text.trim()),
        'gender': _gender,
        'notes': _notes.text.trim(),
      },
      'contactName': auth.userProfile['name'] ?? patientName,
      'address': visit.fullAddress,
      'locality': visit.locality,
      'city': visit.city,
      'pincode': visit.pincode,
      // Only the address's own pin — never the phone's position.
      if (visit.lat != null && visit.lng != null) 'lat': visit.lat,
      if (visit.lat != null && visit.lng != null) 'lng': visit.lng,
      if (coupon != null && coupon.isNotEmpty) 'couponCode': coupon,
    });
    if (!mounted) return;
    setState(() => _paying = false);
    if (paid != null) context.go('/bookings/${paid.order.id}');
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else if (widget.serviceId != null) {
      context.go('/services/${widget.serviceId}');
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(servicesCatalogProvider); // rebuild once the live catalogue lands
    ref.watch(locationViewModelProvider);
    final proAsync = _anyPro ? null : ref.watch(nurseDetailViewModelProvider(widget.proId!));
    final pro = proAsync?.valueOrNull;
    final loading = (proAsync?.isLoading ?? false) || (MasterServicesCatalog.allServices.isEmpty);
    if (loading && pro == null) {
      return const CheckoutScaffold(
        children: [
          Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          ),
        ],
      );
    }
    final resolved = _resolve(pro);
    if (resolved == null || (!_anyPro && pro == null)) {
      return CheckoutScaffold(
        children: [
          EmptyState(
            icon: Icons.event_busy_outlined,
            title: 'Pick the service again',
            message: 'This booking link is incomplete. Choose the service, professional and time again.',
            action: OutlinedButton(onPressed: _back, child: const Text('Go back')),
          ),
        ],
      );
    }
    final (:option, :item, :sub) = resolved;
    final kind = item != null ? serviceProKind(item) : (pro?.kind ?? 'nurse');
    final proLabel = (kindLabel[kind] ?? 'Professional').toLowerCase();
    final base = option.price;
    final discount = (_discount?.amount ?? 0).round();
    final gst = ((base - discount + _platformFee) * _gstRate).floor();
    final total = base - discount + _platformFee + gst;
    final missing = _missing(pro);
    final time = _time;

    return CheckoutScaffold(
      bottomBar: PayBar(total: total, missing: missing, busy: _paying, onPay: () => _pay(pro, option, sub)),
      children: [
        const LocationBar(),
        const SizedBox(height: 12),
        CheckoutCard(
          title: 'Your booking',
          child: Column(
            children: [
              SummaryLine(
                icon: Icons.medical_services_outlined,
                label: 'Service',
                value: [option.title, if (sub != null) sub.name].join(' · '),
              ),
              SummaryLine(
                icon: Icons.person_outline_rounded,
                label: item != null && isCompanionService(item) ? 'Companion' : 'Professional',
                value:
                    pro?.name ??
                    (item != null && isCompanionService(item)
                        ? 'Assigned by our care desk'
                        : 'Any available $proLabel'),
                onChange: _back,
                changeKey: const ValueKey('change-pro'),
              ),
              SummaryLine(
                icon: Icons.schedule_rounded,
                label: 'Date & time',
                value: time == null ? 'Choose a time' : time.label(),
                onChange: () => _changeTime(pro, option, sub?.name),
                changeKey: const ValueKey('change-time'),
              ),
            ],
          ),
        ),
        CheckoutCard(
          title: 'Patient details',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('patient-name'),
                controller: _name,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Full name', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('patient-age'),
                controller: _age,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Age', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final g in const ['Male', 'Female', 'Other'])
                    ChoiceChip(
                      key: ValueKey('gender-$g'),
                      label: Text(g),
                      selected: _gender == g,
                      onSelected: (_) => setState(() => _gender = g),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Condition & instructions (optional)',
                  hintText: 'e.g. Post-op knee recovery, IV antibiotics',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        CheckoutCard(
          title: 'Bill summary',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CouponBox(base: base, scope: option.kind, onChanged: (d) => setState(() => _discount = d)),
              const SizedBox(height: 12),
              BillRow(label: [option.title, if (sub != null) sub.name].join(' · '), amount: inr(base)),
              if (discount > 0) BillRow(label: 'Coupon discount', amount: '−${inr(discount)}'),
              BillRow(label: 'ALLCURO Quality & Safety Fee', amount: inr(_platformFee)),
              BillRow(label: 'GST (18%)', amount: inr(gst)),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Divider(height: 1, color: AppColors.border),
              ),
              BillRow(label: 'Total payable', amount: inr(total), bold: true),
              const SizedBox(height: 10),
              const SecurePaymentNote(),
            ],
          ),
        ),
      ],
    );
  }
}
