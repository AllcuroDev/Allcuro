import 'package:allcuro/core/theme/app_theme.dart';
import 'package:allcuro/features/bookings/data/orders_source.dart';
import 'package:allcuro/features/bookings/presentation/order_detail_screen.dart';
import 'package:allcuro/features/medicines/data/medicine.dart';
import 'package:allcuro/features/medicines/presentation/medicine_cart_screen.dart';
import 'package:allcuro/features/medicines/presentation/medicine_cart_view_model.dart';
import 'package:allcuro/features/medicines/presentation/medicines_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'fixtures.dart';

Medicine _m(String id) => MedicineCatalog.byId(id)!;

const _pdf = PrescriptionFile(name: 'rx.pdf', sizeBytes: 120000, isPdf: true);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => MedicineCatalog.replaceAll(testMedicines));
  tearDown(() => MedicineCatalog.replaceAll(const []));

  group('MedicineCartState pricing', () {
    test('adds a ₹39 delivery fee below ₹499 and none from ₹499', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final cart = c.read(medicineCartProvider.notifier);

      cart.add(_m('test-pain-650')); // ₹30
      var s = c.read(medicineCartProvider);
      expect(s.itemTotal, 30);
      expect(s.deliveryFee, 39);
      expect(s.total, 69);
      expect(s.toFreeDelivery, 469);

      cart.setQty(_m('test-vitamin'), 2); // + ₹544
      s = c.read(medicineCartProvider);
      expect(s.itemTotal, 574);
      expect(s.deliveryFee, 0);
      expect(s.total, 574);
      expect(s.savings, (34 - 30) + (320 - 272) * 2);
    });

    test('quantity is clamped to 1–10 and 0 removes the line', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final cart = c.read(medicineCartProvider.notifier);

      cart.setQty(_m('test-allergy-10'), 25);
      expect(c.read(medicineCartProvider).qtyOf('test-allergy-10'), MedicinePricing.maxQty);
      cart.setQty(_m('test-allergy-10'), 0);
      expect(c.read(medicineCartProvider).lines, isEmpty);
      expect(c.read(medicineCartProvider).deliveryFee, 0, reason: 'no fee on an empty cart');
    });

    test('Rx medicines block checkout until a prescription is attached', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(medicineCartProvider.notifier).add(_m('test-rx-antibiotic'));
      final s = c.read(medicineCartProvider);
      expect(s.needsPrescription, isTrue);
      expect(s.canCheckout, isFalse);
    });

    test('search matches name, category and pack within a category', () {
      expect(MedicineCatalog.search('pain relief').map((m) => m.id), ['test-pain-650']);
      expect(MedicineCatalog.search('', category: 'Vitamins'), hasLength(1));
      expect(MedicineCatalog.search('syrup', category: 'Vitamins'), isEmpty);
      expect(MedicineCatalog.search('sachets').single.id, 'test-ors');
    });

    test('catalog has no bundled medicines: empty until Supabase fills it', () {
      MedicineCatalog.replaceAll(const []);
      expect(MedicineCatalog.all, isEmpty);
      expect(MedicineCatalog.categories, ['All']);
      expect(MedicineCatalog.byId('test-pain-650'), isNull);
    });

    test('medicine rows map from Supabase', () {
      final m = medicineFromRow({
        'id': 'x', 'name': 'X 5 mg', 'pack': 'Strip', 'category': 'Vitamins',
        'mrp': 50.0, 'price': 45.4, 'rx': true, 'image_url': null,
      });
      expect((m.id, m.price, m.mrp, m.rx, m.discountPercent), ('x', 45, 50, true, 10));
    });
  });

  group('prescription', () {
    test('attaching never adds medicines; it unlocks Rx checkout for the pharmacist to review', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final cart = c.read(medicineCartProvider.notifier);
      cart.setQty(_m('test-rx-bp'), 5);
      expect(c.read(medicineCartProvider).canCheckout, isFalse);

      cart.attachPrescription(_pdf);
      final s = c.read(medicineCartProvider);
      expect(s.prescriptionStatus, PrescriptionStatus.attached);
      expect(s.lines.single.medicine.id, 'test-rx-bp');
      expect(s.qtyOf('test-rx-bp'), 5);
      expect(s.lines.any((l) => l.fromPrescription), isFalse);
      expect(s.canCheckout, isTrue);
    });

    test('a prescription alone can\'t be paid for online; removing it empties the cart again', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final cart = c.read(medicineCartProvider.notifier);
      cart.attachPrescription(_pdf);
      var s = c.read(medicineCartProvider);
      expect(s.lines, isEmpty);
      expect(s.isPrescriptionOnly, isTrue);
      expect(s.canCheckout, isFalse, reason: 'the payments function prices cart items only');

      cart.removePrescription();
      s = c.read(medicineCartProvider);
      expect(s.prescriptionStatus, PrescriptionStatus.none);
      expect(s.canCheckout, isFalse);
    });
  });

  group('screens', () {
    Future<ProviderContainer> pump(
      WidgetTester tester,
      String location, {
      Size size = const Size(320, 640),
      double textScale = 1.3,
      void Function(ProviderContainer)? seed,
    }) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(overrides: [
        // Keep the test catalog (no Supabase in tests).
        medicineCatalogProvider.overrideWith((ref) async => MedicineCatalog.all),
        ordersSourceProvider.overrideWithValue(FixtureOrdersSource([medicineOrder])),
      ]);
      addTearDown(container.dispose);
      seed?.call(container);

      final router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox()),
          GoRoute(path: '/bookings', builder: (_, _) => const SizedBox()),
          GoRoute(path: '/medicines', builder: (_, s) => MedicinesScreen(openUpload: s.uri.queryParameters['upload'] == '1')),
          GoRoute(path: '/medicines/cart', builder: (_, _) => const MedicineCartScreen()),
          GoRoute(path: '/bookings/:id', builder: (_, s) => OrderDetailScreen(orderId: s.pathParameters['id']!)),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: buildAppTheme(),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      return container;
    }

    for (final size in const [Size(320, 640), Size(412, 915)]) {
      testWidgets('medicine list lays out without overflow at ${size.width.toInt()}dp, 1.3× text', (tester) async {
        await pump(tester, '/medicines', size: size);
        expect(tester.takeException(), isNull);
        expect(find.text('Medicines'), findsOneWidget);

        final vertical = find.byType(Scrollable).first;
        await tester.drag(vertical, const Offset(0, -400));
        await tester.pump();
        await tester.tap(find.text('ADD').hitTestable().first);
        await tester.pump();
        expect(find.textContaining('1 item · '), findsOneWidget, reason: 'cart bar appears');

        await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });

      testWidgets('cart with Rx items lays out and gates checkout at ${size.width.toInt()}dp', (tester) async {
        await pump(tester, '/medicines/cart', size: size, seed: (c) {
          final cart = c.read(medicineCartProvider.notifier);
          cart.setQty(_m('test-rx-antibiotic'), 1);
          cart.setQty(_m('test-ors'), 2);
        });
        expect(tester.takeException(), isNull);
        expect(find.text('Upload a prescription to order Rx medicines'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Prescription needed'), 200, scrollable: find.byType(Scrollable).first);
        expect(find.text('Prescription needed'), findsOneWidget);
        final placeOrder = tester.widget<ElevatedButton>(
          find.ancestor(of: find.text('Pay & place order'), matching: find.byType(ElevatedButton)),
        );
        expect(placeOrder.onPressed, isNull);

        await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('BILL SUMMARY'), findsOneWidget);
      });
    }

    testWidgets('empty catalog shows a friendly empty state, not fake medicines', (tester) async {
      MedicineCatalog.replaceAll(const []);
      await pump(tester, '/medicines');
      expect(tester.takeException(), isNull);
      expect(find.text('No medicines listed yet'), findsOneWidget);
      expect(find.text('ADD'), findsNothing);
      expect(find.text('Have a prescription?'), findsOneWidget, reason: 'upload still works');
    });

    testWidgets('a paid medicine order shows its status, items and bill', (tester) async {
      await pump(tester, '/bookings/${medicineOrder.id}');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('ALC-MED-10004'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('Test Multivitamin × 2'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Test Multivitamin × 2'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Paid'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('₹544'), findsWidgets);
    });
  });
}
