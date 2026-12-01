import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/provider_role.dart';
import '../../auth/presentation/auth_view_model.dart';

/// Freelance partners pick the dates and times they can take visits. Saved on
/// their partners row (`details.availability`: yyyy-mm-dd → slot keys) so the
/// admin sees it when assigning. Full-time partners don't get this — ALLCURO
/// sets their roster. Same keys as the web portal (`nurse/freelanceSchedule.ts`).
class TimeSlot {
  final String key;
  final String label;
  final String time;

  const TimeSlot(this.key, this.label, this.time);
}

const timeSlots = <TimeSlot>[
  TimeSlot('morning', 'Morning', '8 AM – 12 PM'),
  TimeSlot('afternoon', 'Afternoon', '12 – 4 PM'),
  TimeSlot('evening', 'Evening', '4 – 8 PM'),
  TimeSlot('night', 'Night', '8 PM – 8 AM'),
];

/// How far ahead dates can be opened.
const freelanceDaysAhead = 30;

String isoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The next [freelanceDaysAhead] dates, starting today.
List<DateTime> upcomingDates([DateTime? from]) {
  final now = from ?? DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  return [for (var i = 0; i < freelanceDaysAhead; i++) DateTime(start.year, start.month, start.day + i)];
}

/// Saved availability without past dates or unknown slots, slots in display order.
Map<String, List<String>> parseAvailability(Object? raw, {DateTime? today}) {
  if (raw is! Map) return {};
  final todayIso = isoDate(today ?? DateTime.now());
  final keys = timeSlots.map((t) => t.key).toList();
  final out = <String, List<String>>{};
  for (final entry in raw.entries) {
    final date = '${entry.key}';
    final slots = entry.value;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) || date.compareTo(todayIso) < 0 || slots is! List) continue;
    final valid = keys.where(slots.contains).toList();
    if (valid.isNotEmpty) out[date] = valid;
  }
  return out;
}

/// "Today · Morning, Evening" / "Fri 5 Dec · Whole day" for the first open date, or null.
String? nextAvailable(Map<String, List<String>> a, {DateTime? today}) {
  if (a.isEmpty) return null;
  final first = (a.keys.toList()..sort()).first;
  final slots = a[first]!;
  final label = first == isoDate(today ?? DateTime.now()) ? 'Today' : shortDate(DateTime.parse(first));
  final what = slots.length == timeSlots.length
      ? 'Whole day'
      : slots.map((k) => timeSlots.firstWhere((t) => t.key == k).label).join(', ');
  return '$label · $what';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String weekdayShort(DateTime d) => _weekdays[d.weekday - 1];
String monthShort(DateTime d) => _months[d.month - 1];
String shortDate(DateTime d) => '${weekdayShort(d)} ${d.day} ${monthShort(d)}';

final freelanceAvailabilityProvider =
    StateNotifierProvider<FreelanceAvailabilityNotifier, Map<String, List<String>>>((ref) {
  // A new sign-in or role starts fresh and re-loads from that role's row.
  final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
  return FreelanceAvailabilityNotifier(role);
});

class FreelanceAvailabilityNotifier extends StateNotifier<Map<String, List<String>>> {
  final ProviderRole? _role;

  FreelanceAvailabilityNotifier(this._role) : super(const {}) {
    unawaited(_load());
  }

  Future<void> _load() async {
    final role = _role;
    if (role == null || !role.usesNurseShell) return;
    final row = await PartnerRemote.fetch(role);
    if (!mounted || row == null) return;
    final details = row['details'];
    state = parseAvailability(details is Map ? details['availability'] : null);
  }

  /// Sets the slots for one date (empty clears it) and saves the whole map.
  void setDay(DateTime date, List<String> slots) {
    final next = Map<String, List<String>>.of(state);
    final key = isoDate(date);
    final ordered = timeSlots.map((t) => t.key).where(slots.contains).toList();
    if (ordered.isEmpty) {
      next.remove(key);
    } else {
      next[key] = ordered;
    }
    final todayIso = isoDate(DateTime.now());
    next.removeWhere((d, _) => d.compareTo(todayIso) < 0);
    state = next;
    final role = _role;
    if (role != null) {
      unawaited(
        PartnerRemote.saveQuietly(
          role,
          details: {'availability': next, 'availabilityUpdatedAt': DateTime.now().toUtc().toIso8601String()},
        ),
      );
    }
  }
}
