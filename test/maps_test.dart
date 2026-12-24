import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/maps.dart';
import 'package:galamoto/metro.dart';
import 'package:galamoto/regions.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final atlas = Metro.decode(File('assets/metro.bin').readAsBytesSync());
  testWidgets('Offline maps lists included and optional regions', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: MapDownloads(atlas)));
    expect(find.text('Metro Manila'), findsOneWidget);
    expect(find.text('Bulacan'), findsOneWidget);
    expect(find.text('CALABARZON'), findsOneWidget);
    expect(find.text('Download via USB'), findsNWidgets(2));
  });
  test('reject incomplete packs', () async {
    await expectLater(
      checkedMap((regions.first, Uint8List(8))),
      throwsFormatException,
    );
  });
  final root = Platform.environment['GALAMOTO_PACKS'];
  if (root != null) {
    test(
      'packs verify, extend coverage and search, reject corruption',
      () async {
        for (final r in regions) {
          final bytes = File('$root/${r.id}.gmap').readAsBytesSync();
          final layer = await checkedMap((r, bytes));
          atlas.layers[r.name] = layer;
          final label = '${layer.streets.keys.first} · ${r.name}';
          expect(atlas.streetNames, contains(label));
          expect(atlas.point(label), isNotNull);
          bytes[0] ^= 1;
          await expectLater(checkedMap((r, bytes)), throwsFormatException);
        }
        for (final p in [
          (lat: 14.843, lon: 120.812),
          (lat: 14.33, lon: 120.94),
          (lat: 14.21, lon: 121.16),
          (lat: 13.76, lon: 121.06),
          (lat: 14.58, lon: 121.17),
          (lat: 13.94, lon: 121.61),
        ]) {
          expect(atlas.roads(p), isNotEmpty, reason: p.toString());
        }
      },
    );
  }
}
