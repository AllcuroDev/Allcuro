import 'package:allcuro/features/location/presentation/location_sheet.dart';
import 'package:allcuro/features/partners/data/nearby.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 14, 10);
  final today = AvailabilityWindow(start: DateTime(2026, 12, 14, 12), end: DateTime(2026, 12, 14, 21));

  test('city keys match the database aliases', () {
    expect(cityKeyLocal('Bangalore Urban'), 'bengaluru');
    expect(cityKeyLocal('New Delhi'), 'delhi');
    expect(cityOfProfile('Indiranagar, Bengaluru'), 'Bengaluru');
  });

  test('freelancers are bookable only inside a window', () {
    bool at(DateTime t) => availableAt(dutyOn: true, isFreelance: true, windows: [today], at: t);
    expect(at(DateTime(2026, 12, 14, 11)), isFalse);
    expect(at(DateTime(2026, 12, 14, 14)), isTrue);
    expect(availableAt(dutyOn: true, isFreelance: false, windows: const [], at: now), isTrue);
    expect(availableAt(dutyOn: false, isFreelance: false, windows: const [], at: now), isFalse);
  });

  test('slot labels become times, never in the past', () {
    expect(slotTime('⚡ Within 45 mins (Immediate)', now: now), now);
    expect(slotTime('Today 2:30 PM', now: now), DateTime(2026, 12, 14, 14, 30));
    expect(slotTime('Tomorrow 9:00 AM', now: now), DateTime(2026, 12, 15, 9));
    expect(slotTime('Today 8:00 AM', now: now), now);
  });

  test('as soon as possible and ISO times become slotAt', () {
    expect(slotTime(asapSlotLabel, now: now), now);
    expect(slotTime(DateTime(2026, 12, 15, 16, 30).toUtc().toIso8601String(), now: now), DateTime(2026, 12, 15, 16, 30));
  });

  test('schedule labels and days', () {
    expect(scheduleLabel(DateTime(2026, 12, 14, 16, 30), now: now), 'Today, 4:30 PM');
    expect(scheduleLabel(DateTime(2026, 12, 15, 9), now: now), 'Tomorrow, 9:00 AM');
    expect(scheduleLabel(DateTime(2026, 12, 17, 9), now: now), 'Thu 17 Dec, 9:00 AM');
    final days = scheduleDays(now: now);
    expect(days.length, 8);
    expect(days.first, DateTime(2026, 12, 14));
    expect(days.last, DateTime(2026, 12, 21));
    expect(const VisitTime.asap().label(now: now), 'As soon as possible');
  });

  test('freelancer hours for a day', () {
    expect(dayAvailabilityLabel([today], DateTime(2026, 12, 14), now: now), 'Available today 12:00 PM – 9:00 PM');
    expect(dayAvailabilityLabel([today], DateTime(2026, 12, 15), now: now), 'Not available tomorrow');
  });

  test('nothing is chosen → choose a time; times are checked', () {
    expect(visitTimeProblem(null, now: now), 'Choose a time');
    expect(visitTimeProblem(const VisitTime.scheduled(null), now: now), 'Choose a time');
    expect(visitTimeProblem(const VisitTime.asap(), now: now), isNull);
    expect(visitTimeProblem(VisitTime.scheduled(DateTime(2026, 12, 14, 9)), now: now), isNotNull); // past
    expect(visitTimeProblem(VisitTime.scheduled(DateTime(2026, 12, 22, 9)), now: now), isNotNull); // > 7 days
    expect(visitTimeProblem(VisitTime.scheduled(DateTime(2026, 12, 21, 23)), now: now), isNull);

    String? freelancer(VisitTime t) =>
        visitTimeProblem(t, partner: true, isFreelance: true, windows: [today], name: 'Asha', now: now);
    // 10:00 now, window 12:00–21:00: not free right now, but 2:00 PM is fine.
    expect(freelancer(const VisitTime.asap()), contains("isn't free right now"));
    expect(freelancer(VisitTime.scheduled(DateTime(2026, 12, 14, 14))), isNull);
    expect(
      freelancer(VisitTime.scheduled(DateTime(2026, 12, 14, 22))),
      "Asha isn't available at 10:00 PM. Available today 12:00 PM – 9:00 PM.",
    );
  });

  test('house, city and pincode are required; street and locality optional', () {
    expect(addressFormProblem(houseNo: 'Flat 1', street: 'MG Rd', locality: 'Indiranagar', city: 'Bengaluru', pincode: '560038'), isNull);
    expect(addressFormProblem(houseNo: 'Flat 1', city: 'Bengaluru', pincode: '560038'), isNull);
    expect(addressFormProblem(houseNo: '', city: 'Bengaluru', pincode: '560038'), isNotNull);
    expect(addressFormProblem(houseNo: 'Flat 1', street: 'MG Rd', locality: 'Indiranagar', city: '', pincode: '560038'), isNotNull);
    expect(addressFormProblem(houseNo: 'Flat 1', street: 'MG Rd', locality: 'Indiranagar', city: 'Bengaluru', pincode: '5600'), isNotNull);
    expect(addressFormProblem(houseNo: 'Flat 1', city: 'Bengaluru', pincode: '060038'), isNotNull);
  });
}
