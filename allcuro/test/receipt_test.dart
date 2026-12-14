import 'package:allcuro/core/content/site_contact.dart';
import 'package:allcuro/features/bookings/data/models/order.dart';
import 'package:allcuro/features/bookings/data/receipt.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row({String payment = 'paid', String status = 'completed', String? paidAt = '2026-12-10T09:30:00Z'}) => {
      'id': 'o1',
      'code': 'ALC-DOC-12345',
      'type': 'visit',
      'visit_kind': 'doctor',
      'title': 'General Physician',
      'item': {'couponTitle': 'WELCOME100'},
      'slot': 'Today · Morning',
      'patient': {'name': 'Asha'},
      'contact_name': 'Ravi',
      'contact_phone': '+919999999999',
      'address': '12 MG Road, Bengaluru',
      'lines': [
        {'label': 'General Physician', 'amount': 999},
        {'label': 'Coupon discount', 'amount': -100},
        {'label': 'GST (18%)', 'amount': 161},
      ],
      'subtotal': 999,
      'discount': 100,
      'amount': 1060,
      'payment_status': payment,
      'payment_method': 'upi',
      'cf_order_id': 'cf_order_1',
      'cf_payment_id': '55512',
      'paid_at': paidAt,
      'status': status,
    };

void main() {
  test('receipt shows booking, partner, bill and payment reference', () {
    final o = Order.fromRow(_row());
    expect(o.hasReceipt, isTrue);
    final r = Receipt.of(o, partnerName: 'Dr. Meera Rao', contact: const SiteContact(email: 'care@allcuro.com'));
    expect(r.details, contains(('Professional', 'Dr. Meera Rao')));
    expect(r.payment, containsAll([('Payment ID', '55512'), ('Payment reference', 'cf_order_1'), ('Coupon', 'WELCOME100')]));
    expect(r.lines.length, 3);
    expect(r.fileName, 'ALLCURO-Receipt-ALC-DOC-12345.pdf');
    expect(receiptMoney(123456.5), '₹1,23,456.50');
    expect(receiptMoney(-100, rupee: 'Rs. '), '– Rs. 100.00');
  });

  test('no receipt before payment; refunded receipts are marked', () {
    expect(Order.fromRow(_row(payment: 'pending', status: 'awaiting_payment', paidAt: null)).hasReceipt, isFalse);
    final refunded = Receipt.of(Order.fromRow(_row(payment: 'refunded', status: 'cancelled')));
    expect(refunded.refunded, isTrue);
    expect(refunded.footnote, contains('refunded'));
  });

  test('builds a PDF (offline font fallback)', () async {
    final bytes = await buildReceiptPdf(Receipt.of(Order.fromRow(_row())));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
