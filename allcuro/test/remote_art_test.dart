import 'package:allcuro/core/ui/remote_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('artwork paths resolve to nothing without a Supabase URL', () {
    expect(careArtUrl('services/bandage.png'), isEmpty);
    expect(careArtUrl(''), isEmpty);
  });

  testWidgets('artwork shows the ALLCURO logo until it can load', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: RemoteArt.path('categories/nursing.png', width: 64, height: 60)),
      ),
    );
    expect(find.byType(AllcuroLogo), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
