import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../../../core/utils/currency.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/quick_login_sheet.dart';
import '../../equipment/data/models/equipment.dart';
import '../../equipment/presentation/equipment_view_model.dart';
import '../../location/presentation/location_view_model.dart';
import '../data/coupons_service.dart';
import 'checkout_runner.dart';
import 'coupon_box.dart';

/// Rental plans the payments function accepts (`plan`: week | month | quarter).
const _plans = [
  (key: 'week', label: '1 week', days: 7),
  (key: 'month', label: '1 month', days: 30),
  (key: 'quarter', label: '3 months', days: 90),
];

const _deliverySlots = [
  'Tomorrow · Morning (08:00 AM – 12:00 PM)',
  'Tomorrow · Evening (04:00 PM – 08:00 PM)',
  'Day after tomorrow · Morning (08:00 AM – 12:00 PM)',
];

/// Same fee and GST as the payments function (delivery, setup & sanitisation).
const _setupFee = 99;
const _gstRate = 0.18;

/// Rent for [days] as the payments function prices it: the monthly rate beats
/// the daily one beyond a few weeks.
int equipmentRent(Equipment e, int days) {
  // A monthly rate of 0 means "not set": daily rate only.
  if (e.perMonth <= 0) return e.perDay * days;
  if (days >= 30) return e.perMonth * (days / 30).round();
  final daily = e.perDay * days;
  return e.perMonth > 0 && e.perMonth < daily ? e.perMonth : daily;
}

/// Equipment rental checkout: plan, delivery address & slot, then Cashfree.
class CheckoutScreen extends ConsumerStatefulWidget {
  /// Equipment id or slug from the catalogue.
  final String? equipmentId;

  const CheckoutScreen({super.key, this.equipmentId});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  int _planIdx = 1;
  int _slotIdx = 0;
  bool _paying = false;
  final _addressController = TextEditingController();
  AppliedDiscount? _discount;

  @override
  void initState() {
    super.initState();
    final current = ref.read(locationViewModelProvider).currentAddress;
    if (current.id != 'unset' && current.addressLine.trim().isNotEmpty) {
      _addressController.text = current.fullAddress;
    }
  }

  @override
  void dispose() {
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _pay(Equipment e) async {
    final auth = ref.read(authViewModelProvider);
    if (auth.status != AuthStatus.onboarded && auth.status != AuthStatus.authenticated) {
      QuickLoginSheet.show(
        context,
        title: 'Login to rent',
        subtitle: 'Verify your mobile number to pay and schedule delivery',
        onSuccess: () => _pay(e),
      );
      return;
    }
    final address = _addressController.text.trim();
    if (address.length < 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add the delivery address.')),
      );
      return;
    }
    final current = ref.read(locationViewModelProvider).currentAddress;
    final coupon = _discount?.code;
    setState(() => _paying = true);
    final paid = await runCheckout(context, ref, {
      'type': 'equipment',
      'equipmentId': e.id,
      'plan': _plans[_planIdx].key,
      'slot': _deliverySlots[_slotIdx],
      'contactName': auth.userProfile['name'] ?? '',
      'address': address,
      'locality': address == current.fullAddress ? current.locality : '',
      'city': auth.userProfile['city'] ?? '',
      if (coupon != null && coupon.isNotEmpty) 'couponCode': coupon,
    });
    if (!mounted) return;
    setState(() => _paying = false);
    if (paid != null) context.go('/bookings/${paid.order.id}');
  }

  Widget _empty(BuildContext context, {required String title, required String message}) {
    return AppShell(
      currentPath: '/checkout',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ScreenHeader(
            title: 'Checkout & Payment',
            subtitle: 'Nothing to check out',
            onBack: () => context.canPop() ? context.pop() : context.go('/'),
          ),
          EmptyState(
            icon: Icons.shopping_bag_outlined,
            title: title,
            message: message,
            action: OutlinedButton(
              onPressed: () => context.go('/equipment'),
              child: const Text('Browse equipment'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.equipmentId ?? '';
    if (id.isEmpty) {
      return _empty(context, title: 'Nothing to check out yet', message: 'Pick an item from the equipment catalogue to rent it.');
    }
    final listAsync = ref.watch(equipmentViewModelProvider);
    if (listAsync.isLoading && !listAsync.hasValue) {
      return const AppShell(
        currentPath: '/checkout',
        child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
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
    final plan = _plans[_planIdx];
    final rent = equipmentRent(equipment, plan.days);
    final discount = (_discount?.amount ?? 0).round();
    final gst = ((rent - discount + _setupFee) * _gstRate).round();
    final total = rent - discount + _setupFee + gst + equipment.deposit;

    return AppShell(
      currentPath: '/checkout',
      bottomBar: _BottomBar(total: total, isProcessing: _paying, onPay: () => _pay(equipment)),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ScreenHeader(
            title: 'Checkout & Payment',
            subtitle: 'Renting: ${equipment.name}',
            onBack: () => context.canPop() ? context.pop() : context.go('/equipment'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SectionTitle('1. Rental plan'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _plans.length; i++)
                      ChoiceChip(
                        label: Text(_plans[i].label),
                        selected: i == _planIdx,
                        onSelected: (_) => setState(() => _planIdx = i),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                const _SectionTitle('2. Delivery address & slot'),
                Surface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      TextField(
                        controller: _addressController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Delivery address',
                          hintText: 'House / flat, street, locality',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: _slotIdx,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Delivery slot', border: OutlineInputBorder(), isDense: true),
                        items: [
                          for (var i = 0; i < _deliverySlots.length; i++)
                            DropdownMenuItem(value: i, child: Text(_deliverySlots[i], overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => setState(() => _slotIdx = v ?? _slotIdx),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const _SectionTitle('3. Price breakdown'),
                Surface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CouponBox(base: rent, scope: 'equipment', onChanged: (d) => setState(() => _discount = d)),
                      const SizedBox(height: 14),
                      _Row(label: '${equipment.name} · ${plan.label} rent', value: inr(rent)),
                      const SizedBox(height: 8),
                      if (discount > 0) ...[
                        _Row(label: 'Coupon discount', value: '−${inr(discount)}'),
                        const SizedBox(height: 8),
                      ],
                      _Row(label: 'Delivery, setup & sanitisation', value: inr(_setupFee)),
                      const SizedBox(height: 8),
                      _Row(label: 'GST (18%)', value: inr(gst)),
                      const SizedBox(height: 8),
                      _Row(label: 'Refundable security deposit', value: inr(equipment.deposit)),
                      const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: AppColors.border)),
                      _Row(label: 'Total', value: inr(total), bold: true),
                      const SizedBox(height: 12),
                      const SecurePaymentNote(),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => context.push('/bookings'),
                    child: const Text('View my bookings', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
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

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink)),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int total;
  final bool isProcessing;
  final VoidCallback onPay;

  const _BottomBar({required this.total, required this.isProcessing, required this.onPay});

  @override
  Widget build(BuildContext context) {
    return Container(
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
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: AppColors.mutedForeground),
                ),
                Text(inr(total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: ElevatedButton(
              onPressed: isProcessing ? null : onPay,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.primaryForeground,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
                elevation: 0,
              ),
              child: isProcessing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text(
                      'Pay securely',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;

  const _Row({required this.label, required this.value, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: bold ? 16 : 14,
      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
      color: AppColors.ink,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(label, style: bold ? style : const TextStyle(fontSize: 14, color: AppColors.mutedForeground)),
        ),
        const SizedBox(width: 8),
        Text(value, style: style),
      ],
    );
  }
}
