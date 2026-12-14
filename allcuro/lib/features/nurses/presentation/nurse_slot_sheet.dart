import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/partner_avatar.dart';
import '../../../core/utils/currency.dart';
import '../../partners/data/nearby.dart';
import '../data/models/nurse.dart';
import 'quick_booking/nurse_quick_booking_screen.dart' show bookingPath;

/// Arrival times offered on a partner's card (web `slotSheetTimes`).
const slotSheetTimes = [
  '⚡ Within 45 mins (Immediate)',
  'Today 2:30 PM',
  'Today 6:00 PM',
  'Tomorrow 9:00 AM',
];

/// Pick one of the partner's rates + an arrival time (web NurseCard → SlotSheet).
class NurseSlotSheet extends StatefulWidget {
  final Nurse nurse;

  /// Service the list was opened for; its rate is picked first when the partner offers it.
  final String? serviceId;

  /// Called with the booking path once a rate and time are picked.
  final ValueChanged<String> onBook;

  const NurseSlotSheet({super.key, required this.nurse, this.serviceId, required this.onBook});

  static Future<void> show(BuildContext context, Nurse nurse, {String? serviceId, required ValueChanged<String> onBook}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NurseSlotSheet(nurse: nurse, serviceId: serviceId, onBook: onBook),
    );
  }

  @override
  State<NurseSlotSheet> createState() => _NurseSlotSheetState();
}

class _NurseSlotSheetState extends State<NurseSlotSheet> {
  late int _rate = () {
    final i = widget.nurse.shifts.indexWhere((s) => s.serviceId != null && s.serviceId == widget.serviceId);
    return i < 0 ? 0 : i;
  }();
  late String _slot = slotSheetTimes.firstWhere(_open, orElse: () => slotSheetTimes.first);

  /// Freelancers can only be booked inside their availability windows.
  bool _open(String slot) => availableAt(
        dutyOn: widget.nurse.available,
        isFreelance: widget.nurse.isFreelance,
        windows: widget.nurse.windows,
        at: slotTime(slot),
      );

  @override
  Widget build(BuildContext context) {
    final n = widget.nurse;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
              ),
              Row(
                children: [
                  PartnerAvatar(name: n.name, photoUrl: n.photo, size: 44, radius: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
                        Text(
                          n.level,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('Choose a rate', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const SizedBox(height: 8),
              for (var i = 0; i < n.shifts.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    onTap: () => setState(() => _rate = i),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: i == _rate ? AppColors.secondary : AppColors.card,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: i == _rate ? AppColors.primary : AppColors.border, width: i == _rate ? 1.5 : 1),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            i == _rate ? Icons.radio_button_checked : Icons.radio_button_off,
                            size: 18,
                            color: i == _rate ? AppColors.primary : AppColors.mutedForeground,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              n.shifts[i].unit.isEmpty ? n.shifts[i].label : '${n.shifts[i].label} · ${n.shifts[i].unit}',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                            ),
                          ),
                          Text(inr(n.shifts[i].price), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink)),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              const Text('Arrival time', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
              if (n.isFreelance) ...[
                const SizedBox(height: 4),
                Text(
                  availabilityLabel(n.windows),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in slotSheetTimes)
                    ChoiceChip(
                      label: Text(t, style: const TextStyle(fontSize: 12)),
                      selected: t == _slot,
                      onSelected: _open(t) ? (_) => setState(() => _slot = t) : null,
                    ),
                ],
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: !_open(_slot) ? null : () {
                  final picked = n.shifts[_rate];
                  final path = bookingPath(
                    service: picked.serviceId ?? widget.serviceId,
                    nurse: n.id,
                    option: picked.serviceId ?? 'rate-$_rate',
                    slot: _slot,
                  );
                  Navigator.of(context).pop();
                  widget.onBook(path);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                  elevation: 0,
                ),
                child: Text('Continue · ${inr(n.shifts[_rate].price)}', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
