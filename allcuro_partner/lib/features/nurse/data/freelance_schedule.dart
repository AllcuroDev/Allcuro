import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/provider_role.dart';
import '../../auth/presentation/auth_view_model.dart';

/// Freelance partners say when they can take visits as time windows
/// ("today 12:00 PM – 9:00 PM"), saved in `public.partner_availability`
/// (supabase/marketplace.sql). Families only see — and can only book — a
/// freelancer inside one of these windows. Full-time partners don't get this:
/// ALLCURO sets their roster. Same rules as the web portal.
///
/// Times are India time (Asia/Kolkata) whatever the phone's time zone: a
/// window's [AvailabilityWindow.start] / [AvailabilityWindow.end] hold the
/// IST wall-clock time in a UTC-flagged DateTime.

/// How far ahead dates can be opened.
const freelanceDaysAhead = 30;

/// Longest single window (the database allows up to 24 hours).
const maxWindow = Duration(hours: 24);

const _ist = Duration(hours: 5, minutes: 30);

/// Now as an India wall-clock time.
DateTime istNow() => DateTime.now().toUtc().add(_ist);

/// A database timestamp → India wall-clock time.
DateTime istFromDb(String iso) => DateTime.parse(iso).toUtc().add(_ist);

/// India wall-clock time → the instant to store (ISO, UTC).
String istToDb(DateTime ist) =>
    DateTime.utc(ist.year, ist.month, ist.day, ist.hour, ist.minute).subtract(_ist).toIso8601String();

/// A wall-clock date + minutes after midnight (may pass 24h for overnight).
DateTime istAt(DateTime date, int minutes) =>
    DateTime.utc(date.year, date.month, date.day).add(Duration(minutes: minutes));

class AvailabilityWindow {
  /// `partner_availability.id`; null until saved.
  final String? id;
  final DateTime start;
  final DateTime end;

  const AvailabilityWindow({this.id, required this.start, required this.end});

  factory AvailabilityWindow.fromRow(Map<String, dynamic> row) => AvailabilityWindow(
    id: '${row['id']}',
    start: istFromDb('${row['starts_at']}'),
    end: istFromDb('${row['ends_at']}'),
  );

  /// The calendar day the window starts on (yyyy-mm-dd).
  String get day => isoDate(start);

  bool covers(DateTime ist) => !start.isAfter(ist) && end.isAfter(ist);

  bool overlaps(AvailabilityWindow o) => start.isBefore(o.end) && o.start.isBefore(end);

  /// "12:00 PM – 9:00 PM", "10:00 PM – 6:00 AM (next day)".
  String get label {
    // Ending at midnight reads "– 12:00 AM", not "(next day)".
    final nextDay =
        isoDate(end) != isoDate(start) && !(end.hour == 0 && end.minute == 0 && end.difference(start) < maxWindow);
    return '${clock(start)} – ${clock(end)}${nextDay ? ' (next day)' : ''}';
  }
}

String isoDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 12-hour clock: "9:00 AM", "12:30 PM".
String clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// The next [freelanceDaysAhead] dates (India time), starting today.
List<DateTime> upcomingDates([DateTime? from]) {
  final now = from ?? istNow();
  final start = DateTime.utc(now.year, now.month, now.day);
  return [for (var i = 0; i < freelanceDaysAhead; i++) DateTime.utc(start.year, start.month, start.day + i)];
}

/// Why [w] can't be saved next to [others] (the window being edited excluded),
/// or null when it can.
String? validateWindow(AvailabilityWindow w, List<AvailabilityWindow> others, {DateTime? now}) {
  final n = now ?? istNow();
  if (!w.end.isAfter(w.start)) return 'The end time must be after the start time.';
  if (w.end.difference(w.start) > maxWindow) return 'A single time can be at most 24 hours.';
  if (!w.end.isAfter(n)) return 'That time is already over.';
  final last = DateTime.utc(n.year, n.month, n.day + freelanceDaysAhead);
  if (!w.start.isBefore(last)) return 'You can set times up to $freelanceDaysAhead days ahead.';
  for (final o in others) {
    if (o.id != null && o.id == w.id) continue;
    if (w.overlaps(o)) return 'This overlaps ${o.label} on ${shortDate(o.start)}. Edit that one instead.';
  }
  return null;
}

/// Windows that haven't ended, sorted by start.
List<AvailabilityWindow> upcoming(List<AvailabilityWindow> all, {DateTime? now}) {
  final n = now ?? istNow();
  return all.where((w) => w.end.isAfter(n)).toList()..sort((a, b) => a.start.compareTo(b.start));
}

/// Windows starting on [day] (yyyy-mm-dd), sorted.
List<AvailabilityWindow> windowsOn(List<AvailabilityWindow> all, String day) =>
    all.where((w) => w.day == day).toList()..sort((a, b) => a.start.compareTo(b.start));

/// For the home screen: "Now until 9:00 PM", "Today · 12:00 PM – 9:00 PM",
/// "Tue 16 Dec · 10:00 AM – 1:00 PM", or null when nothing is set.
String? nextAvailable(List<AvailabilityWindow> all, {DateTime? now}) {
  final n = now ?? istNow();
  final list = upcoming(all, now: n);
  if (list.isEmpty) return null;
  final first = list.first;
  if (first.covers(n)) return 'Now until ${clock(first.end)}';
  final when = isoDate(first.start) == isoDate(n) ? 'Today' : shortDate(first.start);
  return '$when · ${first.label}';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String weekdayShort(DateTime d) => _weekdays[d.weekday - 1];
String monthShort(DateTime d) => _months[d.month - 1];
String shortDate(DateTime d) => '${weekdayShort(d)} ${d.day} ${monthShort(d)}';

class AvailabilityException implements Exception {
  final String message;

  const AvailabilityException(this.message);

  @override
  String toString() => message;
}

final freelanceAvailabilityProvider = StateNotifierProvider<FreelanceAvailabilityNotifier, List<AvailabilityWindow>>((
  ref,
) {
  // A new sign-in or role starts fresh and re-loads from that role's row.
  final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
  return FreelanceAvailabilityNotifier(role);
});

/// The partner's city (`partners.city`) for the active role: families are
/// matched by city, so home nudges when it's blank. '' when unknown / unset.
final partnerCityProvider = FutureProvider.autoDispose<String>((ref) async {
  final role = ref.watch(authViewModelProvider.select((s) => s.valueOrNull?.role));
  if (role == null) return '';
  final row = await PartnerRemote.fetch(role);
  return '${row?['city'] ?? ''}'.trim();
});

class FreelanceAvailabilityNotifier extends StateNotifier<List<AvailabilityWindow>> {
  final ProviderRole? _role;
  String? _partnerId;

  FreelanceAvailabilityNotifier(this._role) : super(const []) {
    unawaited(load());
  }

  Future<String?> _ensurePartnerId() async {
    if (_partnerId != null) return _partnerId;
    final role = _role;
    if (role == null || !role.usesNurseShell) return null;
    final row = await PartnerRemote.fetch(role);
    _partnerId = row?['id'] as String?;
    return _partnerId;
  }

  Future<void> load() async {
    final client = supabaseOrNull;
    if (client == null) return;
    final id = await _ensurePartnerId();
    if (id == null || !mounted) return;
    try {
      final rows = await client
          .from('partner_availability')
          .select('id, starts_at, ends_at')
          .eq('partner_id', id)
          .gt('ends_at', DateTime.now().toUtc().toIso8601String())
          .order('starts_at');
      if (!mounted) return;
      state = [for (final r in (rows as List).cast<Map<String, dynamic>>()) AvailabilityWindow.fromRow(r)];
    } catch (e) {
      debugPrint('[availability] load failed: $e');
    }
  }

  /// Adds or (with an id) updates a window. Throws [AvailabilityException].
  Future<void> save(AvailabilityWindow w) async {
    final problem = validateWindow(w, state);
    if (problem != null) throw AvailabilityException(problem);
    final client = supabaseOrNull;
    if (client == null) throw const AvailabilityException('Saving needs a connection to ALLCURO.');
    final id = await _ensurePartnerId();
    if (id == null) throw const AvailabilityException('Finish your profile first.');
    final values = {'starts_at': istToDb(w.start), 'ends_at': istToDb(w.end)};
    try {
      final Map<String, dynamic> row;
      if (w.id == null) {
        row = await client
            .from('partner_availability')
            .insert({...values, 'partner_id': id})
            .select('id, starts_at, ends_at')
            .single();
      } else {
        row = await client
            .from('partner_availability')
            .update(values)
            .eq('id', w.id!)
            .select('id, starts_at, ends_at')
            .single();
      }
      final saved = AvailabilityWindow.fromRow(row);
      if (!mounted) return;
      state = upcoming([...state.where((x) => x.id != saved.id), saved]);
    } catch (e) {
      debugPrint('[availability] save failed: $e');
      throw const AvailabilityException('Could not save this time. Check your connection and try again.');
    }
  }

  Future<void> remove(AvailabilityWindow w) async {
    final client = supabaseOrNull;
    if (client == null || w.id == null) return;
    try {
      await client.from('partner_availability').delete().eq('id', w.id!);
      if (mounted) state = state.where((x) => x.id != w.id).toList();
    } catch (e) {
      debugPrint('[availability] delete failed: $e');
      throw const AvailabilityException('Could not remove this time. Check your connection and try again.');
    }
  }
}
