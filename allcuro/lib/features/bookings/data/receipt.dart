import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/content/site_contact.dart';
import 'models/order.dart';

/// A customer's payment receipt for one paid booking — the same content on
/// screen ([ReceiptScreen]) and in the PDF ([buildReceiptPdf]), matching the
/// website's `/bookings/:id/receipt`. A payment receipt, not a GST invoice.
@immutable
class Receipt {
  final Order order;
  final String providerLabel;
  final String providerName;
  final SiteContact contact;

  const Receipt({required this.order, this.providerLabel = '', this.providerName = '', this.contact = SiteContact.empty});

  /// [partnerName] is the assigned partner's public name (visits only).
  factory Receipt.of(Order o, {String? partnerName, SiteContact contact = SiteContact.empty}) {
    final centre = '${o.item['centreName'] ?? ''}'.trim();
    final isCentre = o.type == OrderType.centre;
    final name = isCentre ? centre : (o.isVisit ? (partnerName ?? '').trim() : '');
    return Receipt(
      order: o,
      providerLabel: isCentre ? 'Care centre' : 'Professional',
      providerName: name,
      contact: contact,
    );
  }

  bool get refunded => order.isRefunded;
  bool get cancelled => order.status == OrderStatus.cancelled;

  String get typeLabel => switch (order.type) {
        OrderType.visit => 'Home visit',
        OrderType.centre => 'Care centre admission',
        OrderType.equipment => 'Equipment rental',
        OrderType.medicine => 'Medicine order',
      };

  String get coupon => '${order.item['couponTitle'] ?? ''}'.trim();

  List<OrderLine> get lines =>
      order.lines.isNotEmpty ? order.lines : [OrderLine(label: order.title, amount: order.amount)];

  /// (label, value) rows describing the booking.
  List<(String, String)> get details => [
        ('Booking', order.code),
        ('Type', typeLabel),
        ('Service', order.title),
        if (providerName.isNotEmpty) (providerLabel, providerName),
        if (order.slot.isNotEmpty) ('Scheduled', order.slot),
        if (order.completedAt != null) ('Completed on', receiptDate(order.completedAt)),
        if (order.patient.name.isNotEmpty) ('Patient', order.patient.name),
        ('Billed to', [order.contactName, order.contactPhone].where((s) => s.isNotEmpty).join(' · ').ifEmpty('—')),
        if (order.address.isNotEmpty) ('Address', order.address),
      ];

  /// (label, value) rows describing the payment.
  List<(String, String)> get payment => [
        ('Paid on', receiptDate(order.paidAt)),
        ('Method', order.paymentMethod.isEmpty ? 'Cashfree' : 'Cashfree · ${order.paymentMethod.replaceAll('_', ' ')}'),
        if (order.cfPaymentId.isNotEmpty) ('Payment ID', order.cfPaymentId),
        if (order.cfOrderId.isNotEmpty) ('Payment reference', order.cfOrderId),
        if (coupon.isNotEmpty) ('Coupon', coupon),
      ];

  String get footnote =>
      '${refunded ? 'This payment has been refunded to the original payment method.' : cancelled ? 'This booking was cancelled. Any refund goes back to the original payment method.' : 'Thank you for choosing ALLCURO.'} '
      'This is a computer-generated payment receipt and needs no signature. It is not a tax invoice.';

  String get fileName => 'ALLCURO-Receipt-${order.code}.pdf';
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "14 Dec 2026, 3:05 PM" (local time); '' for null.
String receiptDate(DateTime? d) {
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]} ${d.year}, $h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "1,23,456.00" — Indian grouping, two decimals, no sign.
String receiptAmount(num amount) {
  final fixed = amount.abs().toStringAsFixed(2);
  final dot = fixed.indexOf('.');
  final digits = fixed.substring(0, dot);
  var grouped = digits;
  if (digits.length > 3) {
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  return '$grouped${fixed.substring(dot)}';
}

/// "₹1,299.00" / "– ₹100.00"; [rupee] is 'Rs. ' when the PDF font has no ₹.
String receiptMoney(num amount, {String rupee = '₹'}) => '${amount < 0 ? '– ' : ''}$rupee${receiptAmount(amount)}';

/// The receipt as an A4 PDF. Uses Noto Sans (fetched once by `printing`) so
/// the ₹ sign renders; falls back to the built-in font and "Rs." offline.
Future<Uint8List> buildReceiptPdf(Receipt r) async {
  pw.ThemeData theme;
  var rupee = '₹';
  try {
    theme = pw.ThemeData.withFont(
      base: await PdfGoogleFonts.notoSansRegular(),
      bold: await PdfGoogleFonts.notoSansBold(),
    );
  } catch (_) {
    theme = pw.ThemeData.base();
    rupee = 'Rs. ';
  }
  String money(num n) => receiptMoney(n, rupee: rupee);
  // The built-in font has no "–" or "·" either.
  String plain(String s) => rupee == '₹' ? s : s.replaceAll('–', '-').replaceAll('·', '|');

  const green = PdfColor.fromInt(0xFF26593B);
  const grey = PdfColor.fromInt(0xFF6B7280);
  const line = PdfColor.fromInt(0xFFE5E7EB);
  final o = r.order;

  pw.Widget grid(List<(String, String)> rows) => pw.Wrap(
        spacing: 24,
        runSpacing: 8,
        children: [
          for (final (k, v) in rows)
            pw.SizedBox(
              width: 240,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(k.toUpperCase(), style: const pw.TextStyle(fontSize: 8, color: grey)),
                  pw.Text(plain(v), style: const pw.TextStyle(fontSize: 10.5)),
                ],
              ),
            ),
        ],
      );

  pw.Widget row(String label, String value, {bool bold = false, PdfColor? color}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        decoration: pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: bold ? PdfColors.black : line, width: bold ? 1.5 : 0.7)),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(plain(label),
                  style: pw.TextStyle(fontSize: bold ? 12 : 10.5, fontWeight: bold ? pw.FontWeight.bold : null, color: color)),
            ),
            pw.Text(plain(value),
                style: pw.TextStyle(fontSize: bold ? 12 : 10.5, fontWeight: bold ? pw.FontWeight.bold : null, color: color)),
          ],
        ),
      );

  final contactLine = [r.contact.phoneDisplay, r.contact.email].where((s) => s.isNotEmpty).join('  |  ');
  final doc = pw.Document(title: 'ALLCURO payment receipt ${o.code}', author: 'ALLCURO', theme: theme);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 12),
            decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: green, width: 2))),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('ALLCURO', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: green)),
                    pw.Text('Healthcare, Made Simple.', style: const pw.TextStyle(fontSize: 9, color: grey)),
                    if (r.contact.address.isNotEmpty)
                      pw.SizedBox(width: 260, child: pw.Text(plain(r.contact.address), style: const pw.TextStyle(fontSize: 9, color: grey))),
                    if (contactLine.isNotEmpty) pw.Text(contactLine, style: const pw.TextStyle(fontSize: 9, color: grey)),
                    pw.Text('allcuro.com', style: const pw.TextStyle(fontSize: 9, color: grey)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Payment Receipt', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Receipt no. ${o.code}', style: const pw.TextStyle(fontSize: 9.5)),
                    pw.Text(receiptDate(o.paidAt), style: const pw.TextStyle(fontSize: 9.5, color: grey)),
                    if (r.refunded || r.cancelled)
                      pw.Container(
                        margin: const pw.EdgeInsets.only(top: 6),
                        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: r.refunded ? PdfColors.red700 : PdfColors.orange800, width: 1.5),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          r.refunded ? 'REFUNDED' : 'BOOKING CANCELLED',
                          style: pw.TextStyle(
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                            color: r.refunded ? PdfColors.red700 : PdfColors.orange800,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          grid(r.details),
          pw.SizedBox(height: 16),
          row('DESCRIPTION', 'AMOUNT', color: grey),
          for (final l in r.lines) row(l.label, money(l.amount), color: l.amount < 0 ? PdfColors.green800 : null),
          if (o.discount > 0) row('Total discount', money(-o.discount)),
          row(r.refunded ? 'Amount paid (refunded)' : 'Amount paid', money(o.amount), bold: true),
          pw.SizedBox(height: 16),
          grid(r.payment),
          pw.Spacer(),
          pw.Container(
            padding: const pw.EdgeInsets.only(top: 10),
            decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: line))),
            child: pw.Text(plain(r.footnote), style: const pw.TextStyle(fontSize: 8.5, color: grey)),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}
