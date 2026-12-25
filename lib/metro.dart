import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart' show compute;

import 'routing.dart';

typedef Station = ({Point point, String name});

class Metro {
  final Map<String, dynamic> index;
  final Map<String, dynamic> streets;
  final List<Station> stations;
  final Uint8List payload;
  Metro(this.index, this.streets, this.stations, this.payload);
  final Map<String, Metro> layers = {};
  Iterable<String> get streetNames sync* {
    for (final layer in layers.entries.where(
      (e) => e.key == 'Trece Martires',
    )) {
      for (final n in layer.value.streets.keys) {
        yield '$n · ${layer.key}';
      }
    }
    yield* streets.keys;
    for (final entry in layers.entries) {
      if (entry.key == 'Trece Martires') continue;
      for (final name in entry.value.streets.keys) {
        yield '$name · ${entry.key}';
      }
    }
  }

  static Future<Metro> load() async {
    final data = await rootBundle.load('assets/metro.bin');
    return compute(
      decode,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  static Metro decode(Uint8List bytes) {
    final length = ByteData.sublistView(bytes).getUint32(0, Endian.little);
    final header = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 4, length + 4)),
    );
    final stations = <Station>[
      for (final s in header['stations'])
        (
          name: s[0] as String,
          point: (lat: (s[2] as num).toDouble(), lon: (s[1] as num).toDouble()),
        ),
    ];
    return Metro(
      header['index'],
      header['streets'],
      stations,
      Uint8List.sublistView(bytes, length + 4),
    );
  }

  Point? point(String name) {
    for (final entry in layers.entries) {
      final suffix = ' · ${entry.key}';
      if (name.endsWith(suffix)) {
        return entry.value.point(
          name.substring(0, name.length - suffix.length),
        );
      }
    }
    final pair = streets[name];
    if (pair == null) return null;
    return (lat: pair[1] / 100000 as double, lon: pair[0] / 100000 as double);
  }

  String cell(Point p) => '${(p.lon * 100).floor()},${(p.lat * 100).floor()}';
  bool covers(Point p) =>
      index.containsKey(cell(p)) ||
      layers.values.any((layer) => layer.covers(p));
  List<Station> nearby(Point p) {
    final near = {
      ...stations,
      for (final layer in layers.values) ...layer.stations,
    }.where((item) => distance(item.point, p) < 2500).toList();
    near.sort((a, b) => distance(a.point, p).compareTo(distance(b.point, p)));
    return near;
  }

  List<List<dynamic>> roads(Point p) {
    final lines = <List<dynamic>>[];
    final x = (p.lon * 100).floor(), y = (p.lat * 100).floor();
    for (int i = x - 1; i <= x + 1; i++) {
      for (int j = y - 1; j <= y + 1; j++) {
        final key = '$i,$j';
        final phone = layers.entries.where(
          (e) =>
              e.key.endsWith(" online map") && e.value.index.containsKey(key),
        );
        final source = phone.isNotEmpty
            ? phone.first.value
            : index.containsKey(key)
            ? this
            : layers.values.firstWhere(
                (l) => l.index.containsKey(key),
                orElse: () => this,
              );
        final bounds = source.index[key];
        if (bounds == null) continue;
        final offset = bounds[0] as int;
        final length = bounds[1] as int;
        final tile = Uint8List.sublistView(
          source.payload,
          offset,
          offset + length,
        );
        lines.addAll(
          (jsonDecode(utf8.decode(gzip.decode(tile))) as List)
              .cast<List<dynamic>>(),
        );
      }
    }
    return lines;
  }
}
