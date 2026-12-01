import 'package:flutter_test/flutter_test.dart';

import 'package:allcuro_partner/features/nurse/data/freelance_schedule.dart';

void main() {
  final today = DateTime(2026, 12, 1);

  test('saved availability drops past dates and unknown slots, keeps slot order', () {
    final parsed = parseAvailability({
      '2026-11-30': ['morning'], // yesterday
      '2026-12-02': ['evening', 'morning', 'lunch'],
      '2026-12-03': <String>[],
      'not-a-date': ['night'],
    }, today: today);
    expect(parsed, {
      '2026-12-02': ['morning', 'evening'],
    });
  });

  test('next available reads as today / a short date, whole day when every slot is open', () {
    expect(nextAvailable({}, today: today), isNull);
    expect(nextAvailable({'2026-12-01': ['morning', 'evening']}, today: today), 'Today · Morning, Evening');
    expect(
      nextAvailable({'2026-12-05': ['morning', 'afternoon', 'evening', 'night'], '2026-12-09': ['night']}, today: today),
      'Sat 5 Dec · Whole day',
    );
  });

  test('freelancers can open the next 30 days, starting today', () {
    final dates = upcomingDates(DateTime(2026, 12, 30, 18));
    expect(dates.length, freelanceDaysAhead);
    expect(isoDate(dates.first), '2026-12-30');
    expect(isoDate(dates[2]), '2027-01-01');
  });
}
