import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_config.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../location/data/models/user_address.dart';
import '../../location/presentation/location_view_model.dart';

// Customers only see partners in their own city, and freelancers only when
// they are available. Same rules as supabase/marketplace.sql (city_key(),
// partner_available_at()) and the payments function, which refuses a booking
// of a partner from another city or outside their hours.

/// Mirror of `public.city_key()` — used when the database can't be asked
/// (offline / no Supabase). The database answer wins when available.
String cityKeyLocal(String? city) {
  var k = (city ?? '').split(',').first.toLowerCase();
  k = k.replaceAll(RegExp(r'\b(urban|rural|district|city|metropolitan|region|nct of|nct)\b'), '');
  k = k.replaceAll(RegExp(r'[^a-z]'), '');
  const aliases = {
    'bangalore': 'bengaluru',
    'gurgaon': 'gurugram',
    'newdelhi': 'delhi',
    'delhincr': 'delhi',
    'bombay': 'mumbai',
    'calcutta': 'kolkata',
    'madras': 'chennai',
    'poona': 'pune',
    'mysore': 'mysuru',
    'trivandrum': 'thiruvananthapuram',
    'cochin': 'kochi',
    'ernakulam': 'kochi',
    'baroda': 'vadodara',
    'gauhati': 'guwahati',
    'secunderabad': 'hyderabad',
    'navimumbai': 'mumbai',
    'thane': 'mumbai',
  };
  return aliases[k] ?? k;
}

/// The city of an address: its own city field, else the last part of the
/// locality ("Kengeri, Bengaluru" → "Bengaluru").
String cityOfAddress(UserAddress a) {
  if (a.city.trim().isNotEmpty) return a.city.trim();
  if (a.id == 'unset') return '';
  final parts = a.locality.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty && !RegExp(r'\d').hasMatch(s));
  return parts.isEmpty ? '' : parts.last;
}

/// "Indiranagar, Bengaluru" → "Bengaluru"; "Pune" → "Pune".
String cityOfProfile(String value) {
  final parts = value.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  return parts.isEmpty ? '' : parts.last;
}

/// The customer's city: the selected booking address, else a saved address,
/// else the city from their profile, else the phone's location (the GPS
/// "address" carries the reverse-geocoded city). '' when unknown → ask.
final customerCityProvider = Provider<String>((ref) {
  final loc = ref.watch(locationViewModelProvider);
  final current = cityOfAddress(loc.currentAddress);
  if (current.isNotEmpty) return current;
  for (final a in loc.savedAddresses.where((a) => a.id != 'gps')) {
    final c = cityOfAddress(a);
    if (c.isNotEmpty) return c;
  }
  // The profile stores "Area, City" (e.g. "Indiranagar, Bengaluru").
  final profileCity = cityOfProfile(ref.watch(authViewModelProvider.select((s) => s.userProfile['city'] ?? '')));
  if (profileCity.isNotEmpty) return profileCity;
  for (final a in loc.savedAddresses.where((a) => a.id == 'gps')) {
    final c = cityOfAddress(a);
    if (c.isNotEmpty) return c;
  }
  return '';
});

/// `city_key()` of [customerCityProvider]; '' when the city is unknown.
final customerCityKeyProvider = FutureProvider<String>((ref) async {
  final city = ref.watch(customerCityProvider);
  return cityKeyFor(city);
});

/// The database's key for [city] (falls back to [cityKeyLocal]).
Future<String> cityKeyFor(String city) async {
  if (city.trim().isEmpty) return '';
  final client = supabaseOrNull;
  if (client != null) {
    try {
      final key = await client.rpc<dynamic>('city_key', params: {'p_city': city});
      if (key is String) return key;
    } catch (e) {
      debugPrint('city_key: $e');
    }
  }
  return cityKeyLocal(city);
}

/// One `partner_availability_public` row: a freelancer is free in [start, end).
@immutable
class AvailabilityWindow {
  final DateTime start;
  final DateTime end;

  const AvailabilityWindow({required this.start, required this.end});

  factory AvailabilityWindow.fromJson(Map<String, dynamic> j) => AvailabilityWindow(
        start: DateTime.parse('${j['starts_at'] ?? j['start']}').toLocal(),
        end: DateTime.parse('${j['ends_at'] ?? j['end']}').toLocal(),
      );

  Map<String, dynamic> toJson() => {'start': start.toIso8601String(), 'end': end.toIso8601String()};

  bool covers(DateTime at) => !start.isAfter(at) && end.isAfter(at);

  @override
  bool operator ==(Object other) => other is AvailabilityWindow && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Can a partner take a visit at [at]? Duty switch on; freelancers also need
/// a window covering [at]. (= `public.partner_available_at`.)
bool availableAt({
  required bool dutyOn,
  required bool isFreelance,
  required List<AvailabilityWindow> windows,
  required DateTime at,
}) {
  if (!dutyOn) return false;
  if (!isFreelance) return true;
  return windows.any((w) => w.covers(at));
}

/// Worth listing at all: bookable now, or (freelancers) has an upcoming window.
bool bookableSoon({
  required bool dutyOn,
  required bool isFreelance,
  required List<AvailabilityWindow> windows,
  DateTime? now,
}) {
  if (!dutyOn) return false;
  if (!isFreelance) return true;
  final t = now ?? DateTime.now();
  return windows.any((w) => w.end.isAfter(t));
}

/// "Available now · till 9:00 PM", "Available today 12:00 PM – 9:00 PM",
/// "Next: Tue 15 Dec, 10:00 AM" — '' for full-time partners.
String availabilityLabel(List<AvailabilityWindow> windows, {DateTime? now}) {
  final t = now ?? DateTime.now();
  final upcoming = windows.where((w) => w.end.isAfter(t)).toList()..sort((a, b) => a.start.compareTo(b.start));
  if (upcoming.isEmpty) return 'No upcoming availability';
  final w = upcoming.first;
  if (w.covers(t)) return 'Available now · till ${formatClock(w.end)}';
  final sameDay = w.start.year == t.year && w.start.month == t.month && w.start.day == t.day;
  if (sameDay) return 'Available today ${formatClock(w.start)} – ${formatClock(w.end)}';
  return 'Next: ${formatDay(w.start)}, ${formatClock(w.start)} – ${formatClock(w.end)}';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatClock(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String formatDay(DateTime d) => '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// When an arrival-time label means: "⚡ …" / "Instant" → now; otherwise the
/// first clock time in it, today or tomorrow ("Today 2:30 PM",
/// "Tomorrow · Morning (08:00 AM – 02:00 PM)"). Never earlier than now.
/// Sent to the payments function as `slotAt`.
DateTime slotTime(String label, {DateTime? now}) {
  final t = now ?? DateTime.now();
  final l = label.toLowerCase();
  if (label.startsWith('⚡') || l.contains('instant') || l.contains('immediate')) return t;
  final m = RegExp(r'(\d{1,2}):(\d{2})\s*(am|pm)').firstMatch(l);
  if (m == null) return t;
  var h = int.parse(m.group(1)!) % 12;
  if (m.group(3) == 'pm') h += 12;
  final day = l.contains('tomorrow') ? t.add(const Duration(days: 1)) : t;
  final at = DateTime(day.year, day.month, day.day, h, int.parse(m.group(2)!));
  return at.isBefore(t) ? t : at;
}

/// "Dec 2026".
String formatMonth(DateTime d) => '${_months[d.month - 1]} ${d.year}';

/// Upcoming windows, soonest first (at most [max]).
List<AvailabilityWindow> upcomingWindows(List<AvailabilityWindow> windows, {DateTime? now, int max = 5}) {
  final t = now ?? DateTime.now();
  final list = windows.where((w) => w.end.isAfter(t)).toList()..sort((a, b) => a.start.compareTo(b.start));
  return list.take(max).toList();
}
