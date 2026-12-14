import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../../../core/network/supabase_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/utils/currency.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/quick_login_sheet.dart';
import '../../checkout/data/payments_service.dart';
import '../../checkout/presentation/checkout_runner.dart';
import '../../location/presentation/location_sheet.dart';
import '../../location/presentation/location_view_model.dart';
import '../../location/presentation/visit_address_picker.dart';
import 'medicine_cart_view_model.dart';
import 'medicine_widgets.dart';

class MedicineCartScreen extends ConsumerStatefulWidget {
  const MedicineCartScreen({super.key});

  @override
  ConsumerState<MedicineCartScreen> createState() => _MedicineCartScreenState();
}

class _MedicineCartScreenState extends ConsumerState<MedicineCartScreen> {
  bool _placing = false;

  void _checkout() {
    final auth = ref.read(authViewModelProvider);
    final signedIn = auth.status == AuthStatus.onboarded || auth.status == AuthStatus.authenticated;
    if (signedIn) {
      _placeOrder();
    } else {
      QuickLoginSheet.show(
        context,
        title: 'Login to place your order',
        subtitle: 'Verify your mobile number so we can deliver your medicines',
        onSuccess: _placeOrder,
      );
    }
  }

  /// Uploads the prescription to the customer's private folder
  /// (private `prescriptions` bucket, `<uid>/…`, readable by them and admins).
  Future<({String path, String name})?> _uploadPrescription(PrescriptionFile file) async {
    final client = supabaseOrNull;
    final uid = client?.auth.currentUser?.id;
    final bytes = file.bytes;
    if (client == null || uid == null || bytes == null) {
      throw const PaymentException('Could not attach your prescription. Please pick the file again.');
    }
    final safe = file.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}-$safe';
    try {
      final ext = safe.contains('.') ? safe.split('.').last.toLowerCase() : '';
      final type = switch (ext) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'heic' || 'heif' => 'image/heic',
        _ => 'image/jpeg',
      };
      await client.storage
          .from('prescriptions')
          .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
    } catch (e) {
      debugPrint('Prescription upload failed: $e');
      throw const PaymentException('Could not upload your prescription. Check your connection and try again.');
    }
    return (path: path, name: file.name);
  }

  Future<void> _placeOrder() async {
    final cart = ref.read(medicineCartProvider);
    if (!cart.canCheckout) return;
    // Deliveries go to a typed, saved address — never the GPS guess.
    final address = bookingAddressOf(ref.read(locationViewModelProvider));
    if (address == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add the full delivery address.')),
      );
      LocationSheet.show(context, startAdding: true);
      return;
    }
    setState(() => _placing = true);
    final auth = ref.read(authViewModelProvider);

    ({String path, String name})? rx;
    if (cart.prescription != null) {
      try {
        rx = await _uploadPrescription(cart.prescription!);
      } on PaymentException catch (e) {
        if (mounted) {
          setState(() => _placing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message), backgroundColor: AppColors.destructive),
          );
        }
        return;
      }
    }
    if (!mounted) return;

    final paid = await runCheckout(context, ref, {
      'type': 'medicine',
      'items': [
        for (final l in cart.lines) {'id': l.medicine.id, 'qty': l.qty},
      ],
      'prescriptionPath': ?rx?.path,
      'prescriptionName': ?rx?.name,
      'contactName': auth.userProfile['name'] ?? '',
      'address': address.fullAddress,
      'locality': address.locality,
      'city': address.city,
      'pincode': address.pincode,
      'slot': 'Delivery today, within 3 hrs',
    });
    if (!mounted) return;
    setState(() => _placing = false);
    if (paid == null) return;
    ref.read(medicineCartProvider.notifier).clear();
    context.go('/bookings/${paid.order.id}');
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(medicineCartProvider);
    final address = bookingAddressOf(ref.watch(locationViewModelProvider));
    final rxOnly = cart.isPrescriptionOnly;

    return AppShell(
      currentPath: '/medicines/cart',
      bottomBar: cart.lines.isEmpty && !rxOnly
          ? null
          : _PayBar(
              total: cart.total,
              enabled: cart.canCheckout && !_placing,
              busy: _placing,
              hint: rxOnly
                  ? 'Add the medicines on your prescription to pay online'
                  : cart.needsPrescription
                      ? 'Upload a prescription to order Rx medicines'
                      : null,
              onPay: _checkout,
            ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          ScreenHeader(
            title: 'Your cart',
            subtitle: rxOnly
                ? 'Prescription attached · add its medicines'
                : cart.lines.isEmpty
                    ? 'Nothing added yet' : '${cart.itemCount} items · delivered today',
            onBack: () => context.canPop() ? context.pop() : context.go('/medicines'),
          ),
          if (cart.lines.isEmpty && !rxOnly)
            _EmptyCart(onBrowse: () => context.canPop() ? context.pop() : context.go('/medicines'))
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  for (int i = 0; i < cart.lines.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: AppColors.border),
                    MedicineRow(
                      medicine: cart.lines[i].medicine,
                      fromPrescription: cart.lines[i].fromPrescription,
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.canPop() ? context.pop() : context.go('/medicines'),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add more medicines'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const _SectionTitle('Prescription'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: PrescriptionCard(isRequired: cart.needsPrescription),
            ),
            const SizedBox(height: 18),
            const _SectionTitle('Deliver to'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_outlined, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            address?.title ?? 'Add the delivery address',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            address?.fullAddress ?? 'House / flat, street, area, city and pincode',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => LocationSheet.show(context, startAdding: address == null),
                      style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                      child: Text(address == null ? 'Add' : 'Change', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (cart.lines.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: MedicineBill(cart: cart),
              ),
          ],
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
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  final VoidCallback onBrowse;

  const _EmptyCart({required this.onBrowse});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
      child: Column(
        children: [
          const Icon(Icons.shopping_bag_outlined, size: 48, color: AppColors.mutedForeground),
          const SizedBox(height: 12),
          const Text(
            'Your cart is empty',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            'Search for medicines or upload a prescription.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.mutedForeground),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: onBrowse,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(0, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            ),
            child: const Text('Browse medicines', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _PayBar extends StatelessWidget {
  final int total;
  final bool enabled;
  final bool busy;
  final String? hint;
  final VoidCallback onPay;

  const _PayBar({
    required this.total,
    required this.enabled,
    required this.busy,
    required this.hint,
    required this.onPay,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                hint!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TO PAY',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: AppColors.mutedForeground),
                    ),
                    Text(
                      inr(total),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.ink),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: ElevatedButton(
                  onPressed: enabled ? onPay : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.border,
                    disabledForegroundColor: AppColors.mutedForeground,
                    elevation: 0,
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
                  ),
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text(
                          'Pay & place order',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
