import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/surface.dart';
import '../../../core/utils/currency.dart';
import '../data/models/order.dart';

IconData orderIcon(Order o) => switch (o.type) {
      OrderType.visit => Icons.medical_services_outlined,
      OrderType.centre => Icons.apartment_outlined,
      OrderType.equipment => Icons.inventory_2_outlined,
      OrderType.medicine => Icons.medication_outlined,
    };

String orderTypeLabel(Order o) => switch (o.type) {
      OrderType.visit => switch (o.visitKind) {
          'doctor' => 'Doctor visit',
          'physiotherapist' => 'Physiotherapy visit',
          _ => 'Nurse visit',
        },
      OrderType.centre => 'Care centre admission',
      OrderType.equipment => 'Equipment rental',
      OrderType.medicine => 'Medicine order',
    };

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "3 Dec, 4:05 PM".
String formatWhen(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '${t.day} ${_months[t.month - 1]}, $h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Colour of a status badge: green when done, red when it went wrong.
({Color bg, Color fg}) statusColors(String status) => switch (status) {
      OrderStatus.completed => (bg: AppColors.secondary, fg: AppColors.mutedForeground),
      OrderStatus.cancelled || OrderStatus.paymentFailed => (bg: const Color(0xFFFDECEC), fg: AppColors.destructive),
      _ => (bg: AppColors.primarySoft, fg: AppColors.primary),
    };

class OrderStatusPill extends StatelessWidget {
  final Order order;
  final String? partnerName;

  const OrderStatusPill({super.key, required this.order, this.partnerName});

  @override
  Widget build(BuildContext context) {
    final c = statusColors(order.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Text(
        OrderStatus.label(order, partnerName: partnerName).toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: c.fg),
      ),
    );
  }
}

/// The bill exactly as charged (orders.lines → amount).
class BillCard extends StatelessWidget {
  final Order order;

  const BillCard({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Bill', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink)),
              ),
              _PaymentPill(order: order),
            ],
          ),
          const SizedBox(height: 10),
          if (order.lines.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _BillRow(label: order.title, value: inr(order.amount)),
            ),
          for (final l in order.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _BillRow(label: l.label, value: l.amount < 0 ? '- ${inr(-l.amount)}' : inr(l.amount)),
            ),
          const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1, color: AppColors.border)),
          _BillRow(label: order.wasPaid ? 'Total paid' : 'Total', value: inr(order.amount), bold: true),
          if (order.wasPaid && order.paymentMethod.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'via ${order.paymentMethod.replaceAll('_', ' ')}',
              style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
            ),
          ],
        ],
      ),
    );
  }
}

/// Paid / Refunded / Failed / Pending — web PaymentCard's pill.
class _PaymentPill extends StatelessWidget {
  final Order order;

  const _PaymentPill({required this.order});

  @override
  Widget build(BuildContext context) {
    final label = switch (order.paymentStatus) {
      'refunded' => 'Refunded',
      'paid' => 'Paid',
      'failed' => 'Failed',
      _ => 'Pending',
    };
    final warm = !order.wasPaid;
    final bg = warm ? AppColors.warningSoft : AppColors.primarySoft;
    final fg = warm ? AppColors.warning : AppColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }
}

class _BillRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;

  const _BillRow({required this.label, required this.value, this.bold = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: bold ? 13.5 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? AppColors.ink : AppColors.mutedForeground,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(fontSize: bold ? 14 : 12.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: AppColors.ink),
        ),
      ],
    );
  }
}

/// Small titled card used across the booking screens.
class InfoCard extends StatelessWidget {
  final String title;
  final IconData? icon;
  final List<Widget> children;

  const InfoCard({super.key, required this.title, this.icon, required this.children});

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: AppColors.primary, size: 18),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}
