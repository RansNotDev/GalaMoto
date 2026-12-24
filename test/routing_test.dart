import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/routing.dart';

void main() {
  const ramp = Road((from: 1, to: 2, way: 10), 'Ramp', 120, controlled: true);
  const street = Road((from: 2, to: 3, way: 11), 'Street', 20);
  final graph = StreetGraph()
    ..add(ramp)
    ..add(street);
  final future = DateTime.now().add(const Duration(days: 1));
  final entries = {ramp.key: Access.expressway, street.key: Access.ordinary};
  final rules = Reviews(future, entries, (_, _) => true);
  const big = Rider(400, confirmedModelCc: 400, allowExpressways: true);
  test('expressway requires matching verified cc, eligibility and opt-in', () {
    for (final rider in [
      const Rider(399, confirmedModelCc: 399, allowExpressways: true),
      const Rider(400, allowExpressways: true),
      const Rider(401, confirmedModelCc: 399, allowExpressways: true),
      const Rider(500, confirmedModelCc: 500),
    ]) {
      expect(graph.navigate(1, 3, rider, rules, avoidHighways: false), isNull);
    }
    expect(graph.navigate(1, 3, big, rules, avoidHighways: false), [
      ramp,
      street,
    ]);
    expect(graph.navigate(3, 1, big, rules, avoidHighways: false), isNull);
  });
  test('unknown, expired, conflicting or prohibited segments and turns block guidance', () {
    for (final review in [
      Reviews(future, {ramp.key: Access.expressway}, (_, _) => true),
      Reviews(DateTime.utc(2000), entries, (_, _) => true),
      Reviews(future, {...entries, ramp.key: Access.ordinary}, (_, _) => true),
      Reviews(future, {
        ...entries,
        street.key: Access.forbidden,
      }, (_, _) => true),
      Reviews(future, entries, (_, _) => false),
    ]) {
      expect(graph.navigate(1, 3, big, review, avoidHighways: false), isNull);
    }
  });
  test('offline Manila graph has connected streets but no live routing clearance', () {
    final raw = jsonDecode(File('assets/manila.json').readAsStringSync());
    final streets = StreetGraph()..importManila(raw['elements']);
    final empty = Reviews(future, {}, (_, _) => false);
    final starts = streets.outgoing.keys.take(20);
    final goals = streets.outgoing.keys.toList().reversed.take(20);
    var longest = 0.0;
    for (final a in starts) {
      for (final b in goals) {
        final meters = streets.experimentMeters(a, b);
        if (meters != null && meters > longest) longest = meters;
        expect(streets.navigate(a, b, big, empty), isNull);
        if (longest > 500) break;
      }
      if (longest > 500) break;
    }
    printOnFailure('Longest measured path: $longest');
    expect(longest, greaterThan(500));
    stdout.writeln(
      'Manila: ${streets.outgoing.length} departure nodes, ${streets.names.length} street names, ${longest.round()} m connectivity sample.',
    );
  });
}
