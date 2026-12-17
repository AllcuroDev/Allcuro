import 'package:allcuro_partner/features/nurse/data/models/nurse_visit_model.dart';
import 'package:allcuro_partner/features/nurse/presentation/requests/nurse_visit_execution_screen.dart';
import 'package:allcuro_partner/features/nurse/presentation/visits/assigned_visits_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _order({String status = 'assigned', Map<String, dynamic> extra = const {}}) => {
  'id': '7d1c0c1e-0000-4000-8000-000000000001',
  'code': 'ALC-NUR-48213',
  'type': 'visit',
  'visit_kind': 'nurse',
  'title': 'Home nursing visit',
  'slot': 'Today · Afternoon (02:00 PM – 08:00 PM)',
  'is_instant': false,
  'duration_minutes': 90,
  'patient': {'name': 'Meera Kapoor', 'age': '72', 'gender': 'Female', 'notes': 'Diabetic, post-op dressing'},
  'contact_name': 'Arjun Kapoor',
  'contact_phone': '+919812345678',
  'address': '12 MG Road',
  'locality': 'Indiranagar',
  'city': 'Bengaluru',
  'lat': 12.97,
  'lng': 77.64,
  'status': status,
  'partner_id': 'p1',
  'created_at': '2026-12-01T08:00:00Z',
  'assigned_at': '2026-12-01T08:05:00Z',
  'report': null,
  ...extra,
};

class _FakeVisits extends AssignedVisitsNotifier {
  final List<NurseVisit> visits;

  _FakeVisits(this.visits);

  @override
  Future<List<NurseVisit>> build() async => visits;
}

void main() {
  group('orders row → NurseVisit', () {
    test('maps patient, address, slot, duration and timestamps', () {
      final v = NurseVisit.tryFromOrder(_order())!;
      expect(v.code, 'ALC-NUR-48213');
      expect(v.status, VisitStatus.assigned);
      expect(v.patientName, 'Meera Kapoor');
      expect(v.patientAge, 72); // a string age still parses
      expect(v.patientSummary, '72 yrs · Female');
      expect(v.patientNotes, 'Diabetic, post-op dressing');
      expect(v.fullAddress, '12 MG Road, Indiranagar, Bengaluru');
      expect(v.hasCoordinates, isTrue);
      expect(v.durationMinutes, 90);
      expect(v.durationLabel, '1 hr 30 min');
      expect(v.assignedAt, DateTime.utc(2026, 12, 1, 8, 5));
      expect(v.report.missing, hasLength(6));
    });

    test('maps every partner-visible status and skips non-visits', () {
      expect(NurseVisit.tryFromOrder(_order(status: 'en_route'))!.status, VisitStatus.enRoute);
      expect(NurseVisit.tryFromOrder(_order(status: 'arrived'))!.status, VisitStatus.arrived);
      expect(NurseVisit.tryFromOrder(_order(status: 'in_progress'))!.status, VisitStatus.inProgress);
      expect(NurseVisit.tryFromOrder(_order(status: 'completed'))!.status, VisitStatus.completed);
      expect(NurseVisit.tryFromOrder(_order(status: 'awaiting_payment')), isNull);
      expect(NurseVisit.tryFromOrder(_order(extra: {'type': 'equipment'})), isNull);
      expect(NurseVisit.tryFromOrder(const {'status': 'assigned'}), isNull);
    });

    test('restores a saved report', () {
      final v = NurseVisit.tryFromOrder(
        _order(
          status: 'in_progress',
          extra: {
            'report': {
              'vitals': {
                'arrival': {'bloodPressure': '130/85', 'pulse': '76'},
              },
              'services': ['Wound care & dressing'],
              'conditions': <String>[],
              'notes': 'Dressing changed',
              'partnerSignature': 'Priya',
              'partnerSignedAt': 1764576000000,
              'patientSignature': '',
              'patientSignedAt': null,
              'updatedAt': 1764576000000,
            },
          },
        ),
      )!;
      expect(v.report.reading(VitalInterval.arrival)[VitalField.bloodPressure], '130/85');
      expect(v.report.services, {'Wound care & dressing'});
      expect(v.report.notes, 'Dressing changed');
      expect(v.report.partnerSignedAt, DateTime.fromMillisecondsSinceEpoch(1764576000000));
    });

    test('sorts active, then trip progress, then finished', () {
      NurseVisit v(String id, String status) =>
          NurseVisit.tryFromOrder(_order(status: status, extra: {'id': id}))!;
      final sorted = sortVisits([v('a', 'completed'), v('b', 'assigned'), v('c', 'in_progress'), v('d', 'en_route')]);
      expect(sorted.map((e) => e.id), ['c', 'd', 'b', 'a']);
      expect(currentVisitOf(sorted)?.id, 'c');
      expect(currentVisitOf([v('a', 'completed')]), isNull);
    });
  });

  group('early completion', () {
    final start = DateTime.utc(2026, 12, 1, 10);
    VisitReport completeReport() {
      VitalReading core() => const VitalReading()
          .withValue(VitalField.bloodPressure, '120/80')
          .withValue(VitalField.pulse, '72')
          .withValue(VitalField.spo2, '98')
          .withValue(VitalField.temperature, '98.6');
      return const VisitReport()
          .withReading(VitalInterval.arrival, core())
          .withReading(VitalInterval.departure, core())
          .copyWith(services: {servicesRendered.first}, conditions: {patientConditions.first.label})
          .signedByPartner('Priya Nair')
          .signedByPatient('Ravi Kumar');
    }

    final visit = NurseVisit.tryFromOrder(
      _order(
        status: 'in_progress',
        extra: {
          'started_at': start.toIso8601String(),
          'ends_at': start.add(const Duration(minutes: 90)).toIso8601String(),
        },
      ),
    )!.copyWith(report: completeReport());

    test('before ends_at needs a reason of at least 10 characters', () {
      final now = start.add(const Duration(minutes: 30));
      expect(visit.isEarlyAt(now), isTrue);
      expect(visit.completionBlocker(now), isNotNull);
      expect(visit.completionBlocker(now, earlyReason: '  too short '), isNotNull);
      expect(visit.completionBlocker(now, earlyReason: 'Patient admitted to hospital'), isNull);
    });

    test('after ends_at no reason is needed', () {
      final now = start.add(const Duration(minutes: 91));
      expect(visit.isEarlyAt(now), isFalse);
      expect(visit.completionBlocker(now), isNull);
    });

    test('an incomplete report or a visit not started always blocks', () {
      final late = start.add(const Duration(hours: 3));
      expect(visit.copyWith(report: const VisitReport()).completionBlocker(late), isNotNull);
      expect(visit.copyWith(status: VisitStatus.arrived).completionBlocker(late), isNotNull);
    });
  });

  testWidgets('an in-progress visit shows the countdown, patient and report', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final now = DateTime.now().toUtc();
    final visit = NurseVisit.tryFromOrder(
      _order(
        status: 'in_progress',
        extra: {
          'started_at': now.subtract(const Duration(minutes: 10)).toIso8601String(),
          'ends_at': now.add(const Duration(minutes: 80)).toIso8601String(),
        },
      ),
    )!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [assignedVisitsProvider.overrideWith(() => _FakeVisits([visit]))],
        child: MaterialApp(home: NurseVisitExecutionScreen(visitId: visit.id, onBack: () {})),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('ALC-NUR-48213'), findsOneWidget);
    expect(find.text('Meera Kapoor'), findsWidgets);
    // The family's number is never shown: the partner calls the ALLCURO care desk.
    expect(find.byTooltip('Call ALLCURO care desk'), findsOneWidget);
    expect(find.textContaining('9812345678'), findsNothing);
    expect(find.text('Time left in the booked visit'), findsOneWidget);
    expect(find.textContaining('Vital Signs & Visit Report'), findsOneWidget);
    // Trip & live location is folded away once the visit has started.
    expect(find.byKey(const ValueKey('trip-toggle')), findsOneWidget);
    expect(find.text('Show map'), findsOneWidget);

    // The report is a stepper: it opens on the vitals, and the last step completes.
    expect(find.text('Vital Signs Monitoring Log'), findsOneWidget);
    expect(find.text('Patient condition & assessment'), findsNothing);
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report-step-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Vital Signs Monitoring Log'), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('complete-visit')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Finish Early & Submit Report'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // dispose the screen (stops its clock)
  });
}
