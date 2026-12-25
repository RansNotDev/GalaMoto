import 'dart:convert';
import 'dart:math' as math;

import 'routing.dart';
import 'trip_router.dart';

// Only read owner-reviewed records bundled inside the signed app.
// No downloaded display map, itinerary or rider edit can grant access.
class TreceNetwork {
  final StreetGraph graph;
  final Reviews rules;
  TreceNetwork(this.graph, this.rules);
  static TreceNetwork? load(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data['schema'] != 1 ||
          data['area'] != 'trece' ||
          data['roads'].isEmpty) {
        return null;
      }
      final now = DateTime.now().toUtc();
      final issued = DateTime.parse(data['reviewed']);
      final expiry = DateTime.parse(data['expires']);
      if (!issued.isUtc ||
          !expiry.isUtc ||
          issued.isAfter(now) ||
          !expiry.isAfter(now) ||
          expiry.difference(issued) > const Duration(days: 30)) {
        return null;
      }
      final graph = StreetGraph();
      final allowed = <Segment, Access>{};
      final turns = <(Segment, Segment)>{};
      final refs = <int, Segment>{};
      for (final p in data['nodes']) {
        final point = (
          lat: (p[1] as num).toDouble(),
          lon: (p[2] as num).toDouble(),
        );
        if (point.lat < 14.24 ||
            point.lat >= 14.32 ||
            point.lon < 120.83 ||
            point.lon >= 120.91 ||
            graph.points.containsKey(p[0])) {
          return null;
        }
        graph.points[p[0]] = point;
      }
      for (final r in data['roads']) {
        if (r['access'] != 'ordinary' ||
            r['expressway'] != false ||
            r['toll'] != false ||
            r['motorcycle'] != true ||
            r['highway'] != false ||
            !source(r)) {
          return null;
        }
        final key = (
          way: r['id'] as int,
          from: r['from'] as int,
          to: r['to'] as int,
        );
        final meters = distance(graph.points[key.from]!, graph.points[key.to]!);
        if (refs.containsKey(key.way) || meters < 1 || meters > 150) {
          return null;
        }
        refs[key.way] = key;
        allowed[key] = Access.ordinary;
        graph.add(Road(key, r['name'], meters));
      }
      for (final t in data['turns']) {
        final a = refs[t['incoming']]!, b = refs[t['outgoing']]!;
        if (!source(t) ||
            t['permitted'] != true ||
            a.to != b.from ||
            a.from == b.to) {
          return null;
        }
        turns.add((a, b));
      }
      return TreceNetwork(
        graph,
        Reviews(expiry, allowed, (a, b) => turns.contains((a, b))),
      );
    } catch (_) {
      return null;
    }
  }

  static bool source(dynamic row) {
    final uri = Uri.parse(row['source']);
    return uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}

class Guidance {
  final TreceNetwork network;
  final Point target;
  final bool Function(Point) covers;
  final Rider rider;
  Guidance(this.network, this.target, this.covers, this.rider);
  Journey? route;
  double remaining = 0;
  String? voice;
  String? _last;
  Segment? _pending;
  int _confirm = 0;
  bool arrived = false;
  bool get valid => DateTime.now().isBefore(network.rules.expires);
  void pause() {
    if (route != null) {
      voice = 'Directions paused. Check position and road coverage.';
    }
    route = null;
    _pending = null;
    _confirm = 0;
    _last = null;
    arrived = false;
  }

  void update(Point p, double accuracy, double heading) {
    voice = null;
    if (!accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 12 ||
        !valid ||
        !covers(p) ||
        !covers(target)) {
      pause();
      return;
    }
    final graph = network.graph;
    final ends = graph.points.entries
        .where((e) => distance(e.value, target) <= 10)
        .toList();
    if (ends.length != 1) {
      pause();
      return;
    }
    if (distance(p, target) < 10 && route != null && route!.roads.length == 1) {
      if (!arrived) voice = 'Arrived';
      arrived = true;
      return;
    }
    arrived = false;
    if (!heading.isFinite || heading < 0 || heading >= 360) {
      pause();
      return;
    }
    final matches = <Road>[];
    for (final edges in graph.outgoing.values) {
      for (final road in edges) {
        final a = graph.points[road.key.from]!, b = graph.points[road.key.to]!;
        if (((bearing(a, b) - heading + 540) % 360 - 180).abs() > 40) continue;
        final x = distance(p, a), y = distance(p, b), length = road.meters;
        final along = ((x * x + length * length - y * y) / (2 * length)).clamp(
          0.0,
          length,
        );
        final near = (
          lat: a.lat + (b.lat - a.lat) * along / length,
          lon: a.lon + (b.lon - a.lon) * along / length,
        );
        if (distance(p, near) <= math.max(6, accuracy)) matches.add(road);
      }
    }
    if (matches.length != 1) {
      pause();
      return;
    }
    final edge = matches.single;
    final prev = route;
    final changed = prev != null && prev.roads.first.key != edge.key;
    if (changed || prev == null) {
      if (_pending != edge.key) {
        _pending = edge.key;
        _confirm = 0;
      }
      if (++_confirm < 2) {
        route = null;
        return;
      }
      final goal = ends.single.key;
      final path = Journey.verified(
        graph,
        [edge.key.from, edge.key.to, goal],
        network.rules,
        rider,
      );
      if (path == null ||
          path.roads.first.key != edge.key ||
          !path.shape.every(covers)) {
        pause();
        return;
      }
      route = path;
    }
    final trip = route!;
    if (!network.rules.verifies(trip.roads, rider, DateTime.now())) {
      pause();
      return;
    }
    remaining = distance(p, trip.shape[1]);
    final key = '${edge.key}:${remaining < 30}';
    if (key != _last) {
      _last = key;
      voice = '${trip.instruction(0)} in ${remaining.round()} meters';
    }
  }
}
