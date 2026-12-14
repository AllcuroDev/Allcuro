import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../core/content/site_contact.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/surface.dart';
import '../data/receipt.dart';
import 'orders_providers.dart';

/// `/bookings/:id/receipt` — the payment receipt for a paid booking, with a
/// button that builds the PDF and opens the system share / save sheet
/// (Files, Drive, WhatsApp, print…). On web it downloads the file.
class ReceiptScreen extends ConsumerStatefulWidget {
  final String orderId;

  const ReceiptScreen({super.key, required this.orderId});

  @override
  ConsumerState<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends ConsumerState<ReceiptScreen> {
  bool _busy = false;

  Future<void> _download(Receipt r) async {
    setState(() => _busy = true);
    try {
      final bytes = await buildReceiptPdf(r);
      await Printing.sharePdf(bytes: bytes, filename: r.fileName);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not create the receipt PDF. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderProvider(widget.orderId));
    final order = orderAsync.valueOrNull;
    final partnerId = order != null && order.isVisit ? order.partnerId : null;
    final partner = partnerId == null ? null : ref.watch(partnerInfoProvider(partnerId)).valueOrNull;
    final contact = ref.watch(siteContactProvider).valueOrNull ?? SiteContact.empty;
    final receipt = order != null && order.hasReceipt ? Receipt.of(order, partnerName: partner?.name, contact: contact) : null;

    Widget body;
    if (orderAsync.isLoading && order == null) {
      body = const Center(child: CircularProgressIndicator(color: AppColors.primary));
    } else if (receipt == null) {
      body = _Message(
        order == null
            ? 'We couldn’t load this receipt. It may belong to another account, or you may need to sign in again.'
            : 'A receipt is available once the payment for this booking has gone through.',
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          _ReceiptCard(receipt: receipt),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : () => _download(receipt),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.download_rounded),
            label: const Text('Download PDF', style: TextStyle(fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            ),
          ),
        ],
      );
    }

    return AppShell(
      currentPath: '/bookings',
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: AppColors.card,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: AppColors.ink),
                  onPressed: () => context.canPop() ? context.pop() : context.go('/bookings/${widget.orderId}'),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Payment receipt',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink)),
                      if (order != null)
                        Text(order.code, style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mutedForeground)),
        ),
      );
}

class _ReceiptCard extends StatelessWidget {
  final Receipt receipt;

  const _ReceiptCard({required this.receipt});

  static const _label = TextStyle(fontSize: 10.5, color: AppColors.mutedForeground, letterSpacing: 0.4);
  static const _value = TextStyle(fontSize: 13, color: AppColors.ink);

  Widget _rows(List<(String, String)> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(k.toUpperCase(), style: _label), const SizedBox(height: 2), Text(v, style: _value)],
              ),
            ),
        ],
      );

  Widget _line(String label, String value, {bool bold = false, Color? color}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: bold ? AppColors.ink : AppColors.border, width: bold ? 1.5 : 1)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(fontSize: bold ? 15 : 13, fontWeight: bold ? FontWeight.w800 : null, color: color ?? AppColors.ink)),
            ),
            Text(value,
                style: TextStyle(fontSize: bold ? 15 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color ?? AppColors.ink)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final o = r.order;
    final contactLine = [r.contact.phoneDisplay, r.contact.email].where((s) => s.isNotEmpty).join(' · ');
    return Surface(
      radius: 16,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ALLCURO',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.primary, letterSpacing: 0.5)),
                    if (r.contact.address.isNotEmpty)
                      Text(r.contact.address, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
                    if (contactLine.isNotEmpty)
                      Text(contactLine, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('Payment Receipt', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                  Text(receiptDate(o.paidAt), style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
                  if (r.refunded || r.cancelled)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        border: Border.all(color: r.refunded ? AppColors.destructive : AppColors.warning, width: 1.5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.refunded ? 'REFUNDED' : 'CANCELLED',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: r.refunded ? AppColors.destructive : AppColors.warning,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: AppColors.primary, thickness: 2)),
          _rows(r.details),
          const SizedBox(height: 4),
          for (final l in r.lines) _line(l.label, receiptMoney(l.amount), color: l.amount < 0 ? AppColors.success : null),
          if (o.discount > 0) _line('Total discount', receiptMoney(-o.discount)),
          _line(r.refunded ? 'Amount paid (refunded)' : 'Amount paid', receiptMoney(o.amount), bold: true),
          const SizedBox(height: 16),
          _rows(r.payment),
          const Divider(color: AppColors.border),
          const SizedBox(height: 6),
          Text(r.footnote, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
        ],
      ),
    );
  }
}
