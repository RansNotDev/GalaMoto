import 'package:flutter/foundation.dart' show debugPrint;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/direct_map.dart';
import 'package:galamoto/cavite.dart';
import 'package:galamoto/ride_view.dart';

void main() {
  test('Cavite fits tile count policy', () {
    expect(
      cavite.expand((r) => PhoneMap.tiles(r.detail)).length,
      lessThan(3000),
    );
  });
  if (Platform.environment['LIVE_MAP'] == '1') {
    test('Download C3, read offline, reject altered data', () async {
      final source = PhoneMap();
      try {
        final data = await source.fetch('C3', (_) {});
        final layer = await PhoneMap.read(('C3', data));
        debugPrint(
          'C3: ${layer.index.length} cells, ${layer.streets.length} streets, ${layer.stations.length} stations',
        );
        expect(layer.covers(trecePoint), isTrue);
        expect(layer.roads(trecePoint), isNotEmpty);
        expect(layer.streets, isNotEmpty);
        data.last ^= 1;
        await expectLater(PhoneMap.read(('C3', data)), throwsFormatException);
      } finally {
        source.client.close(force: true);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
