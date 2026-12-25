import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;

import 'dart:math' as m;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:vector_tile/vector_tile.dart';

import 'metro.dart';

// Display-only OpenMapTiles. Never use this data as an access or turn review.
class PhoneMap {
  static const scale = 16384;
  final HttpClient client = HttpClient()
    ..userAgent = 'GalaMoto/0.2.6 Android (personal offline area downloader)'
    ..connectionTimeout = const Duration(seconds: 10);
  int budget = 49000000;
  String? pattern;
  Future<Uint8List> get(Uri uri) async {
    if (uri.scheme != 'https' || uri.host != 'tiles.openfreemap.org') {
      throw const FormatException('Invalid map source');
    }
    final req = await client.getUrl(uri);
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 18));
    if (res.statusCode != 200) {
      throw HttpException('Map service returned ${res.statusCode}');
    }
    final b = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 15))) {
      budget -= chunk.length;
      if (budget < 0 || b.length + chunk.length > 6000000) {
        throw const FormatException('Map too large. Select fewer sections.');
      }
      b.add(chunk);
    }
    return b.takeBytes();
  }

  static int row(double lat) =>
      (scale * (1 - m.log(m.tan(m.pi / 4 + lat * m.pi / 360)) / m.pi) / 2)
          .floor();
  static int col(double lon) => ((lon + 180) * scale / 360).floor();
  static List<(int, int)> tiles(String code) {
    final west = 120.67 + .08 * (code.codeUnitAt(1) - 49),
        south = 14.40 - .08 * (code.codeUnitAt(0) - 65);
    return [
      for (int x = col(west); x <= col(west + .08); x++)
        for (int y = row(south + .08); y <= row(south); y++) (x, y),
    ];
  }

  Future<Uint8List> fetch(String code, void Function(double) progress) async {
    pattern ??=
        (jsonDecode(
                      utf8.decode(
                        await get(
                          Uri.https('tiles.openfreemap.org', '/planet'),
                        ),
                      ),
                    )['tiles']
                    as List)
                .first
            as String;
    final list = tiles(code);
    final blocks = <(int, int, Uint8List)>[];
    for (final (x, y) in list) {
      final url = pattern!
          .replaceAll('{z}', '14')
          .replaceAll('{x}', '$x')
          .replaceAll('{y}', '$y');
      blocks.add((x, y, await get(Uri.parse(url))));
      progress(blocks.length / list.length);
    }
    return compute(pack, (code, blocks));
  }

  static Future<Uint8List> pack(
    (String, List<(int, int, Uint8List)>) input,
  ) async {
    final (code, tiles) = input;
    final west = 12067 + 8 * (code.codeUnitAt(1) - 49),
        south = 1440 - 8 * (code.codeUnitAt(0) - 65);
    bool inside(int x, int y) =>
        x >= west && x < west + 8 && y >= south && y < south + 8;
    final cells = <String, List<List<dynamic>>>{},
        names = <String, List<int>>{},
        fuel = <String, List<dynamic>>{};
    for (final (x, y, data) in tiles) {
      final tile = VectorTile.fromBytes(bytes: data);
      for (final layer in tile.layers) {
        if (!const {
          'transportation',
          'transportation_name',
          'poi',
        }.contains(layer.name)) {
          continue;
        }
        (int, int) point(List<int> v) {
          final lon = (x + v[0] / layer.extent) * 360 / scale - 180;
          final lat =
              m.atan(
                    m.exp(m.pi * (1 - 2 * (y + v[1] / layer.extent) / scale)),
                  ) *
                  360 /
                  m.pi -
              90;
          return ((lon * 100000).round(), (lat * 100000).round());
        }

        for (final f in layer.features) {
          final tags = f.decodeProperties();
          final name = tags['name']?.value.toString() ?? '';
          final kind = tags['class']?.value.toString();
          if (layer.name == 'poi') {
            if ((kind == 'fuel' || tags['subclass']?.value == 'fuel') &&
                f.type == VectorTileGeomType.POINT) {
              for (final v in f.decodePoint()) {
                final (a, b) = point(v);
                if (inside(a ~/ 1000, b ~/ 1000)) {
                  fuel['$a,$b'] = [
                    name.isEmpty ? 'Fuel station' : name,
                    a / 100000,
                    b / 100000,
                  ];
                }
              }
            }
            continue;
          }
          if (f.type != VectorTileGeomType.LINESTRING) continue;
          final level = const {
            'motorway': 4,
            'trunk': 4,
            'primary': 3,
            'secondary': 3,
            'tertiary': 2,
            'minor': 1,
            'residential': 1,
            'service': 0,
            'unclassified': 1,
          }[kind];
          if (level == null) continue;
          for (final line in f.decodeLineString()) {
            for (int i = 1; i < line.length; i++) {
              final (a, b) = point(line[i - 1]);
              final (c, d) = point(line[i]);
              final u = (a + c) ~/ 2000, v = (b + d) ~/ 2000;
              if (!inside(u, v)) continue;
              if (name.isNotEmpty) {
                names.putIfAbsent(name, () => [(a + c) ~/ 2, (b + d) ~/ 2]);
              }
              if (layer.name == 'transportation' || name.isNotEmpty) {
                (cells['$u,$v'] ??= []).add([level, name, a, b, c, d]);
              }
            }
          }
        }
      }
    }
    if (cells.isEmpty) {
      throw const FormatException(
        'No streets returned. Existing maps retained.',
      );
    }
    final index = <String, List<int>>{};
    final body = BytesBuilder();
    for (final e in cells.entries) {
      final block = gzip.encode(utf8.encode(jsonEncode(e.value)));
      index[e.key] = [body.length, block.length];
      body.add(block);
    }
    final header = utf8.encode(
      jsonEncode({
        'index': index,
        'stations': fuel.values.toList(),
        'streets': names,
        'code': code,
        'date': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    final len = ByteData(4)..setUint32(0, header.length, Endian.little);
    final bytes = Uint8List.fromList([
      ...len.buffer.asUint8List(),
      ...header,
      ...body.takeBytes(),
    ]);
    return Uint8List.fromList([
      ...(await Sha256().hash(bytes)).bytes,
      ...bytes,
    ]);
  }

  static Future<Metro> read((String, Uint8List) input) async {
    final (code, bytes) = input;
    if (bytes.length < 36 || bytes.length > 16000000) {
      throw const FormatException('Invalid map size');
    }
    final data = Uint8List.sublistView(bytes, 32);
    if (Hash(bytes.sublist(0, 32)) != await Sha256().hash(data)) {
      throw const FormatException('Download damaged');
    }
    final n = ByteData.sublistView(data).getUint32(0, Endian.little);
    if (jsonDecode(utf8.decode(data.sublist(4, n + 4)))['code'] != code) {
      throw const FormatException('Wrong section');
    }
    return Metro.decode(data);
  }
}
