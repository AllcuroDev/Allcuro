import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:allcuro_partner/core/ui/qualification_picker.dart';
import 'package:allcuro_partner/features/identity/data/identity_service.dart';
import 'package:allcuro_partner/main.dart';

Finder _field(String key) =>
    find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));

Future<void> _boot(WidgetTester tester, Map<String, Object> prefs) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'auth.logged_in': true, ...prefs});
  await tester.pumpWidget(const ProviderScope(child: AllcuroPartnerApp()));
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

/// Signed in, role picked and freelance / full-time chosen: lands on identity verification.
Future<void> _openIdentityStep(WidgetTester tester, String role, {String? profession}) => _boot(tester, {
  'auth.role': role,
  'auth.${role}_engagement': 'freelance',
  'auth.clinician_profession': ?profession,
});

void main() {
  // Tests run without Supabase keys, so the NRTS / NMC edge functions are
  // never called: these check the forms and that an unconnected build fails
  // clearly instead of inventing a verified person.

  testWidgets('nurse picks NUID, which is checked with NRTS', (tester) async {
    await _openIdentityStep(tester, 'nurse');

    expect(find.text('Verify your nursing registration'), findsOneWidget);
    expect(find.text('I have an NUID'), findsOneWidget);
    expect(find.text('State Nursing Council registration'), findsOneWidget);
    final choose = find.widgetWithText(ElevatedButton, 'Choose how to verify');
    expect(tester.widget<ElevatedButton>(choose).onPressed, isNull);

    await tester.tap(find.text('I have an NUID'));
    await tester.pumpAndSettle();
    expect(_field('registered-name'), findsNothing); // NRTS returns the name
    final verify = find.widgetWithText(ElevatedButton, 'Verify NUID');
    expect(tester.widget<ElevatedButton>(verify).onPressed, isNull);

    await tester.enterText(_field('nuid'), 'abc123456');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(verify).onPressed, isNotNull);

    await tester.tap(verify);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Supabase keys missing'), findsOneWidget);
    expect(find.text('NUID verified with INC'), findsNothing);
  });

  testWidgets('nurse without NUID enters State Council details and must add the certificate', (tester) async {
    await _openIdentityStep(tester, 'nurse');

    await tester.tap(find.text('State Nursing Council registration'));
    await tester.pumpAndSettle();
    expect(_field('nuid'), findsNothing);
    final next = find.widgetWithText(ElevatedButton, 'Continue to Aadhaar KYC');
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);

    await tester.enterText(_field('snc-name'), 'Priya Nair');
    await tester.tap(find.text('Choose your council'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'kerala');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kerala Nurses & Midwives Council'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GNM, ANM, B.Sc Nursing…'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('General Nursing & Midwifery'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('snc-number'), 'KNC/12345');
    await tester.pump();

    expect(find.text('Kerala Nurses & Midwives Council'), findsOneWidget);
    expect(find.text('Certificate photo (required)'), findsOneWidget);
    // Everything but the certificate is filled in — still blocked.
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);
  });

  testWidgets('role select offers nurse, doctor, physiotherapist and care centre', (tester) async {
    await _boot(tester, {});

    expect(find.text('Nurse'), findsOneWidget);
    expect(find.text('Doctor'), findsOneWidget);
    expect(find.text('Physiotherapist'), findsOneWidget);
    expect(find.text('Care Centre'), findsOneWidget);
    // All four fit on one screen — nothing to scroll.
    expect(find.byType(Scrollable), findsNothing);
  });

  testWidgets('role select fits a small 360 × 640 phone without overflowing', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'auth.logged_in': true});
    await tester.pumpWidget(const ProviderScope(child: AllcuroPartnerApp()));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Care Centre'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('after the role, practitioners pick freelance or full-time before KYC', (tester) async {
    await _boot(tester, {'auth.role': 'clinician', 'auth.clinician_profession': 'physiotherapist'});

    expect(find.text('How do you want\nto work?'), findsOneWidget);
    expect(find.text('SIGNING UP AS A PHYSIOTHERAPIST'), findsOneWidget);
    expect(find.text('Work Full-Time with ALLCURO'), findsOneWidget);
    expect(find.text('Earn Per Visit with ALLCURO'), findsOneWidget);
    await tester.tap(find.text('Work Full-Time with ALLCURO'));
    await tester.pumpAndSettle();

    expect(find.text('Upload your registration certificate'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth.clinician_engagement'), 'fullTime');
  });

  testWidgets('a centre skips freelance / full-time and goes to its sign-up', (tester) async {
    await _boot(tester, {'auth.role': 'centre'});

    expect(find.text('How do you want\nto work?'), findsNothing);
    expect(find.text('Tell us about your centre'), findsOneWidget);
    expect(find.text('Years of experience in care'), findsOneWidget);
  });

  testWidgets('physiotherapist uploads the certificate instead of a registration number', (tester) async {
    await _openIdentityStep(tester, 'clinician', profession: 'physiotherapist');

    expect(find.text('Upload your registration certificate'), findsOneWidget);
    expect(_field('registration-number'), findsNothing);
    expect(find.text('Certificate photo (required)'), findsOneWidget);

    final next = find.widgetWithText(ElevatedButton, 'Continue to Aadhaar KYC');
    await tester.enterText(_field('physio-name'), 'Arjun Rao');
    await tester.pump();
    // Name alone isn't enough — the certificate is required.
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);
  });

  test('physiotherapist registration is recorded from the certificate for a manual check', () {
    final r = IdentityService().physioCertificateRecord(name: '  arjun   Rao ');
    expect(r.autoVerified, isFalse);
    expect(r.source, IdentityService.physioCertificateSource);
    expect(r.registeredName, 'arjun Rao');
    expect(r.fields, contains(('Name (entered)', 'arjun Rao')));
    expect(() => IdentityService().physioCertificateRecord(name: 'A'), throwsA(isA<VerificationException>()));
  });

  testWidgets('doctor verifies name + registration number with NMC', (tester) async {
    await _openIdentityStep(tester, 'clinician', profession: 'doctor');

    expect(find.text('Verify your NMC registration'), findsOneWidget);
    expect(find.text('State Medical Council (optional)'), findsOneWidget);
    expect(find.text('Year of registration (optional)'), findsOneWidget);

    final verify = find.widgetWithText(ElevatedButton, 'Verify with NMC');
    await tester.enterText(_field('registration-number'), '112345');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(verify).onPressed, isNull); // name still missing

    await tester.enterText(_field('registered-name'), 'Yukti Sharma');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(verify).onPressed, isNotNull);
  });

  test('Aadhaar numbers need 12 digits, a 2–9 lead and a valid Verhoeff check digit', () {
    expect(IdentityService.isValidAadhaar('234567890124'), isTrue);
    expect(IdentityService.isValidAadhaar('234567890123'), isFalse); // wrong check digit
    expect(IdentityService.isValidAadhaar('134567890124'), isFalse); // starts with 1
    expect(IdentityService.isValidAadhaar('23456789012'), isFalse); // 11 digits
  });

  test('State Council registrations are recorded for a manual check', () {
    final type = nurseRegistrationTypes.firstWhere((t) => t.code == 'ANM');
    final r = IdentityService().stateCouncilRecord(
      name: '  priya   nair ',
      councilName: 'Kerala Nurses & Midwives Council',
      type: type,
      regNo: 'knc/123',
    );
    expect(r.autoVerified, isFalse);
    expect(r.source, IdentityService.stateCouncilSource);
    expect(r.qualification, 'ANM');
    expect(r.fields, contains(('Registration no.', 'KNC/123')));
    expect(r.fields, contains(('Registration type', 'ANM (RANM)')));
    expect(
      () => IdentityService().stateCouncilRecord(name: 'P', councilName: 'X Council', type: type, regNo: '12'),
      throwsA(isA<VerificationException>()),
    );
  });

  test('State Council "Other" registration type uses what the nurse typed', () {
    final other = nurseRegistrationTypes.firstWhere((t) => t.isOther);
    final r = IdentityService().stateCouncilRecord(
      name: 'Priya Nair',
      councilName: 'Kerala Nurses & Midwives Council',
      type: other,
      regNo: '123',
      otherType: ' Diploma in  Psychiatric Nursing ',
    );
    expect(r.qualification, 'Diploma in Psychiatric Nursing');
    expect(r.fields, contains(('Registration type', 'Diploma in Psychiatric Nursing (other — entered)')));
    expect(
      () => IdentityService().stateCouncilRecord(name: 'Priya Nair', councilName: 'Kerala Council', type: other, regNo: '123'),
      throwsA(isA<VerificationException>()),
    );
  });

  testWidgets('qualification picker offers "Other" with a text box', (tester) async {
    var value = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => QualificationPicker(
              options: const ['GNM', 'ANM'],
              value: value,
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('GNM'));
    await tester.pump();
    expect(value, 'GNM');
    expect(find.byKey(const ValueKey('qualification-other')), findsNothing);

    await tester.tap(find.text('Other'));
    await tester.pump();
    expect(value, '');
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('qualification-other')), matching: find.byType(TextField)),
      'Diploma in Critical Care Nursing',
    );
    await tester.pump();
    expect(value, 'Diploma in Critical Care Nursing');
  });

  test('register names are shown in natural order and case', () {
    expect(IdentityService.titleCaseName('SHARMA, YUKTI'), 'Yukti Sharma');
    expect(IdentityService.titleCaseName('PRIYA  K NAIR'), 'Priya K Nair');
  });
}
