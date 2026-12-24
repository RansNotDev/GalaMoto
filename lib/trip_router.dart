import 'dart:math' as math;

import 'routing.dart';

class Journey {
  final List<Road> roads;
  final List<Point> shape;
  final double meters, seconds;
  Journey._(this.roads, this.shape, this.meters, this.seconds);

  static Journey? verified(
    StreetGraph graph,
    List<int> nodes,
    Reviews reviews,
    Rider rider, {
    Preference preference = Preference.shortest,
    bool avoidTolls = true,
    bool avoidHighways = true,
  }) {
    if (nodes.length < 2) return null;
    final route = <Road>[];
    for (var i = 1; i < nodes.length; i++) {
      if (nodes[i] == nodes[i - 1]) continue;
      final leg = graph.navigate(
        nodes[i - 1],
        nodes[i],
        rider,
        reviews,
        preference: preference,
        avoidTolls: avoidTolls,
        avoidHighways: avoidHighways,
      );
      if (leg == null) return null;
      route.addAll(leg);
    }
    if (!reviews.verifies(route, rider, DateTime.now())) return null;
    final ids = [route.first.key.from, ...route.map((e) => e.key.to)];
    if (!ids.every(graph.points.containsKey)) return null;
    return Journey._(
      route,
      List.unmodifiable(ids.map((id) => graph.points[id]!)),
      route.fold<double>(0, (sum, r) => sum + r.meters),
      route.fold<double>(0, (sum, r) => sum + r.meters * 3.6 / r.speed),
    );
  }

  String instruction(int index) {
    if (index >= roads.length - 1) return 'Arrive';
    final angle =
        (bearing(shape[index + 1], shape[index + 2]) -
                bearing(shape[index], shape[index + 1]) +
                540) %
            360 -
        180;
    if (angle.abs() > 150) return 'Turn around';
    if (angle.abs() < 28) return 'Continue';
    return angle > 0 ? 'Turn right' : 'Turn left';
  }
}

double bearing(Point a, Point b) =>
    math.atan2(
      (b.lon - a.lon) * math.cos(a.lat * math.pi / 180),
      b.lat - a.lat,
    ) *
    180 /
    math.pi;

class DemoGrid {
  // Fictional training coordinates only. These reviews never enter the real map.
  final graph = StreetGraph();
  late final Reviews reviews;
  static const rider = Rider(125);
  DemoGrid() {
    final entries = <Segment, Access>{};
    for (var row = 0; row < 6; row++) {
      for (var col = 0; col < 6; col++) {
        graph.points[row * 6 + col] = (lat: row * .001, lon: col * .001);
      }
    }
    void connect(int a, int b, String name, bool arterial) {
      for (final edge in [(a, b), (b, a)]) {
        final key = (way: a * 100 + b, from: edge.$1, to: edge.$2);
        graph.add(
          Road(
            key,
            name,
            distance(graph.points[a]!, graph.points[b]!),
            speed: arterial ? 45 : 22,
          ),
        );
        entries[key] = Access.ordinary;
      }
    }

    for (var n = 0; n < 36; n++) {
      if (n % 6 != 5) {
        connect(
          n,
          n + 1,
          [
            'Bay Road',
            'Cedar Lane',
            'Lake Road',
            'Palm Street',
            'Market Street',
            'Summit Road',
          ][n ~/ 6],
          n ~/ 6 == 2,
        );
      }
      if (n < 30) {
        connect(
          n,
          n + 6,
          [
            'West Drive',
            'Hill Street',
            'Central Avenue',
            'Park Drive',
            'River Lane',
            'East Avenue',
          ][n % 6],
          n % 6 == 3,
        );
      }
    }
    reviews = Reviews(
      DateTime.now().add(const Duration(hours: 1)),
      entries,
      (a, b) => a.from != b.to,
    );
  }
  Journey plan(int start, {Preference mode = Preference.fastest}) =>
      Journey.verified(graph, [start, 29], reviews, rider, preference: mode)!;
}
