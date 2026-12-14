import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/content/site_contact.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/partner_avatar.dart';
import '../../../core/ui/surface.dart';
import '../../../core/ui/tappable.dart';
import '../../../core/utils/currency.dart';
import '../../../core/utils/phone_call.dart';
import '../../checkout/data/payments_service.dart';
import '../data/models/order.dart';
import '../data/orders_source.dart';
import '../data/sos_source.dart';
import 'order_widgets.dart';
import 'orders_providers.dart';
import 'visit_map.dart';

/// One booking, live from Supabase. Visits get the full tracker (OTP, live
/// map, visit timer, report & rating); centre / equipment / medicine orders
/// show their status, items and bill.
class OrderDetailScreen extends ConsumerWidget {
  final String orderId;

  const OrderDetailScreen({super.key, required this.orderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderAsync = ref.watch(orderProvider(orderId));
    return AppShell(
      currentPath: '/bookings',
      child: orderAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
        error: (_, _) => _NotFound(message: 'Could not load this booking. Check your connection and try again.'),
        data: (order) => order == null
            ? const _NotFound(message: 'It may belong to another account, or you may need to sign in again.')
            : order.status == OrderStatus.awaitingPayment
                ? _PaymentPending(order: order)
                : _OrderView(order: order),
      ),
    );
  }
}

class _NotFound extends StatelessWidget {
  final String message;

  const _NotFound({required this.message});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(title: 'Booking', subtitle: '', onSos: null, pill: null),
        EmptyState(
          icon: Icons.event_busy_outlined,
          title: 'Booking not found',
          message: message,
          action: OutlinedButton(onPressed: () => context.go('/bookings'), child: const Text('My bookings')),
        ),
      ],
    );
  }
}

class _OrderView extends ConsumerWidget {
  final Order order;

  const _OrderView({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final partner = o.partnerId == null ? null : ref.watch(partnerInfoProvider(o.partnerId!)).valueOrNull;
    final partnerName = partner?.name.isNotEmpty == true ? partner!.name : 'Your ${o.professional}';
    final sos = o.isVisit ? ref.watch(orderSosProvider(o.id)).valueOrNull : null;

    final sections = o.isVisit
        ? <Widget>[
            if (sos != null) _SosStatusCard(alert: sos),
            _StatusBanner(order: o, partnerName: partner?.name),
            if (o.showsOtp) _OtpCard(order: o),
            if (o.isTrackable && o.status != OrderStatus.inProgress) VisitMap(order: o, partnerName: partnerName),
            if (o.status == OrderStatus.inProgress && o.endsAt != null) _VisitTimer(order: o),
            _VisitStepper(order: o, partner: partner),
            if (o.partnerId != null && o.status != OrderStatus.paymentFailed)
              _PartnerCard(order: o, partner: partner)
            else if (o.isActive)
              _PartnerPlaceholder(order: o),
            if (o.status == OrderStatus.completed && o.report != null) _ReportCard(report: o.report!),
            if (o.status == OrderStatus.inProgress) _ReportRecording(firstName: _firstName(partner?.name, o)),
            if (o.status == OrderStatus.completed) _RatingCard(order: o, partnerName: partnerName),
            _PatientCard(order: o),
            BillCard(order: o),
            if (o.hasReceipt) _ReceiptButton(order: o),
          ]
        : <Widget>[
            _StatusBanner(order: o),
            _OrderStepper(order: o),
            if (o.type == OrderType.centre)
              ..._centreDetails(o)
            else if (o.type == OrderType.equipment)
              _EquipmentDetails(order: o)
            else
              _ItemsCard(order: o),
            _PatientCard(order: o),
            BillCard(order: o),
            if (o.hasReceipt) _ReceiptButton(order: o),
          ];

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(
          title: o.code,
          subtitle: o.title,
          pill: OrderStatusPill(order: o, partnerName: partner?.name),
          onSos: o.isVisit && !o.isClosed ? () => _SosSheet.show(context, o) : null,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in sections) ...[s, const SizedBox(height: 14)],
              OutlinedButton(
                onPressed: () => context.go('/bookings'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
                child: const Text('Back to My Bookings', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the payment receipt (view + download PDF) for a paid booking.
class _ReceiptButton extends StatelessWidget {
  final Order order;

  const _ReceiptButton({required this.order});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => context.push('/bookings/${order.id}/receipt'),
      icon: const Icon(Icons.receipt_long_rounded, size: 18, color: AppColors.primary),
      label: const Text('View / download receipt', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: AppColors.primary),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
      ),
    );
  }
}

/// Emergency sheet: send an SOS to the ALLCURO care team (with the phone's
/// location when permission is already granted), or call 112 / the care desk.
class _SosSheet extends ConsumerStatefulWidget {
  final Order order;

  const _SosSheet({required this.order});

  static Future<void> show(BuildContext context, Order order) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SosSheet(order: order),
    );
  }

  @override
  ConsumerState<_SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends ConsumerState<_SosSheet> {
  final _note = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pos = await SosSource.quickPosition();
      await ref.read(sosSourceProvider).raise(widget.order.id, lat: pos?.lat, lng: pos?.lng, note: _note.text.trim());
      ref.invalidate(orderSosProvider(widget.order.id));
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('SOS sent. The ALLCURO care team has been alerted and will call you.'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      final msg = e is PostgrestException ? e.message : (e is StateError ? e.message : 'Could not send the SOS.');
      messenger.showSnackBar(SnackBar(content: Text('$msg Please call 112 or the care desk.')));
    }
  }

  Future<void> _call(String number) async {
    final ok = await callNumber(number);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open the dialer. Call $number.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final careDesk = ref.watch(careDeskPhoneProvider);
    final canSend = ref.watch(sosSourceProvider).isAvailable;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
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
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
            ),
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: AppColors.destructive, size: 24),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Need urgent help?',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.destructive),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              canSend
                  ? 'Send an SOS to the ALLCURO care team for ${widget.order.code}. We share your location if you have allowed it. In a medical emergency, call 112 too.'
                  : 'In a medical emergency, call 112. You can also reach the ALLCURO care desk.',
              style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.mutedForeground),
            ),
            if (canSend) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                enabled: !_sending,
                maxLength: 300,
                maxLines: 2,
                minLines: 1,
                decoration: InputDecoration(
                  hintText: 'What is happening? (optional)',
                  counterText: '',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _sending ? null : _send,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.destructive,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
                icon: _sending
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.emergency, size: 18),
                label: Text(_sending ? 'Sending SOS…' : 'Send SOS alert', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _call('112'),
                    icon: const Icon(Icons.call, size: 18, color: AppColors.destructive),
                    label: const Text('Call 112', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.destructive)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.destructive),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                    ),
                  ),
                ),
                if (careDesk.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _call(careDesk),
                      icon: const Icon(Icons.support_agent, size: 18, color: AppColors.primary),
                      label: const Text('Care desk', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.primary),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (careDesk.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'ALLCURO care desk: $careDesk',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Where the customer's SOS stands: sent → acknowledged → resolved (live).
class _SosStatusCard extends StatelessWidget {
  final SosAlert alert;

  const _SosStatusCard({required this.alert});

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final (title, message, color) = switch (a.status) {
      'resolved' => (
        'SOS resolved',
        a.resolutionNote.isNotEmpty ? a.resolutionNote : 'The care team has closed this alert.',
        AppColors.success,
      ),
      'acknowledged' => ('SOS acknowledged', 'The ALLCURO care team is on it and will call you.', AppColors.warning),
      _ => ('SOS sent', 'Waiting for the care team to respond. If it is urgent, call 112.', AppColors.destructive),
    };
    String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final when = a.resolvedAt ?? a.acknowledgedAt ?? a.createdAt;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(a.isResolved ? Icons.check_circle_outline : Icons.emergency, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$title · ${hhmm(when)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: color)),
                const SizedBox(height: 3),
                Text(message, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? pill;
  final VoidCallback? onSos;

  const _Header({required this.title, required this.subtitle, required this.pill, required this.onSos});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: AppColors.ink),
            onPressed: () => context.canPop() ? context.pop() : context.go('/bookings'),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink),
                      ),
                    ),
                    if (pill != null) ...[const SizedBox(width: 8), Flexible(child: pill!)],
                  ],
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                  ),
              ],
            ),
          ),
          if (onSos != null)
            Tappable(
              onTap: onSos!,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: AppColors.destructive, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: const Row(
                  children: [
                    Icon(Icons.emergency, color: Colors.white, size: 14),
                    SizedBox(width: 4),
                    Text('SOS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The headline for where the booking is right now.
class _StatusBanner extends StatelessWidget {
  final Order order;
  final String? partnerName;

  const _StatusBanner({required this.order, this.partnerName});

  @override
  Widget build(BuildContext context) {
    final o = order;
    final who = (partnerName ?? '').isNotEmpty ? partnerName! : 'Your ${o.professional}';
    final detail = switch (o.status) {
      OrderStatus.paid when o.isVisit =>
        'Payment received. Our care desk is matching a verified ${o.professional} for you — you’ll see their details here.',
      // Centre admissions: what the centre answered (supabase/centre_admissions.sql).
      OrderStatus.paid when o.type == OrderType.centre && o.centreResponse == 'waitlisted' =>
        'The centre has put you on its waitlist${o.centreResponseNote.isNotEmpty ? ': ${o.centreResponseNote}' : '.'} Our care desk will call you as soon as a bed is free.',
      OrderStatus.paid when o.type == OrderType.centre && o.centreResponse == 'declined' =>
        'The centre couldn’t take this admission${o.centreResponseNote.isNotEmpty ? ': ${o.centreResponseNote}' : '.'} Our care desk will call you to arrange another centre or a full refund.',
      OrderStatus.paid => 'Payment received. Our team will confirm your booking shortly.',
      OrderStatus.assigned => '$who will start for your address soon.',
      OrderStatus.confirmed => 'Your booking is confirmed.${o.slot.isNotEmpty ? ' ${o.slot}.' : ''}',
      OrderStatus.enRoute => '$who is on the way. Keep your OTP ready.',
      OrderStatus.arrived => '$who has arrived. Share your OTP to start the visit.',
      OrderStatus.inProgress when o.isVisit => 'The visit has started. Vitals and notes are being logged.',
      OrderStatus.inProgress => 'Your booking is under way.',
      OrderStatus.completed when o.isVisit => 'Visit completed. Your visit report is below.',
      OrderStatus.completed => 'Completed. Thank you for choosing ALLCURO.',
      OrderStatus.cancelled =>
        'This booking was cancelled${o.cancelReason.isNotEmpty ? ': ${o.cancelReason}' : '.'} Any refund goes back to your original payment method.',
      OrderStatus.paymentFailed => 'The payment did not go through, so nothing was booked. No money was taken.',
      _ => 'Waiting for the payment to be confirmed.',
    };
    final c = statusColors(o.status);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(AppRadius.xxl)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(orderIcon(o), color: c.fg, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  OrderStatus.label(o, partnerName: partnerName),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.fg),
                ),
                const SizedBox(height: 4),
                Text(detail, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OtpCard extends ConsumerWidget {
  final Order order;

  const _OtpCard({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final otp = ref.watch(orderOtpProvider(order.id));
    final code = otp.valueOrNull;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF143621), Color(0xFF26593B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      child: Column(
        children: [
          const Row(
            children: [
              Icon(Icons.security_rounded, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'VISIT START OTP',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 10.5, letterSpacing: 1.2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: otp.isLoading && code == null
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : Text(
                    code ?? '— — — —',
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 10),
                  ),
          ),
          const SizedBox(height: 12),
          Text(
            otp.hasError
                ? 'Could not load your OTP. Pull down or reopen this page to try again.'
                : 'Share with your ${order.professional} when they arrive — the visit starts only with this code.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: Colors.white70, height: 1.35),
          ),
        ],
      ),
    );
  }
}

/// Countdown to `ends_at` while the visit is in progress; overtime after.
class _VisitTimer extends StatefulWidget {
  final Order order;

  const _VisitTimer({required this.order});

  @override
  State<_VisitTimer> createState() => _VisitTimerState();
}

class _VisitTimerState extends State<_VisitTimer> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static String _clock(Duration d) {
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final ends = widget.order.endsAt!;
    final left = ends.difference(DateTime.now());
    final over = left.isNegative;
    final total = widget.order.durationMinutes ?? 60;
    final done = 1 - (left.inSeconds / (total * 60)).clamp(0.0, 1.0);
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(over ? Icons.more_time_rounded : Icons.timer_outlined, color: over ? AppColors.warning : AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  over ? 'Overtime' : 'Time remaining',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
                ),
              ),
              Text(
                over ? '+${_clock(-left)}' : _clock(left),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: over ? AppColors.warning : AppColors.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: done,
              minHeight: 6,
              color: over ? AppColors.warning : AppColors.primary,
              backgroundColor: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Booked for ${total >= 60 && total % 60 == 0 ? '${total ~/ 60} hr' : '$total min'} · ends ${formatWhen(ends)}',
            style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
          ),
        ],
      ),
    );
  }
}

String _capital(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// "Asha" from the partner's name, else "Your nurse".
String _firstName(String? partnerName, Order o) {
  final first = (partnerName ?? '').trim().split(' ').first;
  return first.isNotEmpty ? first : 'Your ${o.professional}';
}

String _durationText(int mins) => mins % 60 == 0
    ? '${mins ~/ 60} hr${mins == 60 ? '' : 's'}'
    : mins > 60
        ? '${mins ~/ 60} hr ${mins % 60} min'
        : '$mins min';

/// Subtitle with the time the step was reached, like the website's StepList.
String _stamped(String subtitle, DateTime? at) => at == null ? subtitle : '$subtitle · ${formatWhen(at)}';

class _VisitStepper extends StatelessWidget {
  final Order order;
  final PartnerInfo? partner;

  const _VisitStepper({required this.order, this.partner});

  @override
  Widget build(BuildContext context) {
    final o = order;
    final pro = o.professional;
    final name = partner?.name ?? '';
    const flow = [
      OrderStatus.paid,
      OrderStatus.assigned,
      OrderStatus.enRoute,
      OrderStatus.arrived,
      OrderStatus.inProgress,
      OrderStatus.completed,
    ];
    final partnerLine = partner == null
        ? 'An ALLCURO verified $pro'
        : (partner!.qualification.isNotEmpty
            ? partner!.qualification
            : (partner!.headline.isNotEmpty ? partner!.headline : 'ALLCURO verified $pro'));
    final raw = <(String, String, DateTime?)>[
      ('Booking confirmed', 'Payment received · we’re matching a verified $pro', o.paidAt),
      (name.isNotEmpty ? '$name assigned' : '${_capital(pro)} assigned', partnerLine, o.assignedAt),
      ('On the way', 'Live location on the map', o.enRouteAt),
      ('Arrived', 'Share your OTP to start the visit', o.arrivedAt),
      (
        'Visit in progress',
        o.durationMinutes != null
            ? '${_durationText(o.durationMinutes!)} booked · timer starts with your OTP'
            : 'Timer starts with your OTP',
        o.startedAt,
      ),
      ('Visit completed', 'Visit report filed with ALLCURO', o.completedAt),
    ];
    final idx = flow.indexOf(o.status);
    return _Stepper(
      title: 'Visit status',
      steps: [for (final (t, sub, at) in raw) (t, _stamped(sub, at))],
      current: idx >= 0 ? idx : raw.where((s) => s.$3 != null).length,
      done: o.status == OrderStatus.completed,
      stopped: o.isClosed && o.status != OrderStatus.completed,
    );
  }
}

/// Status of a centre / equipment / medicine order, with times from
/// `order_events` (web OrderTracker).
class _OrderStepper extends ConsumerWidget {
  final Order order;

  const _OrderStepper({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final events = ref.watch(orderEventsProvider(o.id)).valueOrNull ?? const <OrderEvent>[];
    DateTime? firstEvent(String status) {
      for (final e in events) {
        if (e.status == status) return e.createdAt;
      }
      return null;
    }

    DateTime? at(String status) => switch (status) {
          OrderStatus.paid => o.paidAt,
          OrderStatus.completed => o.completedAt ?? firstEvent(status),
          _ => firstEvent(status),
        };
    const flow = [OrderStatus.paid, OrderStatus.confirmed, OrderStatus.inProgress, OrderStatus.completed];
    final stages = switch (o.type) {
      OrderType.centre => [
          ('Booking received', 'Payment received · room reserved, deposit in escrow'),
          ('Admission confirmed', 'The centre has confirmed your room'),
          ('Admitted', 'Checked in at the centre'),
          ('Discharged', 'Stay completed'),
        ],
      OrderType.equipment => [
          ('Order received', 'Payment received · equipment reserved'),
          ('Confirmed & sanitised', 'Hospital-grade cleaning and function test'),
          ('Delivered · Active rental', o.slot.isNotEmpty ? 'Delivery ${o.slot}' : 'Set up at home with a short demo'),
          ('Returned', 'Rental closed · deposit refund started'),
        ],
      _ => [
          ('Order placed', 'Payment received · sent to a licensed pharmacy'),
          ('Pharmacist verified', 'Medicines and any prescription checked'),
          ('Out for delivery', o.slot.isNotEmpty ? o.slot : 'Our delivery partner is on the way'),
          ('Delivered', 'Handed over at your address'),
        ],
    };
    final steps = [for (var i = 0; i < stages.length; i++) (stages[i].$1, _stamped(stages[i].$2, at(flow[i])))];
    final idx = flow.indexOf(o.status);
    return _Stepper(
      title: switch (o.type) {
        OrderType.centre => 'Admission status',
        OrderType.equipment => 'Delivery status',
        _ => 'Order status',
      },
      steps: steps,
      current: idx >= 0 ? idx : flow.where((s) => at(s) != null).length,
      done: o.status == OrderStatus.completed,
      stopped: o.isClosed && o.status != OrderStatus.completed,
    );
  }
}

class _Stepper extends StatelessWidget {
  final String title;
  final List<(String, String)> steps;

  /// Index of the step reached; -1 when the order is outside the flow
  /// (cancelled, payment failed).
  final int current;
  final bool done;

  /// Cancelled / payment failed: no step is "current".
  final bool stopped;

  const _Stepper({required this.title, required this.steps, required this.current, required this.done, this.stopped = false});

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      title: title,
      children: [
        for (var i = 0; i < steps.length; i++)
          _StepTile(
            title: steps[i].$1,
            subtitle: steps[i].$2,
            isDone: i < current || (done && i == current),
            isCurrent: i == current && !done && !stopped,
            isLast: i == steps.length - 1,
          ),
      ],
    );
  }
}

class _StepTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isDone;
  final bool isCurrent;
  final bool isLast;

  const _StepTile({required this.title, required this.subtitle, required this.isDone, this.isCurrent = false, this.isLast = false});

  @override
  Widget build(BuildContext context) {
    final reached = isDone || isCurrent;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: isCurrent ? AppColors.secondaryAccent : (isDone ? AppColors.primary : AppColors.secondary),
                shape: BoxShape.circle,
                border: isCurrent ? Border.all(color: AppColors.secondaryAccentBorder, width: 2.5) : null,
              ),
              child: Icon(
                isCurrent ? Icons.play_arrow_rounded : (isDone ? Icons.check : Icons.circle),
                size: isDone ? 13 : (isCurrent ? 12 : 8),
                color: reached ? Colors.white : AppColors.mutedForeground,
              ),
            ),
            if (!isLast) Container(width: 2, height: 28, color: isDone ? AppColors.primary : AppColors.border),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: reached ? FontWeight.w800 : FontWeight.w500,
                    color: reached ? AppColors.ink : AppColors.mutedForeground,
                  ),
                ),
                Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PartnerCard extends ConsumerWidget {
  final Order order;
  final PartnerInfo? partner;

  const _PartnerCard({required this.order, required this.partner});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = partner;
    final careDesk = ref.watch(careDeskPhoneProvider);
    final name = p?.name.isNotEmpty == true ? p!.name : 'Your ALLCURO ${order.professional}';
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PartnerAvatar(name: name, photoUrl: p?.photoUrl ?? '', size: 52, radius: 26),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink)),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.verified, color: AppColors.success, size: 16),
                      ],
                    ),
                    if (p != null && p.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(p.subtitle, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
                    ],
                    if (p?.rating != null && p!.reviewCount > 0) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 16),
                          const SizedBox(width: 2),
                          Text(
                            '${p.rating!.toStringAsFixed(1)} · ${p.reviewCount} reviews',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (order.isActive && careDesk.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ActionButton(
              icon: Icons.call_rounded,
              label: 'Call ALLCURO support',
              primary: true,
              onPressed: () => _dial(context, careDesk),
            ),
            const SizedBox(height: 8),
            Text(
              'Our care desk connects you with your ${order.professional} and stays on the line if you need help.',
              style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
            ),
          ],
        ],
      ),
    );
  }
}

/// The partner's vital signs & visit report, read-only.
class _ReportCard extends StatelessWidget {
  final VisitReport report;

  const _ReportCard({required this.report});

  @override
  Widget build(BuildContext context) {
    final r = report;
    final intervals = [('Arrival', r.arrival), ('Mid-visit', r.mid), ('Departure', r.departure)];
    return InfoCard(
      title: 'Vital signs & visit report',
      icon: Icons.monitor_heart_outlined,
      children: [
        for (final (title, reading) in intervals)
          if (!reading.isEmpty) ...[
            Text(title.toUpperCase(),
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.mutedForeground)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: Column(
                children: [
                  for (final (label, value) in reading.rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground))),
                          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        if (r.services.isNotEmpty) ...[
          const _ReportLabel('Services rendered'),
          _Chips(r.services),
        ],
        if (r.conditions.isNotEmpty) ...[
          const _ReportLabel('Patient condition'),
          _Chips(r.conditions),
        ],
        if (r.notes.isNotEmpty) ...[
          const _ReportLabel('Notes'),
          Text(r.notes, style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.ink)),
          const SizedBox(height: 10),
        ],
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 10),
        _Signature(label: 'Attending professional', name: r.partnerSignature, at: r.partnerSignedAt),
        const SizedBox(height: 6),
        _Signature(label: 'Patient / caregiver', name: r.patientSignature, at: r.patientSignedAt),
      ],
    );
  }
}

class _ReportLabel extends StatelessWidget {
  final String text;

  const _ReportLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.mutedForeground)),
      );
}

class _Chips extends StatelessWidget {
  final List<String> items;

  const _Chips(this.items);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in items)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: Text(s, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primaryDeep)),
              ),
          ],
        ),
      );
}

class _Signature extends StatelessWidget {
  final String label;
  final String name;
  final DateTime? at;

  const _Signature({required this.label, required this.name, required this.at});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(name.isEmpty ? Icons.edit_off_outlined : Icons.draw_outlined, size: 16, color: AppColors.mutedForeground),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
              children: [
                TextSpan(
                  text: name.isEmpty ? 'not signed' : name,
                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink, fontStyle: FontStyle.italic),
                ),
                if (at != null) TextSpan(text: ' · ${formatWhen(at!)}'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Stars + review after completion (rpc rate_order); read-only once rated.
class _RatingCard extends ConsumerStatefulWidget {
  final Order order;
  final String partnerName;

  const _RatingCard({required this.order, required this.partnerName});

  @override
  ConsumerState<_RatingCard> createState() => _RatingCardState();
}

class _RatingCardState extends ConsumerState<_RatingCard> {
  int _stars = 0;
  bool _saving = false;
  final _review = TextEditingController();

  @override
  void dispose() {
    _review.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_stars == 0) return;
    setState(() => _saving = true);
    String? error;
    try {
      await ref.read(ordersSourceProvider).rate(widget.order.id, _stars, _review.text.trim());
    } on PostgrestException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Please check your connection and try again.';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error == null ? 'Thank you for your feedback!' : 'Could not save your rating. $error'),
      backgroundColor: error == null ? AppColors.success : AppColors.destructive,
    ));
  }

  Widget _starRow({required int value, ValueChanged<int>? onTap}) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var star = 1; star <= 5; star++)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onTap == null ? null : () => onTap(star),
              icon: Icon(
                star <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                color: const Color(0xFFF59E0B),
                size: 34,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rated = widget.order.rating;
    if (rated != null) {
      return InfoCard(
        title: 'Your rating',
        icon: Icons.rate_review_outlined,
        children: [
          _starRow(value: rated),
          if (widget.order.review.isNotEmpty)
            Text('“${widget.order.review}”', style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.ink)),
        ],
      );
    }
    return InfoCard(
      title: 'Rate your visit',
      icon: Icons.rate_review_outlined,
      children: [
        Text('How was your visit with ${widget.partnerName}?', style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground)),
        _starRow(value: _stars, onTap: _saving ? null : (s) => setState(() => _stars = s)),
        TextField(
          controller: _review,
          maxLines: 3,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Write a review (optional)',
            hintText: 'e.g. Gentle with the dressing, punctual and caring.',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _stars == 0 || _saving ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            ),
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Text('Submit rating', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }
}

class _PatientCard extends StatelessWidget {
  final Order order;

  const _PatientCard({required this.order});

  @override
  Widget build(BuildContext context) {
    final o = order;
    final hasPatient = o.patient.name.isNotEmpty;
    // Centre / equipment: address and slot are in their own card (web PatientCard).
    if (o.type == OrderType.centre || o.type == OrderType.equipment) {
      if (!hasPatient) return const SizedBox.shrink();
      return InfoCard(
        title: 'Patient',
        children: [
          Text(o.patient.summary, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink)),
          if (o.patient.notes.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(o.patient.notes, style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600)),
          ],
        ],
      );
    }
    return InfoCard(
      title: switch (o.type) {
        OrderType.visit => 'Patient & visit address',
        OrderType.centre => 'Patient',
        _ => 'Delivery',
      },
      children: [
        if (hasPatient)
          Text(o.patient.summary, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink)),
        if (o.patient.notes.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(o.patient.notes, style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600)),
        ],
        if (o.slot.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(o.slot, style: const TextStyle(fontSize: 12, color: AppColors.ink)),
        ],
        if (o.fullAddress.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(o.fullAddress, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
        ],
        if (o.contactPhone.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Contact: ${[if (o.contactName.isNotEmpty) o.contactName, o.contactPhone].join(' · ')}',
              style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
        ],
      ],
    );
  }
}

/// What was booked, for centre / equipment / medicine orders.
class _ItemsCard extends StatelessWidget {
  final Order order;

  const _ItemsCard({required this.order});

  @override
  Widget build(BuildContext context) {
    final o = order;
    final i = o.item;
    String t(String k) => i[k] == null ? '' : '${i[k]}';
    final rows = <(String, String)>[
      ...switch (o.type) {
        OrderType.centre => [
            if (t('centreName').isNotEmpty) ('Centre', t('centreName')),
            if (t('roomType').isNotEmpty) ('Room', t('roomType')),
            if (t('days').isNotEmpty) ('Stay', '${t('days')} days'),
          ],
        OrderType.equipment => [
            if (t('planLabel').isNotEmpty) ('Plan', t('planLabel')),
            if (i['deposit'] is num && (i['deposit'] as num) > 0) ('Refundable deposit', inr(i['deposit'] as num)),
          ],
        _ => const <(String, String)>[],
      },
    ];
    final meds = o.medicineItems;
    return InfoCard(
      title: orderTypeLabel(o),
      icon: orderIcon(o),
      children: [
        Text(o.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
        const SizedBox(height: 6),
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground))),
                Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink)),
              ],
            ),
          ),
        for (final m in meds)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '${m['name'] ?? ''} × ${m['qty'] ?? 1}${(m['pack'] ?? '').toString().isNotEmpty ? '\n${m['pack']}' : ''}',
                    style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.ink),
                  ),
                ),
                if (m['price'] is num)
                  Text(inr((m['price'] as num) * ((m['qty'] as num?) ?? 1)),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink)),
              ],
            ),
          ),
        if (t('prescriptionName').isNotEmpty)
          Row(
            children: [
              const Icon(Icons.description_outlined, size: 16, color: AppColors.mutedForeground),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Prescription: ${t('prescriptionName')}',
                    style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
              ),
            ],
          ),
      ],
    );
  }
}


// ---------------------------------------------------------------- helpers

Future<void> _dial(BuildContext context, String number) async {
  final ok = await callNumber(number);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open the dialer. Call $number.')));
  }
}

Future<void> _openMaps(BuildContext context, String address) async {
  final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}');
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open Google Maps.')));
  }
}

/// Pill button used for the call / maps actions on a booking.
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onPressed;

  const _ActionButton({required this.icon, required this.label, required this.onPressed, this.primary = false});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill));
    const padding = EdgeInsets.symmetric(vertical: 12, horizontal: 12);
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13));
    return primary
        ? ElevatedButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: text,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: padding,
              shape: shape,
            ),
          )
        : OutlinedButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 18, color: AppColors.primary),
            label: DefaultTextStyle.merge(style: const TextStyle(color: AppColors.primary), child: text),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.border),
              padding: padding,
              shape: shape,
            ),
          );
  }
}

/// Active visit with no partner yet (web PartnerCard placeholder).
class _PartnerPlaceholder extends ConsumerWidget {
  final Order order;

  const _PartnerPlaceholder({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final careDesk = ref.watch(careDeskPhoneProvider);
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                child: Icon(orderIcon(order), color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your ${order.professional} will appear here',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Every ALLCURO professional is ID, licence and police verified.',
                      style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (careDesk.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ActionButton(
              icon: Icons.call_rounded,
              label: 'Call ALLCURO support',
              onPressed: () => _dial(context, careDesk),
            ),
          ],
        ],
      ),
    );
  }
}

/// In-progress visit: the report is being written (web "Recording" panel).
class _ReportRecording extends StatelessWidget {
  final String firstName;

  const _ReportRecording({required this.firstName});

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.monitor_heart_outlined, color: AppColors.primary, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Vital signs & visit report',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: AppColors.secondaryAccentSoft, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.fiber_manual_record, size: 8, color: AppColors.secondaryAccent),
                    SizedBox(width: 4),
                    Text(
                      'RECORDING',
                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: AppColors.secondaryAccent),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Text(
              '$firstName is recording vitals and care notes. The full report appears here when the visit is complete.',
              style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Documents for the centre desk — web `centreFormalities` without the OTP line.
const _centreFormalities = [
  'Govt Photo ID (Aadhaar / Passport) of patient',
  'Hospital Discharge Summary & Doctor Prescription',
  'Signed Care Agreement & Emergency Contact Consent',
];

List<Widget> _centreDetails(Order o) => [
      _CentreCard(order: o),
      if (o.isActive)
        InfoCard(
          title: 'Bring these to the centre desk',
          icon: Icons.fact_check_outlined,
          children: [
            for (final line in ['Your booking code ${o.code}', ..._centreFormalities])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.verified_user_outlined, size: 16, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(line, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.ink))),
                  ],
                ),
              ),
          ],
        ),
    ];

/// Centre, room, address + Google Maps and "Call centre" (web CentreDetails).
class _CentreCard extends ConsumerWidget {
  final Order order;

  const _CentreCard({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final partnerId = o.item['partnerId'] is String ? o.item['partnerId'] as String : '';
    final centrePhone = partnerId.isEmpty ? '' : (ref.watch(partnerInfoProvider(partnerId)).valueOrNull?.phone ?? '');
    final careDesk = ref.watch(careDeskPhoneProvider);
    final phone = centrePhone.isNotEmpty ? centrePhone : careDesk;
    final name = '${o.item['centreName'] ?? ''}'.trim();
    final room = '${o.item['roomType'] ?? ''}'.trim();
    final days = o.item['days'];
    final address = o.address.isNotEmpty ? o.address : o.fullAddress;
    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                child: const Icon(Icons.apartment_outlined, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isNotEmpty ? name : o.title,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink),
                    ),
                    if (room.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        '$room${days != null && '$days'.isNotEmpty ? ' · $days days' : ''}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                      ),
                    ],
                    if (address.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(address, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
                    ],
                    if (o.slot.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(o.slot, style: const TextStyle(fontSize: 12, color: AppColors.ink)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (address.isNotEmpty)
                Expanded(
                  child: _ActionButton(
                    icon: Icons.near_me_outlined,
                    label: 'Google Maps',
                    onPressed: () => _openMaps(context, address),
                  ),
                ),
              if (address.isNotEmpty && phone.isNotEmpty) const SizedBox(width: 10),
              if (phone.isNotEmpty)
                Expanded(
                  child: _ActionButton(
                    icon: Icons.call_rounded,
                    label: centrePhone.isNotEmpty ? 'Call centre' : 'Call ALLCURO',
                    primary: true,
                    onPressed: () => _dial(context, phone),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rental details + delivery address + equipment desk (web EquipmentDetails).
class _EquipmentDetails extends ConsumerWidget {
  final Order order;

  const _EquipmentDetails({required this.order});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final careDesk = ref.watch(careDeskPhoneProvider);
    final plan = '${o.item['planLabel'] ?? ''}'.trim();
    final deposit = o.item['deposit'];
    final rows = <(String, String)>[
      ('Equipment', o.title),
      if (plan.isNotEmpty) ('Plan', plan),
      if (o.slot.isNotEmpty) ('Delivery', o.slot),
      if (deposit is num && deposit > 0) ('Refundable deposit', inr(deposit)),
      ('Delivery address', o.address.isNotEmpty ? o.address : o.fullAddress),
    ];
    return InfoCard(
      title: 'Rental',
      icon: Icons.inventory_2_outlined,
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 120,
                  child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
                ),
                Expanded(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
        if (careDesk.isNotEmpty) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: _ActionButton(
              icon: Icons.call_rounded,
              label: 'Call equipment desk',
              primary: true,
              onPressed: () => _dial(context, careDesk),
            ),
          ),
        ],
      ],
    );
  }
}

/// A checkout whose payment hasn't been confirmed: ask Cashfree once (payments
/// `verify`), then explain (web PaymentPending). A confirmed payment moves the
/// order on, and the live stream swaps this for the normal tracker.
class _PaymentPending extends ConsumerStatefulWidget {
  final Order order;

  const _PaymentPending({required this.order});

  @override
  ConsumerState<_PaymentPending> createState() => _PaymentPendingState();
}

class _PaymentPendingState extends ConsumerState<_PaymentPending> {
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  Future<void> _verify() async {
    try {
      await ref.read(paymentsServiceProvider).verify(widget.order.id);
    } catch (e) {
      debugPrint('Payment verify for ${widget.order.id}: $e');
    }
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final careDesk = ref.watch(careDeskPhoneProvider);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(title: o.code, subtitle: o.title, pill: OrderStatusPill(order: o), onSos: null),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: _checking
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                )
              : InfoCard(
                  title: 'Payment not completed',
                  icon: Icons.error_outline_rounded,
                  children: [
                    Text(
                      'We haven’t received the payment for this booking, so nothing was charged. If money was deducted, '
                      'it updates here on its own within a few minutes${careDesk.isNotEmpty ? ' — or call us on $careDesk' : ''}.',
                      style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.mutedForeground),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _ActionButton(
                            icon: Icons.replay_rounded,
                            label: 'Book again',
                            primary: true,
                            onPressed: () => context.go('/'),
                          ),
                        ),
                        if (careDesk.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ActionButton(
                              icon: Icons.call_rounded,
                              label: 'Call support',
                              onPressed: () => _dial(context, careDesk),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
