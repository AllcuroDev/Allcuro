import 'package:allcuro_partner/features/nurse/data/models/visit_report.dart';
import 'package:flutter_test/flutter_test.dart';

VitalReading _core({String bp = '120/80', String pulse = '72', String spo2 = '98', String temp = '98.6'}) =>
    const VitalReading()
        .withValue(VitalField.bloodPressure, bp)
        .withValue(VitalField.pulse, pulse)
        .withValue(VitalField.spo2, spo2)
        .withValue(VitalField.temperature, temp);

void main() {
  group('vitalError', () {
    test('accepts plausible readings and empty values', () {
      expect(vitalError(VitalField.bloodPressure, '120/80'), isNull);
      expect(vitalError(VitalField.pulse, ''), isNull);
      expect(vitalError(VitalField.temperature, '37.2', tempUnit: 'C'), isNull);
      expect(vitalError(VitalField.pain, '0'), isNull);
    });

    test('rejects malformed or implausible readings', () {
      expect(vitalError(VitalField.bloodPressure, '120'), isNotNull);
      expect(vitalError(VitalField.bloodPressure, '80/120'), isNotNull);
      expect(vitalError(VitalField.pulse, '300'), isNotNull);
      expect(vitalError(VitalField.spo2, '101'), isNotNull);
      expect(vitalError(VitalField.temperature, '37.2'), isNotNull); // °F by default
      expect(vitalError(VitalField.pain, '11'), isNotNull);
    });
  });

  test('a report needs arrival + departure vitals, a service, a condition and both names', () {
    var report = const VisitReport();
    expect(report.isComplete, isFalse);
    expect(report.missing, hasLength(6)); // mid-visit is optional

    report = report
        .withReading(VitalInterval.arrival, _core())
        .withReading(VitalInterval.departure, _core(bp: '118/78'))
        .copyWith(services: {servicesRendered.first}, conditions: {patientConditions.first.label})
        .signedByPartner('Priya Nair')
        .signedByPatient('Ravi Kumar');
    expect(report.missing, isEmpty);
    expect(report.partnerSignedAt, isNotNull);

    // An implausible optional mid-visit reading still blocks completion.
    final badMid = report.withReading(VitalInterval.mid, const VitalReading().withValue(VitalField.pulse, '5'));
    expect(badMid.missing, ['Fix the mid-visit readings']);
  });

  test('formats readings for the read-only report', () {
    final r = _core().copyWith(pulseRhythm: 'Irregular', tempUnit: 'F');
    expect(r.formatted(VitalField.pulse), '72 • Irregular');
    expect(r.formatted(VitalField.temperature), '98.6 °F');
    expect(r.formatted(VitalField.bloodSugar), '—');
  });

  group('JSON (same shape as the web VisitReport)', () {
    test('uses the web keys, epoch-ms timestamps and every vital field', () {
      final report = const VisitReport()
          .withReading(VitalInterval.arrival, _core().copyWith(tempUnit: 'C'))
          .copyWith(services: {servicesRendered.first}, conditions: {patientConditions.first.label}, notes: 'ok')
          .signedByPartner('Priya Nair')
          .copyWith(updatedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000));
      final json = report.toJson();
      expect(json.keys.toSet(), {
        'vitals',
        'services',
        'conditions',
        'notes',
        'partnerSignature',
        'partnerSignedAt',
        'patientSignature',
        'patientSignedAt',
        'updatedAt',
      });
      final vitals = json['vitals'] as Map<String, dynamic>;
      expect(vitals.keys.toSet(), {'arrival', 'mid', 'departure'});
      expect((vitals['mid'] as Map).keys.toSet(), {
        'bloodPressure',
        'pulse',
        'pulseRhythm',
        'spo2',
        'bloodSugar',
        'sugarContext',
        'respiratoryRate',
        'temperature',
        'tempUnit',
        'pain',
      });
      expect(vitals['arrival']['bloodPressure'], '120/80');
      expect(vitals['arrival']['tempUnit'], 'C');
      expect(vitals['mid']['pulse'], '');
      expect(json['services'], [servicesRendered.first]);
      expect(json['partnerSignedAt'], isA<int>());
      expect(json['patientSignedAt'], isNull);
      expect(json['updatedAt'], 1700000000000);
    });

    test('round-trips and tolerates a missing / partial report', () {
      final report = const VisitReport()
          .withReading(VitalInterval.departure, _core(bp: '118/78'))
          .copyWith(conditions: {patientConditions.last.label})
          .signedByPatient('Ravi Kumar');
      final back = VisitReport.fromJson(report.toJson());
      expect(back.reading(VitalInterval.departure)[VitalField.bloodPressure], '118/78');
      expect(back.conditions, {patientConditions.last.label});
      expect(back.patientSignature, 'Ravi Kumar');
      expect(back.patientSignedAt?.millisecondsSinceEpoch, report.patientSignedAt?.millisecondsSinceEpoch);

      expect(VisitReport.fromJson(null).missing, hasLength(6));
      final partial = VisitReport.fromJson({
        'vitals': {
          'arrival': {'pulse': '80', 'pulseRhythm': 'Irregular', 'tempUnit': 'X'},
        },
        'services': ['IV / injection / blood sample', 3],
      });
      expect(partial.reading(VitalInterval.arrival)[VitalField.pulse], '80');
      expect(partial.reading(VitalInterval.arrival).pulseRhythm, 'Irregular');
      expect(partial.reading(VitalInterval.arrival).tempUnit, 'F');
      expect(partial.services, {'IV / injection / blood sample'});
    });
  });
}
