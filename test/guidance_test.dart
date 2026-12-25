import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/guidance.dart';
import 'package:galamoto/routing.dart';
import 'package:galamoto/trip_router.dart';

void main() {
  test('No Trece road reviews means no live turns', () {
    expect(
      TreceNetwork.load(File('assets/trece_reviews.json').readAsStringSync()),
      isNull,
    );
  });
  test(
    'GPS reroutes from a missed turn, pauses on unreliable or uncovered fixes',
    () {
      final grid = DemoGrid();
      var covered = true;
      final guide = Guidance(
        TreceNetwork(grid.graph, grid.reviews),
        grid.graph.points[29]!,
        (_) => covered,
        const Rider(125),
      );
      void follow(int a, int b) {
        final p = grid.graph.points[a]!, q = grid.graph.points[b]!;
        for (int i = 0; i < 2; i++) {
          guide.update(
            (lat: (p.lat + q.lat) / 2, lon: (p.lon + q.lon) / 2),
            4,
            bearing(p, q),
          );
        }
      }

      follow(0, 6);
      expect(guide.route!.roads.first.key.to, 6);
      final alternate = grid.graph.outgoing[6]!.firstWhere(
        (e) => e.key.to != guide.route!.roads[1].key.to && e.key.to != 0,
      );
      follow(6, alternate.key.to);
      expect(guide.route!.roads.first.key, alternate.key);
      expect(guide.route!.roads.last.key.to, 29);
      expect(guide.voice, isNotNull);
      guide.update(grid.graph.points[0]!, 27, 0);
      expect(guide.route, isNull);
      covered = false;
      follow(0, 6);
      expect(guide.route, isNull);
    },
  );
  test('expired reviews never produce directions', () {
    final d = DemoGrid();
    final g = Guidance(
      TreceNetwork(
        d.graph,
        Reviews(DateTime(2000), d.reviews.segments, (_, _) => true),
      ),
      d.graph.points[29]!,
      (_) => true,
      const Rider(125),
    );
    g.update((lat: .0005, lon: 0.0), 5, 0);
    g.update((lat: .0006, lon: 0.0), 5, 0);
    expect(g.route, isNull);
  });
}
