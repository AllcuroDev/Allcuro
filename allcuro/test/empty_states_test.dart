// With no approved partners (and no Supabase keys in tests) every list must
// show a friendly empty state — never demo people, centres or bookings.

import 'package:allcuro/app/router.dart';
import 'package:allcuro/core/content/site_contact.dart';
import 'package:allcuro/core/theme/app_theme.dart';
import 'package:allcuro/features/medicines/data/medicine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

Future<void> _pump(WidgetTester tester, String route, {List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(412, 915) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      theme: buildAppTheme(),
      routerConfig: GoRouter(initialLocation: route, routes: appRouter.configuration.routes),
    ),
  ));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => MedicineCatalog.replaceAll(const []));

  const demoNames = ['Priya', 'Rahul', 'Ramesh', 'Sharma', 'Menon', 'Serene Gardens', 'Sanjeevani'];
  void expectNoDemoNames() {
    for (final name in demoNames) {
      expect(find.textContaining(name), findsNothing, reason: 'demo name "$name" must not appear');
    }
  }

  final cases = {
    // No city known in tests → the lists ask for the customer's location.
    '/nurses': 'Set your location to see ALLCURO professionals',
    '/centres': 'Set your location to see ALLCURO care centres',
    '/equipment': 'No equipment listed yet',
    '/medicines': 'Coming soon', // medicine ordering is switched off (AppFeatures.medicines)
    '/bookings': 'No bookings yet',
    '/services/wound-dressing': 'Set your location to see ALLCURO professionals',
  };
  cases.forEach((route, message) {
    testWidgets('$route shows "$message" with zero partners', (tester) async {
      await _pump(tester, route);
      await tester.scrollUntilVisible(find.text(message), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(message), findsOneWidget);
      expectNoDemoNames();
    });
  });

  testWidgets('empty state offers the care-desk number from site settings', (tester) async {
    await _pump(tester, '/nurses', overrides: [
      siteContactProvider.overrideWith((ref) async => const SiteContact(phoneDisplay: '+91 11111 22222')),
    ]);
    expect(find.text('Call care desk · +91 11111 22222'), findsOneWidget);
  });

  testWidgets('without a care-desk number no placeholder number is shown', (tester) async {
    await _pump(tester, '/nurses');
    expect(find.textContaining('Call care desk'), findsNothing);
  });

  testWidgets('quick booking starts with empty patient fields', (tester) async {
    await _pump(tester, '/nurse-quick-booking');
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller?.text ?? '', isEmpty);
    }
    expectNoDemoNames();
  });

  testWidgets('quick booking preselects nothing, keeps Pay off and asks to log in before the time', (tester) async {
    await _pump(tester, '/nurse-quick-booking');
    expect(find.byKey(const ValueKey('booking-missing')), findsOneWidget);
    expect(find.text('Choose a service'), findsOneWidget);
    // Signed out: time, patient and bill wait until after login.
    expect(find.text('As soon as possible'), findsNothing);
    expect(find.text('Log in to continue'), findsOneWidget);
    final pay = tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Pay & Book Nurse'));
    expect(pay.onPressed, isNull);
  });

  testWidgets('a paid visit awaiting assignment shows the OTP and no partner yet', (tester) async {
    await _pump(tester, '/bookings/${awaitingVisitOrder.id}', overrides: seededOverrides());
    expect(find.text('Finding your nurse'), findsOneWidget);
    expect(find.text('1234'), findsOneWidget);
    expect(find.textContaining('Share with your nurse when they arrive'), findsOneWidget);
    expect(find.text('Rate your visit'), findsNothing);
    expectNoDemoNames();
  });

  testWidgets('a completed visit shows the report and asks for a rating', (tester) async {
    await _pump(tester, '/bookings/${completedVisitOrder.id}', overrides: seededOverrides());
    expect(find.text('1234'), findsNothing, reason: 'no OTP after the visit');
    await tester.scrollUntilVisible(find.text('Vital signs & visit report'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('130/85 mmHg'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Rate your visit'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Rate your visit'), findsOneWidget);
  });

  testWidgets('bookings list shows live Supabase orders', (tester) async {
    await _pump(tester, '/bookings', overrides: seededOverrides());
    expect(find.text('Wound Dressing'), findsOneWidget);
    expect(find.text('FINDING YOUR NURSE'), findsOneWidget);
    expect(find.text('Track visit & view OTP'), findsOneWidget);
  });

  testWidgets('seeded partners render with initials instead of stock photos', (tester) async {
    await _pump(tester, '/nurses', overrides: seededOverrides());
    expect(find.text('Test Nurse'), findsOneWidget);
    expect(find.text('TN'), findsOneWidget);
    expect(find.text('New on ALLCURO'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });
}
