// Privacy Policy, Terms & Conditions and Delete account: reachable from the
// Profile screen and rendered from core/content/legal_content.dart.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:allcuro_partner/core/content/legal_content.dart';
import 'package:allcuro_partner/features/profile/presentation/delete_account_screen.dart';
import 'package:allcuro_partner/features/profile/presentation/legal_screen.dart';
import 'package:allcuro_partner/features/profile/presentation/profile_screen.dart';

Future<void> _pumpScreen(WidgetTester tester, Widget screen) async {
  // Wide enough for the test font (Ahem) in the verification card header.
  tester.view.physicalSize = const Size(1800, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(ProviderScope(child: MaterialApp(home: screen)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Profile shows Privacy Policy, Terms & Conditions and Delete account', (tester) async {
    await _pumpScreen(tester, const ProfileScreen());
    for (final label in ['Privacy Policy', 'Terms & Conditions', 'Delete account']) {
      await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('Privacy Policy renders', (tester) async {
    await _pumpScreen(tester, const LegalScreen(doc: privacyPolicy));
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text(privacyPolicy.sections.first.heading), findsOneWidget);
  });

  testWidgets('Terms & Conditions renders', (tester) async {
    await _pumpScreen(tester, const LegalScreen(doc: termsAndConditions));
    expect(find.text(termsAndConditions.sections.first.heading), findsOneWidget);
  });

  testWidgets('Delete account says deletion is unavailable without Supabase', (tester) async {
    await _pumpScreen(tester, const DeleteAccountScreen());
    expect(find.textContaining('isn’t available in this build'), findsOneWidget);
  });
}
