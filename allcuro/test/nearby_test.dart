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

  test('the visit address needs every part', () {
    expect(addressFormProblem(houseNo: 'Flat 1', street: 'MG Rd', locality: 'Indiranagar', city: 'Bengaluru', pincode: '560038'), isNull);
    expect(addressFormProblem(houseNo: 'Flat 1', street: 'MG Rd', locality: 'Indiranagar', city: '', pincode: '560038'), isNotNull);
    expect(addressFormProblem(houseNo: 'Flat 1', street: 'MG Rd', locality: 'Indiranagar', city: 'Bengaluru', pincode: '5600'), isNotNull);
  });
}
