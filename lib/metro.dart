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
  late final _fuelGrid = _groupFuel();
  Map<String, List<Station>> _groupFuel() {
    final result = <String, List<Station>>{};
    for (final station in stations) {
      (result[cell(station.point)] ??= []).add(station);
    }
    return result;
  }

  List<Station> nearby(Point p) {
    final near = <Station>{};
    final x = (p.lon * 100).floor(), y = (p.lat * 100).floor();
    for (int i = x - 3; i <= x + 3; i++) {
      for (int j = y - 3; j <= y + 3; j++) {
        final key = '$i,$j';
        for (final layer in [this, ...layers.values]) {
          final items = layer._fuelGrid[key];
          if (items != null) near.addAll(items);
        }
      }
    }
    final sorted = near.where((s) => distance(p, s.point) < 2500).toList();
    sorted.sort((a, b) => distance(p, a.point).compareTo(distance(p, b.point)));
    return sorted;
  }

  final _cache = <String, List<List<dynamic>>>{};
  static Map<String, List<List<dynamic>>> _decodeCells(
    Map<String, Uint8List> tiles,
  ) {
    return tiles.map(
      (k, v) => MapEntry(
        k,
        (jsonDecode(utf8.decode(gzip.decode(v))) as List).cast<List<dynamic>>(),
      ),
    );
  }

  void clearCache() => _cache.clear();
  Map<String, Uint8List> _blocks(Point p) {
    final blocks = <String, Uint8List>{};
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
        blocks[key] = Uint8List.sublistView(
          source.payload,
          offset,
          offset + length,
        );
      }
    }
    return blocks;
  }

  List<List<dynamic>> roads(Point p) =>
      _decodeCells(_blocks(p)).values.expand((rows) => rows).toList();
  int generation = 0;
  void invalidate() {
    generation++;
    clearCache();
  }

  Future<List<List<dynamic>>> loadRoads(Point p) async {
    final stamp = generation;
    final ready = <String, List<List<dynamic>>>{};
    final todo = <String, Uint8List>{};
    for (final entry in _blocks(p).entries) {
      final cached = _cache.remove(entry.key);
      if (cached != null) {
        ready[entry.key] = cached;
        _cache[entry.key] = cached;
      } else {
        todo[entry.key] = Uint8List.fromList(entry.value);
      }
    }
    if (todo.isNotEmpty) {
      final decoded = await compute(_decodeCells, todo);
      if (stamp != generation) return [];
      ready.addAll(decoded);
      _cache.addAll(decoded);
      while (_cache.length > 24) {
        _cache.remove(_cache.keys.first);
      }
    }
    return ready.values.expand((rows) => rows).toList(growable: false);
  }
}
