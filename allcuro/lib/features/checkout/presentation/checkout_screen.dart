import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/utils/currency.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/quick_login_sheet.dart';
import '../../booking/booking_rules.dart';
import '../../booking/checkout_parts.dart';
import '../../equipment/data/models/equipment.dart';
import '../../equipment/presentation/equipment_view_model.dart';
import '../../location/presentation/location_sheet.dart';
import '../../location/presentation/location_view_model.dart';
import '../../location/presentation/visit_address_picker.dart';
import '../../partners/data/nearby.dart';
import '../data/coupons_service.dart';
import 'checkout_runner.dart';
import 'coupon_box.dart';
import 'equipment_rent_sheet.dart';

export 'equipment_rent_sheet.dart' show equipmentRent;

/// Same fee and GST as the payments function (delivery, setup & sanitisation).
const _setupFee = 99;
const _gstRate = 0.18;

/// Equipment rental checkout: delivery location, the item with its plan and
/// delivery slot (chosen in the rent sheet), coupon and bill, Pay.
class CheckoutScreen extends ConsumerStatefulWidget {
  /// Equipment id or slug from the catalogue.
  final String? equipmentId;

  /// Plan key (week | month | quarter) and delivery time ('asap' / ISO).
  final String? plan;
  final String? at;

  const CheckoutScreen({super.key, this.equipmentId, this.plan, this.at});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  late int? _planIdx = planIndexOf(widget.plan);
  late VisitTime? _when = timeFromParam(widget.at);
  bool _paying = false;
  AppliedDiscount? _discount;

  Future<void> _change(Equipment e) async {
    final picked = await EquipmentRentSheet.show(context, e, plan: _planIdx, time: _when);
    if (picked != null && mounted) {
      setState(() {
        _planIdx = picked.plan;
        _when = picked.time;
      });
    }
  }

  String? _missing() {
    if (_planIdx == null) return 'Choose a rental plan';
    final when = _when;
    if (when == null) return 'Choose a delivery time';
    if (!when.asap && !when.at!.isAfter(DateTime.now())) return 'That time has passed — choose another';
    if (bookingAddressOf(ref.read(locationViewModelProvider)) == null) return 'Add the delivery address';
    return null;
  }

  Future<void> _pay(Equipment e) async {
    final auth = ref.read(authViewModelProvider);
    if (auth.status != AuthStatus.onboarded && auth.status != AuthStatus.authenticated) {
      await QuickLoginSheet.show(
        context,
        title: 'Login to rent',
        subtitle: 'Verify your mobile number to pay and schedule delivery',
      );
      return;
    }
    final address = bookingAddressOf(ref.read(locationViewModelProvider));
    if (address == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please add the full delivery address.')));
      LocationSheet.show(context, startAdding: true);
      return;
    }
    final planIdx = _planIdx;
    final when = _when;
    if (planIdx == null || when == null || _missing() != null) return;
    final coupon = _discount?.code;
    setState(() => _paying = true);
    final paid = await runCheckout(context, ref, {
      'type': 'equipment',
      'equipmentId': e.id,
      'plan': rentalPlans[planIdx].key,
      'slot': when.label(),
      'contactName': auth.userProfile['name'] ?? '',
      'address': address.fullAddress,
      'locality': address.locality,
      'city': address.city,
      'pincode': address.pincode,
      if (coupon != null && coupon.isNotEmpty) 'couponCode': coupon,
    });
    if (!mounted) return;
    setState(() => _paying = false);
    if (paid != null) context.go('/bookings/${paid.order.id}');
  }

  Widget _empty(BuildContext context, {required String title, required String message}) {
    return CheckoutScaffold(
      children: [
        EmptyState(
          icon: Icons.shopping_bag_outlined,
          title: title,
          message: message,
          action: OutlinedButton(onPressed: () => context.go('/equipment'), child: const Text('Browse equipment')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.equipmentId ?? '';
    if (id.isEmpty) {
      return _empty(
        context,
        title: 'Nothing to check out yet',
        message: 'Pick an item from the equipment catalogue to rent it.',
      );
    }
    final listAsync = ref.watch(equipmentViewModelProvider);
    if (listAsync.isLoading && !listAsync.hasValue) {
      return const CheckoutScaffold(
        children: [
          Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          ),
        ],
      );
    }
    Equipment? e;
    for (final item in listAsync.valueOrNull?.equipment ?? const <Equipment>[]) {
      if (item.id == id) e = item;
    }
    if (e == null || !e.inStock || (e.perDay <= 0 && e.perMonth <= 0)) {
      return _empty(context, title: 'This item isn’t available', message: 'It may be out of stock or no longer listed.');
    }
    final equipment = e;
    ref.watch(locationViewModelProvider);
    final plan = _planIdx == null ? null : rentalPlans[_planIdx!];
    final rent = plan == null ? 0 : equipmentRent(equipment, plan.days);
    final missing = _missing();
    final discount = (_discount?.amount ?? 0).round();
    final gst = ((rent - discount + _setupFee) * _gstRate).round();
    final total = rent - discount + _setupFee + gst + equipment.deposit;

    return CheckoutScaffold(
      bottomBar: PayBar(
        total: plan == null ? null : total,
        missing: missing,
        busy: _paying,
        onPay: () => _pay(equipment),
      ),
      children: [
        const LocationBar(label: 'Deliver to'),
        const SizedBox(height: 12),
        CheckoutCard(
          title: 'Your rental',
          child: Column(
            children: [
              SummaryLine(icon: Icons.medical_services_outlined, label: 'Item', value: equipment.name),
              SummaryLine(
                icon: Icons.calendar_month_rounded,
                label: 'Rental plan',
                value: plan?.label ?? 'Choose a plan',
                onChange: () => _change(equipment),
                changeKey: const ValueKey('change-plan'),
              ),
              SummaryLine(
                icon: Icons.local_shipping_outlined,
                label: 'Delivery',
                value: _when?.label() ?? 'Choose a time',
                onChange: () => _change(equipment),
                changeKey: const ValueKey('change-time'),
              ),
            ],
          ),
        ),
        CheckoutCard(
          title: 'Bill summary',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plan == null)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Choose a rental plan to see the price.',
                    style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                  ),
                )
              else ...[
                CouponBox(base: rent, scope: 'equipment', onChanged: (d) => setState(() => _discount = d)),
                const SizedBox(height: 12),
                BillRow(label: '${equipment.name} · ${plan.label} rent', amount: inr(rent)),
              ],
              if (discount > 0) BillRow(label: 'Coupon discount', amount: '−${inr(discount)}'),
              BillRow(label: 'Delivery, setup & sanitisation', amount: inr(_setupFee)),
              BillRow(label: 'GST (18%)', amount: plan == null ? '—' : inr(gst)),
              BillRow(label: 'Refundable security deposit', amount: inr(equipment.deposit)),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Divider(height: 1, color: AppColors.border),
              ),
              BillRow(label: 'Total', amount: plan == null ? '—' : inr(total), bold: true),
              const SizedBox(height: 10),
              const SecurePaymentNote(),
            ],
          ),
        ),
      ],
    );
  }
}
