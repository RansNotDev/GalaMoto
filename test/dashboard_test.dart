import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:galamoto/main.dart';
import 'package:galamoto/account.dart';
import 'package:galamoto/garage.dart';
import 'package:galamoto/area.dart';
import 'package:galamoto/metro.dart';
import 'package:galamoto/routing.dart';

void main() {
  testWidgets('realme dashboard shows bike, location and destination search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('gala-widget');
      final garage = await Garage.openAt(root, 'fixture');
      await root.delete(recursive: true);
      return garage;
    }))!;
    db.bikes.add({
      'id': 'a',
      'brand': 'Honda',
      'model': 'Winner X',
      'km': 1200,
      'fuel': 3,
      'efficiency': 42,
      'tank': 4.5,
      'reserve': 1,
      'mode': 'liters',
    });
    final area = OfflineArea(
      '',
      StreetGraph(),
      Metro.decode(File('assets/metro.bin').readAsBytesSync()),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Dashboard(
          garage: db,
          account: Account(),
          area: Future.value(area),
          leave: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Your location'), findsOneWidget);
    expect(find.textContaining('Winner X'), findsOneWidget);
    expect(find.text('RANGE KM'), findsOneWidget);
    await tester.tap(find.text('Where to?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Rizal Park Manila');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search online'));
    await tester.pumpAndSettle();
    expect(find.text('Search online?'), findsOneWidget);
  });
}
