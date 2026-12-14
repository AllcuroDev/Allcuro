import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';

/// What the customer picked on [PaymentFailedSheet].
enum PaymentFailedChoice { retry, viewBooking, dismiss }

/// "Payment not completed" — the app twin of the website's PaymentDialog
/// failure state: the reason, a link to the booking that was created, and
/// "Try again".
class PaymentFailedSheet extends StatelessWidget {
  final String message;
  final String? orderId;

  /// Not confirmed yet (rather than failed): no "Try again", so the customer
  /// isn't charged twice while Cashfree settles the first payment.
  final bool pending;

  const PaymentFailedSheet({super.key, required this.message, this.orderId, this.pending = false});

  /// Shows the sheet; opens the booking itself when "View booking" is chosen.
  static Future<PaymentFailedChoice> show(
    BuildContext context, {
    required String message,
    String? orderId,
    bool pending = false,
  }) async {
    final choice = await showModalBottomSheet<PaymentFailedChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PaymentFailedSheet(message: message, orderId: orderId, pending: pending),
    );
    if (choice == PaymentFailedChoice.viewBooking && orderId != null && context.mounted) {
      context.push('/bookings/$orderId');
    }
    return choice ?? PaymentFailedChoice.dismiss;
  }

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill));
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
            ),
            Center(
              child: Container(
                width: 60,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: pending ? AppColors.warningSoft : const Color(0xFFFDECEC),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  pending ? Icons.hourglass_top_rounded : Icons.error_outline_rounded,
                  color: pending ? AppColors.warning : AppColors.destructive,
                  size: 32,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              pending ? 'Confirming your payment' : 'Payment not completed',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.mutedForeground),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (orderId != null) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(PaymentFailedChoice.viewBooking),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: shape,
                      ),
                      child: const Text('View booking', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink)),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                if (!pending) Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(PaymentFailedChoice.retry),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: shape,
                    ),
                    child: const Text('Try again', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
