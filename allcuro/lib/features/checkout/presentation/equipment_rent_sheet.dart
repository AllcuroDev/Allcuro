import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../booking/booking_rules.dart';
import '../../booking/slot_sheet.dart';
import '../../equipment/data/models/equipment.dart';
import '../../partners/data/nearby.dart';

/// Rental plans the payments function accepts (`plan`: week | month | quarter).
const rentalPlans = [
  (key: 'week', label: '1 week', days: 7),
  (key: 'month', label: '1 month', days: 30),
  (key: 'quarter', label: '3 months', days: 90),
];

int? planIndexOf(String? key) {
  final i = rentalPlans.indexWhere((p) => p.key == key);
  return i < 0 ? null : i;
}

/// Rent for [days] as the payments function prices it: the monthly rate beats
/// the daily one beyond a few weeks.
int equipmentRent(Equipment e, int days) {
  // A monthly rate of 0 means "not set": daily rate only.
  if (e.perMonth <= 0) return e.perDay * days;
  if (days >= 30) return e.perMonth * (days / 30).round();
  final daily = e.perDay * days;
  return e.perMonth > 0 && e.perMonth < daily ? e.perMonth : daily;
}

/// The equipment checkout with a plan and delivery time chosen.
String equipmentCheckoutPath(Equipment e, int planIdx, VisitTime time) => Uri(
  path: '/checkout',
  queryParameters: {'equipment': e.id, 'plan': rentalPlans[planIdx].key, 'at': timeParam(time)},
).toString();

/// Pick the plan and delivery slot (and log in if needed, on the sheet), then the checkout.
Future<void> startEquipmentRental(BuildContext context, WidgetRef ref, Equipment e) async {
  final picked = await EquipmentRentSheet.show(context, e);
  if (picked == null || !context.mounted) return;
  context.push(equipmentCheckoutPath(e, picked.plan, picked.time));
}

/// Bottom sheet: rental plan chips, then the delivery date and slot.
class EquipmentRentSheet extends ConsumerStatefulWidget {
  final Equipment equipment;
  final int? plan;
  final VisitTime? time;

  const EquipmentRentSheet({super.key, required this.equipment, this.plan, this.time});

  static Future<({int plan, VisitTime time})?> show(BuildContext context, Equipment e, {int? plan, VisitTime? time}) {
    return showModalBottomSheet<({int plan, VisitTime time})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EquipmentRentSheet(equipment: e, plan: plan, time: time),
    );
  }

  @override
  ConsumerState<EquipmentRentSheet> createState() => _EquipmentRentSheetState();
}

class _EquipmentRentSheetState extends ConsumerState<EquipmentRentSheet> {
  late int? _plan = widget.plan;
  late VisitTime? _time = widget.time;

  @override
  Widget build(BuildContext context) {
    final e = widget.equipment;
    final maxH = MediaQuery.sizeOf(context).height * 0.85;
    final plan = _plan;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                e.name,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Rental plan',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < rentalPlans.length; i++)
                          ChoiceChip(
                            key: ValueKey('plan-${rentalPlans[i].key}'),
                            label: Text('${rentalPlans[i].label} · ${inr(equipmentRent(e, rentalPlans[i].days))}'),
                            selected: i == plan,
                            onSelected: (_) => setState(() => _plan = i),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Delivery time',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
                    ),
                    const SizedBox(height: 8),
                    SlotPicker(
                      value: _time,
                      onChanged: (t) => setState(() => _time = t),
                      asapHint: 'Delivered as soon as we can',
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
              child: ElevatedButton(
                key: const ValueKey('rent-continue'),
                onPressed: plan == null || _time == null
                    ? null
                    : () => continueSignedIn(
                        context,
                        ref,
                        subtitle: 'Verify your mobile number to rent ${e.name}',
                        then: () => Navigator.of(context).pop((plan: plan, time: _time!)),
                      ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                  elevation: 0,
                ),
                child: Text(
                  plan == null
                      ? 'Choose a rental plan'
                      : _time == null
                      ? 'Choose a delivery time'
                      : 'Continue · ${inr(equipmentRent(e, rentalPlans[plan].days))}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
