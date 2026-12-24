import 'dart:math' as math;

import 'package:collection/collection.dart';

typedef Point = ({double lat, double lon});
typedef Segment = ({int way, int from, int to});

enum Access { ordinary, expressway, forbidden }

enum Preference { shortest, fastest, economical }

class Rider {
  final int cc;
  final int? confirmedModelCc;
  final bool allowExpressways;
  const Rider(this.cc, {this.confirmedModelCc, this.allowExpressways = false});
  bool get eligible => allowExpressways && cc >= 400 && cc == confirmedModelCc;
}

// Only a trusted, current data package may supply directed segment reviews.
class Reviews {
  final DateTime expires;
  final Map<Segment, Access> segments;
  final bool Function(Segment, Segment) turnAllowed;
  Reviews(this.expires, Map<Segment, Access> entries, this.turnAllowed)
    : segments = Map.unmodifiable(entries);
  bool permits(Road road, Rider rider, DateTime now) {
    if (!now.isBefore(expires)) return false;
    return switch (segments[road.key]) {
      Access.ordinary => !road.controlled,
      Access.expressway => rider.eligible,
      _ => false,
    };
  }

  bool verifies(List<Road> path, Rider rider, DateTime now) {
    if (path.isEmpty) return false;
    for (var i = 0; i < path.length; i++) {
      final road = path[i];
      if (!permits(road, rider, now)) return false;
      if (i > 0) {
        final prev = path[i - 1].key;
        if (prev.to != road.key.from || !turnAllowed(prev, road.key)) {
          return false;
        }
      }
    }
    return true;
  }
}

class Road {
  final Segment key;
  final String name;
  final double meters;
  final bool controlled, toll;
  final int speed;
  const Road(
    this.key,
    this.name,
    this.meters, {
    this.controlled = false,
    this.toll = false,
    this.speed = 25,
  });
  double cost(Preference mode) => switch (mode) {
    Preference.shortest => meters,
    Preference.fastest => meters / speed,
    Preference.economical => meters * (1 + (speed - 40).abs() / 100),
  };
}

double distance(Point a, Point b) {
  const r = math.pi / 180;
  final x = (b.lon - a.lon) * math.cos((a.lat + b.lat) * r / 2);
  final y = b.lat - a.lat;
  return math.sqrt(x * x + y * y) * 111195;
}

class StreetGraph {
  final points = <int, Point>{};
  final outgoing = <int, List<Road>>{};
  final names = <String, Set<int>>{};
  void add(Road e) {
    (outgoing[e.key.from] ??= []).add(e);
    if (e.name.isNotEmpty) {
      (names[e.name] ??= {}).addAll([e.key.from, e.key.to]);
    }
  }

  // Display data is never evidence of regulatory clearance.
  void importManila(List<dynamic> ways) {
    const types = {
      'residential',
      'primary',
      'secondary',
      'tertiary',
      'unclassified',
      'trunk',
      'motorway',
      'living_street',
    };
    for (final way in ways) {
      final tags = way['tags'] as Map;
      final kind = tags['highway'] as String;
      final base = kind.replaceFirst('_link', '');
      if (!types.contains(base)) continue;
      if (['access', 'vehicle', 'motor_vehicle', 'motorcycle'].any(
        (k) =>
            tags[k] != null &&
            !['yes', 'designated', 'permissive'].contains(tags[k]),
      )) {
        continue;
      }
      if (tags.keys.any((key) => key.toString().endsWith(':conditional'))) {
        continue;
      }
      final controlled =
          ['motorway', 'trunk'].contains(base) ||
          kind.endsWith('_link') ||
          tags['motorroad'] == 'yes' ||
          tags['expressway'] == 'yes';
      final one =
          tags['oneway'] ??
          (tags['junction'] == 'roundabout' || base == 'motorway'
              ? 'yes'
              : 'no');
      if (!['yes', 'true', '1', '-1', 'no', 'false', '0'].contains(one)) {
        continue;
      }
      final ids = way['nodes'] as List;
      final coords = way['geometry'] as List;
      if (ids.length != coords.length) continue;
      int? previous;
      for (var i = 0; i < ids.length; i++) {
        final p = (
          lat: (coords[i]['lat'] as num).toDouble(),
          lon: (coords[i]['lon'] as num).toDouble(),
        );
        if (p.lat < 14.572 ||
            p.lat > 14.593 ||
            p.lon < 120.969 ||
            p.lon > 120.992) {
          previous = null;
          continue;
        }
        final id = ids[i] as int;
        points[id] = p;
        if (previous != null && previous != id) {
          final length = distance(points[previous]!, p);
          void link(int a, int b) => add(
            Road(
              (way: way['id'] as int, from: a, to: b),
              tags['name'] ?? '',
              length,
              controlled: controlled,
              toll: tags['toll'] == 'yes',
              speed: base == 'primary'
                  ? 40
                  : base == 'secondary'
                  ? 30
                  : 20,
            ),
          );
          if (one != '-1') link(previous, id);
          if (['no', '0', 'false', '-1'].contains(one)) link(id, previous);
        }
        previous = id;
      }
    }
  }

  List<Road>? navigate(
    int start,
    int end,
    Rider rider,
    Reviews reviews, {
    Preference preference = Preference.shortest,
    bool avoidTolls = true,
    bool avoidHighways = true,
  }) {
    final now = DateTime.now();
    final path = _search(start, end, preference, (prev, road) {
      if (avoidTolls && road.toll || avoidHighways && road.controlled) {
        return false;
      }
      if (!reviews.permits(road, rider, now)) return false;
      return prev == null || reviews.turnAllowed(prev.key, road.key);
    });
    if (path == null || !reviews.verifies(path, rider, DateTime.now())) {
      return null;
    }
    return path;
  }

  // Connectivity metric only. No unreviewed geometry is returned to the UI.
  double? experimentMeters(int start, int end) {
    final path = _search(
      start,
      end,
      Preference.shortest,
      (_, e) => !e.controlled && !e.toll,
    );
    return path?.fold<double>(0, (total, e) => total + e.meters);
  }

  // Use incoming edges as states so different approaches can have different turns.
  List<Road>? _search(
    int start,
    int end,
    Preference preference,
    bool Function(Road?, Road) allowed,
  ) {
    if (start == end) return null;
    final queue = PriorityQueue<({Road? edge, double cost})>(
      (a, b) => a.cost.compareTo(b.cost),
    );
    final best = <Road?, double>{null: 0};
    final parent = <Road, Road?>{};
    queue.add((edge: null, cost: 0.0));
    while (queue.isNotEmpty) {
      final item = queue.removeFirst();
      final prev = item.edge;
      if (item.cost != best[prev]) continue;
      final node = prev?.key.to ?? start;
      if (node == end) {
        final path = <Road>[];
        for (Road? e = prev; e != null; e = parent[e]) {
          path.add(e);
        }
        return path.reversed.toList();
      }
      for (final road in outgoing[node] ?? const <Road>[]) {
        if (!allowed(prev, road)) continue;
        final cost = item.cost + road.cost(preference);
        if (cost >= (best[road] ?? double.infinity)) continue;
        best[road] = cost;
        parent[road] = prev;
        queue.add((edge: road, cost: cost));
      }
    }
    return null;
  }
}
