import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../bookings/presentation/payment_failed_sheet.dart';
import '../data/payments_service.dart';

/// Runs create → Cashfree → verify for [request] and returns the paid
/// booking, or null after telling the customer why it didn't go through
/// (coupon invalid, payments not set up, payment cancelled…).
Future<PaidCheckout?> runCheckout(BuildContext context, WidgetRef ref, Map<String, dynamic> request) async {
  String message;
  try {
    return await ref.read(checkoutFlowProvider).pay(request);
  } on PaymentException catch (e) {
    message = e.message;
    // A booking was created but not paid: offer "View booking" / "Try again"
    // like the website's PaymentDialog. Medicine checkout keeps its snackbar.
    if (e.orderId != null && request['type'] != 'medicine' && context.mounted) {
      final choice = await PaymentFailedSheet.show(context, message: message, orderId: e.orderId);
      if (choice == PaymentFailedChoice.retry && context.mounted) return runCheckout(context, ref, request);
      return null;
    }
  } catch (e) {
    debugPrint('Checkout failed: $e');
    message = 'Something went wrong with the payment. No money was taken — please try again.';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: AppColors.destructive,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
    ));
  }
  return null;
}

/// "Paid online via Cashfree" reassurance shown under every pay button's bill.
class SecurePaymentNote extends StatelessWidget {
  final String? extra;

  const SecurePaymentNote({super.key, this.extra});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.mutedForeground),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            [
              'Secure online payment by Cashfree — UPI, cards, net banking & wallets. '
                  'The final amount, with any offer, is confirmed on the payment page.',
              ?extra,
            ].join(' '),
            style: const TextStyle(fontSize: 11.5, height: 1.35, color: AppColors.mutedForeground),
          ),
        ),
      ],
    );
  }
}

/// Optional coupon code field (validated by the payments function at checkout).
class CouponField extends StatelessWidget {
  final TextEditingController controller;

  const CouponField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(
        labelText: 'Coupon code (optional)',
        hintText: 'Best available offer is applied automatically',
        border: OutlineInputBorder(),
        isDense: true,
        prefixIcon: Icon(Icons.local_offer_outlined, size: 18),
      ),
    );
  }
}
