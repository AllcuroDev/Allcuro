import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/models/user_address.dart';
import 'location_sheet.dart';
import 'location_view_model.dart';

/// A saved address a visit / delivery can be booked to: confirmed by the
/// customer (never the raw GPS fix) with house, city and pincode.
bool isBookableAddress(UserAddress a) =>
    a.id != 'gps' &&
    a.id != 'unset' &&
    a.addressLine.trim().isNotEmpty &&
    a.city.trim().isNotEmpty &&
    a.pincode.trim().isNotEmpty;

/// Saved addresses a booking can use, the default first.
List<UserAddress> bookableAddresses(LocationState s) => s.savedAddresses.where(isBookableAddress).toList();

/// The address a booking goes to: the selected one when bookable, else the
/// first bookable saved address. Null → the customer must add one.
UserAddress? bookingAddressOf(LocationState s) {
  if (isBookableAddress(s.currentAddress)) return s.currentAddress;
  return bookableAddresses(s).firstOrNull;
}

/// Pick a saved address (the default is preselected) or add a new one. A new
/// address starts from the phone's location; the house / flat is typed.
class VisitAddressPicker extends ConsumerWidget {
  final String label;

  const VisitAddressPicker({super.key, this.label = 'Visit address'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(locationViewModelProvider);
    final options = bookableAddresses(state);
    final selected = bookingAddressOf(state);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.ink)),
        const SizedBox(height: 8),
        if (options.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: const Text(
              'Add the address: house / flat, city and pincode (street and locality are optional). '
              'We fill in what we can from your location — edit anything. It is saved for your next bookings.',
              style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.ink),
            ),
          )
        else
          for (final a in options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                key: ValueKey('address-${a.id}'),
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => ref.read(locationViewModelProvider.notifier).selectAddress(a),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color: a.id == selected?.id ? AppColors.primary : AppColors.border,
                      width: a.id == selected?.id ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        a.id == selected?.id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                        size: 18,
                        color: a.id == selected?.id ? AppColors.primary : AppColors.mutedForeground,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text(
                              a.fullAddress,
                              style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.mutedForeground),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => LocationSheet.show(context, startAdding: true),
            icon: const Icon(Icons.add_location_alt_rounded, size: 18),
            label: Text(options.isEmpty ? 'Add the address' : 'Add a new address'),
          ),
        ),
      ],
    );
  }
}
