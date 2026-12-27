import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/where_to.dart';
import 'package:galamoto/metro.dart';
import 'package:galamoto/ride_view.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('ride camera widens gradually around 60 km/h', () {
    expect(rideZoomFactor(0), 1);
    expect(rideZoomFactor(120), closeTo(.72, .0001));
    expect(rideZoomFactor(59) - rideZoomFactor(61), closeTo(.014, .0001));
  });
  test('Photon results keep PH pins and longitude latitude order', () {
    final items = photonResults(
      '{"features":[{"properties":{"name":"Rizal Park","countrycode":"PH"},"geometry":{"coordinates":[120.98,14.58]}},{"properties":{"countrycode":"US"}}]}',
    );
    expect(coordinates(items.single), (lat: 14.58, lon: 120.98));
  });
  testWidgets(
    'online lookup needs confirmation and cancel keeps offline results',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: WhereTo({'Rizal Avenue': homePoint}, null)),
      );
      await tester.enterText(find.byType(TextField), 'Rizal');
      await tester.pump();
      await tester.tap(find.text('Search online'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Rizal Avenue'), findsOneWidget);
    },
  );

  test(
    'coordinate format preserves dropped pins and rejects invalid inputs',
    () {
      expect(coordinates(pinLabel(homePoint)), homePoint);
      expect(coordinates('NaN,121'), isNull);
      expect(coordinates('95,-200'), isNull);
      expect(coordinates('Rizal Avenue'), isNull);
    },
  );
  testWidgets('search finds streets, stations and coordinates offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: WhereTo({
          'Rizal Avenue': homePoint,
          'Gas Station': homePoint,
        }, homePoint),
      ),
    );
    await tester.enterText(find.byType(TextField), 'avenue rizal');
    await tester.pump();
    expect(find.text('Rizal Avenue'), findsOneWidget);
    expect(find.text('Gas Station'), findsNothing);
    expect(find.textContaining('straight-line'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '14.58,120.98');
    await tester.pump();
    expect(find.textContaining('Dropped pin'), findsOneWidget);
  });
  testWidgets('centering and holding the map picks the displayed point', (
    tester,
  ) async {
    final atlas = Metro.decode(File('assets/metro.bin').readAsBytesSync());
    var clicked = false;
    double? lat;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalMap(
            atlas: atlas,
            here: homePoint,
            target: null,
            focus: homePoint,
            revision: 0,
            drop: (p) => lat = p.lat,
            locate: () => clicked = true,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.my_location));
    expect(clicked, isTrue);
    await tester.longPressAt(const Offset(400, 312));
    expect(lat, closeTo(homePoint.lat, .00001));
    const spot = Offset(530, 205);
    await tester.longPressAt(spot);
    final before = lat!;
    await tester.tapAt(spot);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    await tester.longPressAt(spot);
    expect(lat, closeTo(before, .000001));
    await tester.longPressAt(const Offset(400, 312));
    expect(lat, closeTo((homePoint.lat + before) / 2, .000001));
  });
}
