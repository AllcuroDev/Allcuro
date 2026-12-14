import 'package:flutter_test/flutter_test.dart';

import 'package:allcuro_partner/features/nurse/data/freelance_schedule.dart';

void main() {
  // IST wall-clock times live in UTC-flagged DateTimes.
  final now = DateTime.utc(2026, 12, 14, 10); // Mon 14 Dec, 10:00 AM IST
  AvailabilityWindow w(DateTime s, DateTime e, {String? id}) => AvailabilityWindow(id: id, start: s, end: e);

  test('India time round-trips to the database instant', () {
    expect(istToDb(DateTime.utc(2026, 12, 14, 12)), '2026-12-14T06:30:00.000Z');
    expect(istFromDb('2026-12-14T06:30:00+00:00'), DateTime.utc(2026, 12, 14, 12));
    expect(istFromDb('2026-12-14T20:00:00Z'), DateTime.utc(2026, 12, 15, 1, 30));
    expect(istAt(DateTime.utc(2026, 12, 14), 22 * 60 + 24 * 60 - 18 * 60), DateTime.utc(2026, 12, 15, 4));
  });

  test('labels: 12-hour clock, overnight marked, midnight end is not next day', () {
    expect(w(DateTime.utc(2026, 12, 14, 12), DateTime.utc(2026, 12, 14, 21)).label, '12:00 PM – 9:00 PM');
    expect(w(DateTime.utc(2026, 12, 14, 22), DateTime.utc(2026, 12, 15, 6)).label, '10:00 PM – 6:00 AM (next day)');
    expect(w(DateTime.utc(2026, 12, 14, 18), DateTime.utc(2026, 12, 15)).label, '6:00 PM – 12:00 AM');
    expect(w(DateTime.utc(2026, 12, 14, 9), DateTime.utc(2026, 12, 15, 9)).label, '9:00 AM – 9:00 AM (next day)');
  });

  test('validation rejects bad, too long, past, too far and overlapping windows', () {
    final ok = w(DateTime.utc(2026, 12, 14, 12), DateTime.utc(2026, 12, 14, 21));
    expect(validateWindow(ok, const [], now: now), isNull);
    expect(
      validateWindow(w(DateTime.utc(2026, 12, 14, 21), DateTime.utc(2026, 12, 14, 12)), const [], now: now),
      contains('after the start'),
    );
    expect(
      validateWindow(w(DateTime.utc(2026, 12, 14, 12), DateTime.utc(2026, 12, 15, 13)), const [], now: now),
      contains('24 hours'),
    );
    expect(
      validateWindow(w(DateTime.utc(2026, 12, 14, 6), DateTime.utc(2026, 12, 14, 9)), const [], now: now),
      contains('already over'),
    );
    // Started earlier today but still running: fine.
    expect(validateWindow(w(DateTime.utc(2026, 12, 14, 8), DateTime.utc(2026, 12, 14, 11)), const [], now: now), isNull);
    expect(
      validateWindow(w(DateTime.utc(2027, 1, 13, 9), DateTime.utc(2027, 1, 13, 12)), const [], now: now),
      contains('30 days'),
    );
    expect(validateWindow(w(DateTime.utc(2027, 1, 12, 9), DateTime.utc(2027, 1, 12, 12)), const [], now: now), isNull);

    final saved = w(DateTime.utc(2026, 12, 14, 18), DateTime.utc(2026, 12, 14, 23), id: 'a');
    expect(validateWindow(ok, [saved], now: now), contains('overlaps 6:00 PM – 11:00 PM on Mon 14 Dec'));
    // Editing the same window doesn't clash with itself; back-to-back is fine.
    expect(validateWindow(w(saved.start, saved.end.add(const Duration(hours: 1)), id: 'a'), [saved], now: now), isNull);
    expect(validateWindow(w(DateTime.utc(2026, 12, 14, 12), saved.start), [saved], now: now), isNull);
  });

  test('next available: now / today / a short date / nothing', () {
    expect(nextAvailable(const [], now: now), isNull);
    final past = w(DateTime.utc(2026, 12, 14, 6), DateTime.utc(2026, 12, 14, 8));
    final current = w(DateTime.utc(2026, 12, 14, 9), DateTime.utc(2026, 12, 14, 13));
    final later = w(DateTime.utc(2026, 12, 14, 12 + 6), DateTime.utc(2026, 12, 14, 21));
    final tomorrow = w(DateTime.utc(2026, 12, 15, 10), DateTime.utc(2026, 12, 15, 13));
    expect(nextAvailable([past], now: now), isNull);
    expect(nextAvailable([tomorrow, current, past], now: now), 'Now until 1:00 PM');
    expect(nextAvailable([tomorrow, later], now: now), 'Today · 6:00 PM – 9:00 PM');
    expect(nextAvailable([tomorrow], now: now), 'Tue 15 Dec · 10:00 AM – 1:00 PM');
    expect(windowsOn([tomorrow, later, current], '2026-12-14'), [current, later]);
  });

  test('freelancers can open the next 30 days, starting today', () {
    final dates = upcomingDates(DateTime.utc(2026, 12, 30, 18));
    expect(dates, hasLength(30));
    expect(isoDate(dates.first), '2026-12-30');
    expect(isoDate(dates[2]), '2027-01-01');
    expect(isoDate(dates.last), '2027-01-28');
  });
}
