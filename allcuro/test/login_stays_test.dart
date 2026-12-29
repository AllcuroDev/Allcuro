import 'package:allcuro/features/auth/data/auth_repository.dart';
import 'package:allcuro/features/auth/data/auth_service.dart';
import 'package:allcuro/features/booking/booking_rules.dart';
import 'package:allcuro/features/booking/slot_sheet.dart';
import 'package:allcuro/features/checkout/presentation/equipment_rent_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'fixtures.dart';

/// Signed out until the code is verified, then a finished account.
class _FakeAuth extends AuthRepository {
  _FakeAuth() : super(AuthService());
  bool _in = false;

  @override
  Future<bool> isLoggedIn() async => _in;
  @override
  Future<bool> isOnboarded() async => _in;
  @override
  Future<Map<String, String>> getUserProfile() async => {'name': 'Test'};
  @override
  Future<void> sendOtp(String phone) async {}
  @override
  Future<void> verifyOtp({required String phone, required String otp}) async => _in = true;
}

void main() {
  /// Opens a booking sheet as a guest, logs in from it, and checks the sheet
  /// is still there; only a second Continue opens the checkout.
  Future<void> run(
    WidgetTester tester, {
    required Future<void> Function(BuildContext, WidgetRef) open,
    required Future<void> Function() choose,
    required Key button,
  }) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(onPressed: () => open(context, ref), child: const Text('open')),
            ),
          ),
        ),
        for (final p in ['/book', '/checkout', '/book-nurse', '/visit-checkout'])
          GoRoute(path: p, builder: (_, _) => const Scaffold(body: Text('CHECKOUT'))),
      ],
      errorBuilder: (_, _) => const Scaffold(body: Text('CHECKOUT')),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...seededOverrides(), authRepositoryProvider.overrideWithValue(_FakeAuth())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await choose();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.text('Quick Login to Continue'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '9876543210');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    // Logged in: still on the sheet with the choices kept, not at the checkout.
    expect(find.text('Quick Login to Continue'), findsNothing);
    expect(find.text('CHECKOUT'), findsNothing);
    expect(find.byKey(button), findsOneWidget);

    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.text('CHECKOUT'), findsOneWidget);
  }

  Future<void> pickTomorrowSlot(WidgetTester tester) async {
    await tester.tap(find.text('Tomorrow'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slot-10-0')));
  }

  testWidgets('visit: login keeps the slot sheet open; Continue then opens the checkout', (tester) async {
    await run(
      tester,
      open: (c, ref) => startVisitBooking(c, ref, options: const [
        BookOption(id: 's1', serviceId: 's1', title: 'Wound care', duration: '1 hour', price: 500, kind: 'nurse'),
      ]),
      choose: () => pickTomorrowSlot(tester),
      button: const ValueKey('slot-continue'),
    );
  });

  testWidgets('equipment: login keeps the rent sheet open; Continue then opens the checkout', (tester) async {
    await run(
      tester,
      open: (c, ref) async => startEquipmentRental(c, ref, (await const FixtureEquipmentService().fetchAll()).first),
      choose: () async {
        await tester.tap(find.byKey(const ValueKey('plan-week')));
        await pickTomorrowSlot(tester);
      },
      button: const ValueKey('rent-continue'),
    );
  });
}
