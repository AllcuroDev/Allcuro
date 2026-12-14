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
  var confirming = false;
  void closeConfirming() {
    if (confirming && context.mounted) Navigator.of(context, rootNavigator: true).pop();
    confirming = false;
  }

  try {
    final paid = await ref.read(checkoutFlowProvider).pay(
      request,
      onConfirming: () {
        if (!context.mounted) return;
        confirming = true;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          useRootNavigator: true,
          builder: (_) => const PopScope(canPop: false, child: _ConfirmingDialog()),
        );
      },
    );
    closeConfirming();
    return paid;
  } on PaymentException catch (e) {
    closeConfirming();
    message = e.message;
    // A booking was created but not paid: offer "View booking" / "Try again"
    // like the website's PaymentDialog. Medicine checkout keeps its snackbar.
    if (e.orderId != null && (request['type'] != 'medicine' || e.pending) && context.mounted) {
      final choice = await PaymentFailedSheet.show(context, message: message, orderId: e.orderId, pending: e.pending);
      if (choice == PaymentFailedChoice.retry && context.mounted) return runCheckout(context, ref, request);
      return null;
    }
  } catch (e) {
    closeConfirming();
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

/// Shown between the Cashfree checkout closing and the result being known.
class _ConfirmingDialog extends StatelessWidget {
  const _ConfirmingDialog();

  @override
  Widget build(BuildContext context) {
    return const Dialog(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3)),
            SizedBox(height: 16),
            Text('Confirming your payment…', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
            SizedBox(height: 6),
            Text(
              'This takes a few seconds. Please don’t close the app.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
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
