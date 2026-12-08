// Privacy Policy, Terms & Conditions and Delete account: reachable from the
// Profile screen and rendered from core/content/legal_content.dart.

import 'package:allcuro/app/router.dart';
import 'package:allcuro/core/content/legal_content.dart';
import 'package:allcuro/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, String route) async {
  tester.view.physicalSize = const Size(412, 915) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(ProviderScope(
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

  testWidgets('Profile shows Privacy Policy, Terms & Conditions and Delete account', (tester) async {
    await _pump(tester, '/profile');
    for (final label in ['Privacy Policy', 'Terms & Conditions', 'Delete account']) {
      await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('/privacy renders the policy', (tester) async {
    await _pump(tester, '/privacy');
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text(privacyPolicy.sections.first.heading), findsOneWidget);
  });

  testWidgets('/terms renders the terms', (tester) async {
    await _pump(tester, '/terms');
    expect(find.text('Terms & Conditions'), findsWidgets);
    expect(find.text(termsAndConditions.sections.first.heading), findsOneWidget);
  });

  testWidgets('/delete-account says deletion is unavailable without Supabase', (tester) async {
    await _pump(tester, '/delete-account');
    expect(find.textContaining('isn’t available in this build'), findsOneWidget);
  });
}
