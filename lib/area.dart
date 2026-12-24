import 'maps.dart';

import 'dart:convert';

import 'package:flutter/services.dart';

import 'routing.dart';
import 'metro.dart';

class OfflineArea {
  final String style;
  final StreetGraph streets;
  final Metro metro;
  final Reviews? reviews;
  OfflineArea(this.style, this.streets, this.metro, {this.reviews});
  static Future<OfflineArea> load() async {
    final raw = await rootBundle.loadString('assets/manila.json');
    final ways = jsonDecode(raw)['elements'] as List;
    final lines = <Map<String, dynamic>>[];
    for (final way in ways) {
      final points = way['geometry'] as List;
      if (points.length < 2) continue;
      lines.add({
        'type': 'Feature',
        'properties': {'kind': way['tags']['highway']},
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final p in points) [p['lon'], p['lat']],
          ],
        },
      });
    }
    final style = jsonEncode({
      'version': 8,
      'sources': {
        'local': {
          'type': 'geojson',
          'data': {'type': 'FeatureCollection', 'features': lines},
        },
      },
      'layers': [
        {
          'id': 'land',
          'type': 'background',
          'paint': {'background-color': '#e7ebed'},
        },
        {
          'id': 'roads',
          'type': 'line',
          'source': 'local',
          'paint': {'line-color': '#81919b', 'line-width': 1.6},
        },
        {
          'id': 'major',
          'type': 'line',
          'source': 'local',
          'filter': ['in', 'kind', 'primary', 'secondary', 'trunk', 'tertiary'],
          'paint': {'line-color': '#243748', 'line-width': 4},
        },
        {
          'id': 'walk',
          'type': 'line',
          'source': 'local',
          'filter': ['in', 'kind', 'footway', 'path', 'steps', 'pedestrian'],
          'paint': {'line-color': '#38836b', 'line-width': 1.8},
        },
      ],
    });
    return OfflineArea(
      style,
      StreetGraph()..importManila(ways),
      await loadMaps(),
    );
  }
}
