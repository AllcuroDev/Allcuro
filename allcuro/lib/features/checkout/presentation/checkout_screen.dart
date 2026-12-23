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
import '../../location/presentation/location_sheet.dart';
import '../../location/presentation/location_view_model.dart';
import '../../location/presentation/visit_address_picker.dart';
import '../../nurses/presentation/quick_booking/visit_time_picker.dart';
import '../../partners/data/nearby.dart';
import '../data/coupons_service.dart';
import 'checkout_runner.dart';
import 'coupon_box.dart';

/// Rental plans the payments function accepts (`plan`: week | month | quarter).
const _plans = [
  (key: 'week', label: '1 week', days: 7),
  (key: 'month', label: '1 month', days: 30),
  (key: 'quarter', label: '3 months', days: 90),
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
  /// Nothing preselected: the customer picks the plan and delivery time.
  int? _planIdx;
  VisitTime? _when;
  bool _paying = false;
  AppliedDiscount? _discount;

  bool get _signedIn {
    final s = ref.read(authViewModelProvider).status;
    return s == AuthStatus.onboarded || s == AuthStatus.authenticated;
  }

  /// Login comes right after the rental plan is picked.
  void _askLogin() {
    if (_signedIn) return;
    QuickLoginSheet.show(
      context,
      title: 'Login to rent',
      subtitle: 'Verify your mobile number to schedule delivery',
      onSuccess: () {
        if (mounted) setState(() {});
      },
    );
  }

  void _choosePlan(int i) {
    setState(() => _planIdx = i);
    _askLogin();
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
    if (planIdx == null || when == null || visitTimeProblem(when) != null) return;
    final coupon = _discount?.code;
    setState(() => _paying = true);
    final paid = await runCheckout(context, ref, {
      'type': 'equipment',
      'equipmentId': e.id,
      'plan': _plans[planIdx].key,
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
            action: OutlinedButton(onPressed: () => context.go('/equipment'), child: const Text('Browse equipment')),
          ),
        ],
      ),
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
      return _empty(
        context,
        title: 'This item isn’t available',
        message: 'It may be out of stock or no longer listed.',
      );
    }
    final equipment = e;
    final plan = _planIdx == null ? null : _plans[_planIdx!];
    final rent = plan == null ? 0 : equipmentRent(equipment, plan.days);
    final authStatus = ref.watch(authViewModelProvider).status;
    final signedIn = authStatus == AuthStatus.onboarded || authStatus == AuthStatus.authenticated;
    final missing = plan == null
        ? 'Choose a rental plan'
        : !signedIn
        ? 'Log in to continue'
        : visitTimeProblem(_when);
    final discount = (_discount?.amount ?? 0).round();
    final gst = ((rent - discount + _setupFee) * _gstRate).round();
    final total = rent - discount + _setupFee + gst + equipment.deposit;

    return AppShell(
      currentPath: '/checkout',
      bottomBar: _BottomBar(
        total: plan == null ? null : total,
        missing: missing,
        isProcessing: _paying,
        onPay: () => _pay(equipment),
      ),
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
                        onSelected: (_) => _choosePlan(i),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                if (!signedIn)
                  _LoginCard(ready: plan != null, onLogin: _askLogin)
                else ...[
                  const _SectionTitle('2. Delivery address & time'),
                  Surface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const VisitAddressPicker(label: 'Delivery address'),
                        const SizedBox(height: 12),
                        const Text(
                          'Delivery time',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.ink),
                        ),
                        const SizedBox(height: 8),
                        VisitTimePicker(
                          value: _when,
                          onChanged: (t) => setState(() => _when = t),
                          asapHint: 'Delivered as soon as we can',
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
                        if (plan == null)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: Text(
                              'Choose a rental plan above to see the price.',
                              style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                            ),
                          )
                        else ...[
                          CouponBox(base: rent, scope: 'equipment', onChanged: (d) => setState(() => _discount = d)),
                          const SizedBox(height: 14),
                          _Row(label: '${equipment.name} · ${plan.label} rent', value: inr(rent)),
                        ],
                        const SizedBox(height: 8),
                        if (discount > 0) ...[
                          _Row(label: 'Coupon discount', value: '−${inr(discount)}'),
                          const SizedBox(height: 8),
                        ],
                        _Row(label: 'Delivery, setup & sanitisation', value: inr(_setupFee)),
                        const SizedBox(height: 8),
                        _Row(label: 'GST (18%)', value: plan == null ? '—' : inr(gst)),
                        const SizedBox(height: 8),
                        _Row(label: 'Refundable security deposit', value: inr(equipment.deposit)),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: Divider(height: 1, color: AppColors.border),
                        ),
                        _Row(label: 'Total', value: plan == null ? '—' : inr(total), bold: true),
                        const SizedBox(height: 12),
                        const SecurePaymentNote(),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => context.push('/bookings'),
                    child: const Text(
                      'View my bookings',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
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

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  /// Null until a plan is chosen.
  final int? total;

  /// What's still to choose ("Choose a time"); the button stays off until null.
  final String? missing;
  final bool isProcessing;
  final VoidCallback onPay;

  const _BottomBar({required this.total, this.missing, required this.isProcessing, required this.onPay});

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
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: AppColors.mutedForeground,
                  ),
                ),
                Text(
                  total == null ? '—' : inr(total!),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink),
                ),
                if (missing != null)
                  Text(
                    missing!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.warning),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: ElevatedButton(
              onPressed: isProcessing || missing != null ? null : onPay,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.primaryForeground,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
                elevation: 0,
              ),
              child: isProcessing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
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

/// Stands in for delivery and price until the customer signs in.
class _LoginCard extends StatelessWidget {
  final bool ready;
  final VoidCallback onLogin;

  const _LoginCard({required this.ready, required this.onLogin});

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
                ? 'Verify your phone number to choose the delivery address and time.'
                : 'Pick a rental plan above, then log in to choose the delivery address and time.',
            style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground, height: 1.4),
          ),
          if (ready) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('rent-login'),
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
