import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/supabase_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/partner_avatar.dart';
import '../../core/utils/currency.dart';
import '../auth/presentation/auth_view_model.dart';
import '../auth/presentation/quick_login_sheet.dart';
import '../nurses/data/models/nurse.dart';
import '../partners/data/nearby.dart';
import 'booking_rules.dart';

/// First and last slot of the day, and the gap between slots.
const _firstHour = 7;
const _lastHour = 21;
const _stepMinutes = 30;

/// Every slot of [day] the slot grid shows (07:00–21:00, every 30 min).
List<DateTime> daySlots(DateTime day) => [
  for (var m = _firstHour * 60; m <= _lastHour * 60; m += _stepMinutes)
    DateTime(day.year, day.month, day.day, m ~/ 60, m % 60),
];

bool _signedIn(WidgetRef ref) {
  final s = ref.read(authViewModelProvider).status;
  return s == AuthStatus.onboarded || s == AuthStatus.authenticated;
}

/// Continue on a slot sheet: [then] when signed in. A guest gets Quick Login
/// over the sheet and stays on it with their choices kept; they tap Continue
/// again when they are ready.
Future<void> continueSignedIn(
  BuildContext context,
  WidgetRef ref, {
  required String subtitle,
  required VoidCallback then,
}) async {
  if (_signedIn(ref)) return then();
  await QuickLoginSheet.show(context, title: 'Quick Login to Continue', subtitle: subtitle);
}

/// Book a visit: pick the slot (and the service, when opened from a
/// professional's profile) and log in if needed on the sheet, then the checkout.
Future<void> startVisitBooking(
  BuildContext context,
  WidgetRef ref, {
  Nurse? pro,
  required List<BookOption> options,
  BookOption? initial,
  String? subId,
  String? subName,
  String? proTitle,
}) async {
  if (options.isEmpty) return;
  final picked = await showModalBottomSheet<({BookOption option, VisitTime time})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => VisitSlotSheet(
      pro: pro,
      options: options,
      initial: initial ?? (options.length == 1 ? options.first : null),
      subName: subName,
      proTitle: proTitle,
    ),
  );
  if (picked == null || !context.mounted) return;
  context.push(
    visitCheckoutPath(
      option: picked.option.id,
      service: picked.option.serviceId,
      sub: subId,
      pro: pro?.id ?? anyPro,
      time: picked.time,
    ),
  );
}

/// Bottom sheet: who / what, then the date strip and time slots, then Continue.
class VisitSlotSheet extends ConsumerStatefulWidget {
  final Nurse? pro;
  final List<BookOption> options;
  final BookOption? initial;
  final String? subName;

  /// Title when no professional is chosen ("Any available doctor").
  final String? proTitle;

  const VisitSlotSheet({super.key, this.pro, required this.options, this.initial, this.subName, this.proTitle});

  @override
  ConsumerState<VisitSlotSheet> createState() => _VisitSlotSheetState();
}

class _VisitSlotSheetState extends ConsumerState<VisitSlotSheet> {
  late BookOption? _option = widget.initial;
  VisitTime? _time;

  @override
  Widget build(BuildContext context) {
    final pro = widget.pro;
    final option = _option;
    return _SheetFrame(
      header: Row(
        children: [
          if (pro != null)
            PartnerAvatar(name: pro.name, photoUrl: pro.photo, size: 44, radius: 22)
          else
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
              child: const Icon(Icons.support_agent_rounded, color: AppColors.primary),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pro?.name ?? widget.proTitle ?? 'Any available professional',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
                ),
                if (option != null)
                  Text(
                    [option.title, if (widget.subName != null) widget.subName!].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                  ),
              ],
            ),
          ),
        ],
      ),
      body: [
        if (widget.options.length > 1) ...[
          const _Label('Choose a service'),
          for (final o in widget.options)
            _OptionRow(
              key: ValueKey('slot-option-${o.id}'),
              option: o,
              selected: o.id == option?.id,
              onTap: () => setState(() => _option = o),
            ),
          const SizedBox(height: 10),
        ],
        const _Label('Choose a time'),
        SlotPicker(pro: pro, value: _time, onChanged: (t) => setState(() => _time = t)),
      ],
      button: ElevatedButton(
        key: const ValueKey('slot-continue'),
        onPressed: option == null || _time == null
            ? null
            : () => continueSignedIn(
                context,
                ref,
                subtitle: pro != null
                    ? 'Enter your phone number to book ${pro.name}'
                    : 'Enter your phone number to continue your booking',
                then: () => Navigator.of(context).pop((option: option, time: _time!)),
              ),
        style: _buttonStyle,
        child: Text(
          option == null
              ? 'Choose a service'
              : _time == null
              ? 'Choose a time'
              : 'Continue · ${inr(option.price)}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

final _buttonStyle = ElevatedButton.styleFrom(
  backgroundColor: AppColors.primary,
  foregroundColor: Colors.white,
  padding: const EdgeInsets.symmetric(vertical: 15),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
  elevation: 0,
);

/// Rounded sheet with a grab handle, a scrolling body and a fixed button.
class _SheetFrame extends StatelessWidget {
  final Widget header;
  final List<Widget> body;
  final Widget button;

  const _SheetFrame({required this.header, required this.body, required this.button});

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.85;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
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
                margin: const EdgeInsets.only(top: 12, bottom: 12),
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: header),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: button,
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
    ),
  );
}

class _OptionRow extends StatelessWidget {
  final BookOption option;
  final bool selected;
  final VoidCallback onTap;

  const _OptionRow({super.key, required this.option, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.secondary : AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 18,
                color: selected ? AppColors.primary : AppColors.mutedForeground,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  option.duration.isEmpty ? option.title : '${option.title} · ${option.duration}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
              ),
              Text(
                inr(option.price),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Date strip (today + 6 days) and the day's time slots, grouped Morning /
/// Afternoon / Evening. With a professional, only their open slots (live,
/// `partner_open_slots`) can be picked; otherwise any slot an hour ahead.
class SlotPicker extends StatefulWidget {
  final Nurse? pro;
  final VisitTime? value;
  final ValueChanged<VisitTime> onChanged;

  /// Visit length used for the busy check.
  final int minutes;
  final String asapHint;

  const SlotPicker({
    super.key,
    this.pro,
    required this.value,
    required this.onChanged,
    this.minutes = 60,
    this.asapHint = 'Arrives in about 45–60 mins',
  });

  @override
  State<SlotPicker> createState() => _SlotPickerState();
}

class _SlotPickerState extends State<SlotPicker> {
  late DateTime _day = () {
    final at = widget.value?.at;
    final d = at ?? DateTime.now();
    return DateTime(d.year, d.month, d.day);
  }();

  /// Live open slots per day for the chosen professional (null = loading).
  final _open = <DateTime, Set<DateTime>?>{};
  bool? _freeNow;

  @override
  void initState() {
    super.initState();
    _load(_day);
    _loadFreeNow();
  }

  Future<void> _load(DateTime day) async {
    final pro = widget.pro;
    final client = supabaseOrNull;
    if (pro == null || pro.partnerId.isEmpty || client == null || _open.containsKey(day)) return;
    _open[day] = null;
    try {
      final from = DateTime(day.year, day.month, day.day, _firstHour);
      final to = DateTime(day.year, day.month, day.day, _lastHour);
      final rows = await client.rpc(
        'partner_open_slots',
        params: {
          'p_partner': pro.partnerId,
          'p_from': from.toUtc().toIso8601String(),
          'p_to': to.toUtc().toIso8601String(),
          'p_step': _stepMinutes,
          'p_minutes': widget.minutes,
        },
      );
      final set = <DateTime>{
        for (final r in (rows as List? ?? const [])) ?DateTime.tryParse('${r is Map ? r.values.first : r}')?.toLocal(),
      };
      if (mounted) setState(() => _open[day] = set);
    } catch (_) {
      // Offline / not reachable: fall back to the profile's own availability.
      if (mounted) setState(() => _open.remove(day));
    }
  }

  Future<void> _loadFreeNow() async {
    final pro = widget.pro;
    final client = supabaseOrNull;
    if (pro == null || pro.partnerId.isEmpty || client == null) return;
    try {
      final rows = await client.rpc(
        'partners_free_at',
        params: {
          'p_ids': [pro.partnerId],
          'p_at': DateTime.now().toUtc().toIso8601String(),
          'p_minutes': widget.minutes,
        },
      );
      final free = (rows as List? ?? const []).isNotEmpty;
      if (mounted) setState(() => _freeNow = free);
    } catch (_) {}
  }

  bool _today(DateTime d) {
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  bool get _asapOpen {
    final pro = widget.pro;
    if (pro == null) return true;
    return _freeNow ?? availableNow(pro);
  }

  bool _slotOpen(DateTime t) {
    final now = DateTime.now();
    final pro = widget.pro;
    if (pro == null) return t.isAfter(now.add(const Duration(minutes: 60)));
    final live = _open[DateTime(t.year, t.month, t.day)];
    if (live != null) return live.contains(t);
    if (!t.isAfter(now.add(const Duration(minutes: 30)))) return false;
    return availableAt(dutyOn: pro.available, isFreelance: pro.isFreelance, windows: pro.windows, at: t);
  }

  @override
  Widget build(BuildContext context) {
    final days = scheduleDays().take(7).toList();
    final loading = _open.containsKey(_day) && _open[_day] == null;
    final slots = daySlots(_day);
    final groups = [
      ('Morning', slots.where((t) => t.hour < 12).toList()),
      ('Afternoon', slots.where((t) => t.hour >= 12 && t.hour < 17).toList()),
      ('Evening', slots.where((t) => t.hour >= 17).toList()),
    ];
    final anyOpen = !loading && slots.any(_slotOpen);
    final v = widget.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final d in days)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _DayChip(
                    key: ValueKey('slot-day-${d.day}'),
                    day: d,
                    selected: d == _day,
                    onTap: () {
                      setState(() => _day = d);
                      _load(d);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_today(_day) && _asapOpen) ...[
          _SlotChip(
            key: const ValueKey('slot-asap'),
            label: '⚡ $asapSlotLabel',
            hint: widget.asapHint,
            selected: v?.asap == true,
            enabled: true,
            wide: true,
            onTap: () => widget.onChanged(const VisitTime.asap()),
          ),
          const SizedBox(height: 10),
        ],
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          )
        else if (!anyOpen)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              widget.pro != null
                  ? '${widget.pro!.name.split(' ').first} has no free slots on ${dayName(_day)}. Try another day.'
                  : 'No more slots on ${dayName(_day)}. Try another day.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
            ),
          )
        else
          for (final (name, list) in groups)
            if (list.any(_slotOpen)) ...[
              Text(
                name,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.mutedForeground),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in list)
                    _SlotChip(
                      key: ValueKey('slot-${t.hour}-${t.minute}'),
                      label: formatClock(t),
                      selected: v != null && !v.asap && v.at == t,
                      enabled: _slotOpen(t),
                      onTap: () => widget.onChanged(VisitTime.scheduled(t)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  final DateTime day;
  final bool selected;
  final VoidCallback onTap;

  const _DayChip({super.key, required this.day, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = dayName(day);
    final top = name == 'Today' || name == 'Tomorrow' ? name : name.split(' ').first;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        width: 72,
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              top,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.white : AppColors.ink,
              ),
            ),
            Text(
              '${day.day} ${formatDay(day).split(' ').last}',
              style: TextStyle(fontSize: 11, color: selected ? Colors.white : AppColors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  final String label;
  final String? hint;
  final bool selected;
  final bool enabled;
  final bool wide;
  final VoidCallback onTap;

  const _SlotChip({
    super.key,
    required this.label,
    this.hint,
    required this.selected,
    required this.enabled,
    this.wide = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? Colors.white
        : enabled
        ? AppColors.ink
        : AppColors.mutedForeground.withValues(alpha: 0.5);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        width: wide ? double.infinity : 84,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        alignment: wide ? Alignment.centerLeft : Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary
              : enabled
              ? AppColors.card
              : AppColors.muted,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: fg,
                decoration: enabled ? null : TextDecoration.lineThrough,
              ),
            ),
            if (hint != null)
              Text(hint!, style: TextStyle(fontSize: 11, color: selected ? Colors.white70 : AppColors.mutedForeground)),
          ],
        ),
      ),
    );
  }
}

/// Book [n] from their profile or a list card: pick the service (their own
/// rates, else what their kind does) and a slot in one sheet.
Future<void> bookProfessional(BuildContext context, WidgetRef ref, Nurse n) {
  final options = optionsFor(n);
  if (options.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text("${n.name} hasn't listed any services yet.")));
    return Future.value();
  }
  return startVisitBooking(context, ref, pro: n, options: options);
}
