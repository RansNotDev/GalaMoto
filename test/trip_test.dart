import 'dart:io';

import 'package:galamoto/metro.dart';
import 'package:galamoto/ride_view.dart';
import 'package:galamoto/trip_router.dart';
import 'package:galamoto/routing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final metro = Metro.decode(File('assets/metro.bin').readAsBytesSync());
  test(
    'Metro Manila cells, street lookups and mapped fuel are available offline',
    () {
      expect(metro.streets.length, greaterThan(10000));
      expect(metro.stations.length, greaterThan(100));
      expect(metro.covers(homePoint), isTrue);
      expect(metro.roads(homePoint), isNotEmpty);
      expect(metro.point(metro.streets.keys.first), isNotNull);
      expect(metro.covers((lat: 0.0, lon: 0.0)), isFalse);
    },
  );
  test('every simulated approach can route and an illegal turn between stops is rejected', () {
    final demo = DemoGrid();
    for (final start in demo.graph.points.keys.where((n) => n != 29)) {
      expect(demo.plan(start).roads.last.key.to, 29);
    }
    final rules = Reviews(
      DateTime.now().add(const Duration(hours: 1)),
      demo.reviews.segments,
      (_, _) => false,
    );
    expect(
      Journey.verified(demo.graph, [0, 1, 2], rules, DemoGrid.rider),
      isNull,
    );
    expect(
      Journey.verified(
        demo.graph,
        [0, 1, 7],
        demo.reviews,
        DemoGrid.rider,
      )!.instruction(0),
      'Turn left',
    );
  });
  testWidgets('full ride view handles GPS, no coverage, and missed turns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Widget view(bool demo, Point? point) => MaterialApp(
      home: RideView(
        key: ValueKey(demo),
        atlas: metro,
        fix: point,
        heading: 15,
        speed: 0,
        km: 0,
        range: 20,
        status: 'Weak GPS',
        moving: false,
        started: DateTime.now(),
        finish: () {},
        speak: (_) {},
        trace: const [],
        demo: demo,
      ),
    );
    await tester.pumpWidget(view(false, null));
    expect(find.text('Waiting for GPS'), findsOneWidget);
    await tester.pumpWidget(view(false, homePoint));
    expect(find.text('Free ride'), findsOneWidget);
    await tester.pumpWidget(view(false, (lat: 0.0, lon: 0.0)));
    expect(find.text('Outside offline map'), findsOneWidget);
    await tester.pumpWidget(view(true, null));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Miss turn'));
    await tester.pump();
    expect(find.text('Exit demo'), findsOneWidget);
    tester.view.physicalSize = const Size(1600, 720);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
