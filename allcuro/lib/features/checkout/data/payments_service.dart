import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cashfree_pg_sdk/api/cferrorresponse/cferrorresponse.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpayment/cfwebcheckoutpayment.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpaymentgateway/cfpaymentgatewayservice.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfsession/cfsession.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfenums.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfexceptions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_config.dart';
import '../../bookings/data/models/order.dart';

// Checkout through Cashfree Payments — the app twin of
// allcuro_web/src/lib/cashfree.ts. The `payments` Edge Function
// (allcuro_backend/supabase/functions/payments) prices the booking from the catalog and
// creates the Cashfree order; the Cashfree SDK shows the payment page; then
// the function confirms the result with Cashfree (the webhook does the same
// server-to-server, whichever comes first). The app never sends an amount.

/// A readable reason the payment didn't go through — shown to the customer as is.
class PaymentException implements Exception {
  final String message;

  /// The booking (orders.id) created before the payment failed, if any — so
  /// the customer can open it from the failure screen (web PaymentDialog).
  final String? orderId;

  const PaymentException(this.message, {this.orderId});

  @override
  String toString() => message;
}

/// What `payments/create` returns.
@immutable
class CreatedCheckout {
  final String orderId;
  final String code;
  final num amount;
  final List<OrderLine> lines;
  final String paymentSessionId;

  /// 'sandbox' | 'production'.
  final String environment;

  const CreatedCheckout({
    required this.orderId,
    required this.code,
    required this.amount,
    required this.lines,
    required this.paymentSessionId,
    required this.environment,
  });

  factory CreatedCheckout.fromJson(Map<String, dynamic> j) => CreatedCheckout(
        orderId: '${j['orderId'] ?? ''}',
        code: '${j['code'] ?? ''}',
        amount: j['amount'] is num ? j['amount'] as num : 0,
        lines: orderLinesFrom(j['lines']),
        paymentSessionId: '${j['paymentSessionId'] ?? ''}',
        environment: '${j['environment'] ?? 'sandbox'}',
      );

  /// The Cashfree order id the function created for [orderId] (`AC` + uuid without dashes).
  String get cashfreeOrderId => 'AC${orderId.replaceAll('-', '')}';
}

/// The paid booking, after Cashfree confirmed it.
@immutable
class PaidCheckout {
  final CreatedCheckout checkout;
  final Order order;

  const PaidCheckout(this.checkout, this.order);
}

/// Calls the `payments` Edge Function as the signed-in customer.
class PaymentsService {
  final Dio _dio;

  PaymentsService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 40),
            ));

  Future<Map<String, dynamic>> _call(String route, Map<String, dynamic> body) async {
    final client = supabaseOrNull;
    if (client == null) throw const PaymentException('Online payments aren’t available in this build.');
    var session = client.auth.currentSession;
    if (session == null) throw const PaymentException('Please sign in to continue.');
    if (session.isExpired) {
      try {
        session = (await client.auth.refreshSession()).session ?? session;
      } catch (_) {
        throw const PaymentException('Your session has expired. Please sign in again.');
      }
    }
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '${SupabaseConfig.url}/functions/v1/payments/$route',
        data: body,
        options: Options(headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${session.accessToken}',
          'apikey': SupabaseConfig.anonKey,
        }),
      );
      return res.data ?? const {};
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map && data['error'] is String ? data['error'] as String : null;
      if (message != null && message.isNotEmpty) throw PaymentException(message);
      if (e.type == DioExceptionType.connectionError || e.type == DioExceptionType.connectionTimeout) {
        throw const PaymentException('No internet connection. Please check your network and try again.');
      }
      throw PaymentException(route == 'create'
          ? 'Payment could not be started. Please try again.'
          : 'We couldn’t confirm the payment yet. If money was taken, your booking will update in a few minutes.');
    }
  }

  /// [request] is the booking as chosen (see BOOKING_FLOW.md → payments `create`).
  Future<CreatedCheckout> create(Map<String, dynamic> request) async {
    final checkout = CreatedCheckout.fromJson(await _call('create', request));
    if (checkout.orderId.isEmpty || checkout.paymentSessionId.isEmpty) {
      throw const PaymentException('Payment could not be started. Please try again.');
    }
    return checkout;
  }

  /// Confirms with Cashfree and returns the order row (payment_status 'paid' on success).
  Future<Order> verify(String orderId) async {
    final res = await _call('verify', {'orderId': orderId});
    final row = res['order'];
    if (row is! Map) throw const PaymentException('We couldn’t confirm the payment. Please check My Bookings.');
    return Order.fromRow(Map<String, dynamic>.from(row));
  }
}

/// Opens Cashfree's hosted checkout (UPI apps, cards, net banking, wallets)
/// and completes once the customer finishes or closes it. Finishing doesn't
/// mean paid — always verify afterwards.
class CashfreeGateway {
  const CashfreeGateway();

  Future<void> open(CreatedCheckout checkout) {
    final done = Completer<void>();
    final CFSession session;
    try {
      session = CFSessionBuilder()
          .setEnvironment(checkout.environment == 'production' ? CFEnvironment.PRODUCTION : CFEnvironment.SANDBOX)
          .setOrderId(checkout.cashfreeOrderId)
          .setPaymentSessionId(checkout.paymentSessionId)
          .build();
    } on CFException catch (e) {
      throw PaymentException('Payment could not be started (${e.message}).');
    }
    final gateway = CFPaymentGatewayService();
    gateway.setCallback(
      (_) {
        if (!done.isCompleted) done.complete();
      },
      (CFErrorResponse error, _) {
        // Cancelled / failed attempts are settled by `verify` — it reports
        // what Cashfree actually recorded for the order.
        debugPrint('Cashfree: ${error.getCode()} ${error.getMessage()}');
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      gateway.doPayment(CFWebCheckoutPaymentBuilder().setSession(session).build());
    } on CFException catch (e) {
      throw PaymentException('Payment could not be started (${e.message}).');
    }
    // The SDK always answers; the timeout only guards a lost callback.
    return done.future.timeout(const Duration(minutes: 30), onTimeout: () {});
  }
}

/// create → Cashfree checkout → verify, for every kind of booking.
class CheckoutFlow {
  final PaymentsService _payments;
  final CashfreeGateway _gateway;

  const CheckoutFlow(this._payments, this._gateway);

  /// Resolves with the paid booking; throws [PaymentException] otherwise.
  Future<PaidCheckout> pay(Map<String, dynamic> request) async {
    final checkout = await _payments.create(request);
    final Order order;
    try {
      await _gateway.open(checkout);
      order = await _payments.verify(checkout.orderId);
    } on PaymentException catch (e) {
      throw PaymentException(e.message, orderId: checkout.orderId);
    }
    if (order.paymentStatus != 'paid') {
      throw PaymentException(
        'Payment was not completed. No money was taken — you can try again.',
        orderId: checkout.orderId,
      );
    }
    return PaidCheckout(checkout, order);
  }
}

final paymentsServiceProvider = Provider<PaymentsService>((ref) => PaymentsService());
final cashfreeGatewayProvider = Provider<CashfreeGateway>((ref) => const CashfreeGateway());
final checkoutFlowProvider = Provider<CheckoutFlow>(
  (ref) => CheckoutFlow(ref.watch(paymentsServiceProvider), ref.watch(cashfreeGatewayProvider)),
);
