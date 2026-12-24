import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'garage.dart';

class Backup {
  static const sections = ['bikes', 'rides', 'plans', 'memories', 'settings'];
  static final cipher = AesGcm.with256bits();
  static Future<SecretKey> key(String password, List<int> salt) => Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);

  static Future<Uint8List> export(
    Garage garage,
    Set<String> selected,
    String password,
  ) async {
    final data = <String, dynamic>{
      'owner': garage.owner,
      for (final k in selected) k: garage.state[k],
    };
    final photos = <String, String>{};
    if (selected.contains('memories')) {
      for (final item in garage.memories) {
        photos[item['id']] = base64Encode(
          await garage.photo(item['id']).readAsBytes(),
        );
      }
    }
    data['photos'] = photos;
    final plain = utf8.encode(jsonEncode(data));
    final envelope = <String, dynamic>{'version': 1};
    if (password.isEmpty) {
      envelope['plain'] = base64Encode(plain);
    } else {
      final rng = Random.secure();
      final salt = List.generate(16, (_) => rng.nextInt(256));
      final box = await cipher.encrypt(
        plain,
        secretKey: await key(password, salt),
      );
      envelope['salt'] = base64Encode(salt);
      envelope['box'] = base64Encode(box.concatenation());
    }
    return utf8.encode(jsonEncode(envelope));
  }

  static Future<RecordMap> read(
    Uint8List bytes,
    String password,
    String owner,
  ) async {
    final envelope = jsonDecode(utf8.decode(bytes));
    if (envelope['version'] != 1) {
      throw const FormatException('Unsupported version');
    }
    final List<int> raw;
    if (envelope['box'] != null) {
      final box = SecretBox.fromConcatenation(
        base64Decode(envelope['box']),
        nonceLength: 12,
        macLength: 16,
      );
      raw = await cipher.decrypt(
        box,
        secretKey: await key(password, base64Decode(envelope['salt'])),
      );
    } else {
      raw = base64Decode(envelope['plain']);
    }
    final RecordMap data = jsonDecode(utf8.decode(raw));
    if (data['owner'] != owner) {
      throw const FormatException('Different rider account');
    }
    for (final section in sections.where((k) => k != 'settings')) {
      for (final row in data[section] ?? []) {
        if (row is! RecordMap || row['id'] is! String) {
          throw const FormatException('Invalid record');
        }
        if (section == 'bikes') {
          final bike = Bike(row);
          if (bike.model.isEmpty ||
              bike.km < 0 ||
              (bike.tank != null && bike.tank! <= 0) ||
              (bike.efficiency != null && bike.efficiency! <= 0) ||
              (bike.fuel?.remaining ?? 0) < 0 ||
              row['logs'] is! List) {
            throw const FormatException('Invalid motorcycle');
          }
        }
      }
    }
    return data;
  }

  static Future<void> merge(Garage garage, RecordMap data) async {
    final previous = garage.state;
    final RecordMap next = jsonDecode(jsonEncode(previous));
    for (final section in sections) {
      if (!data.containsKey(section)) continue;
      if (section == 'settings') {
        next[section] = {
          ...data[section],
          'lock': garage.settings['lock'] == true,
        };
        continue;
      }
      final List existing = next[section];
      final seen = existing.map((e) => e['id']).toSet();
      for (final row in data[section]) {
        if (!seen.add(row['id'])) continue;
        if (section == 'memories') {
          final file = garage.photo(row['id']);
          final bytes = base64Decode(data['photos'][row['id']]);
          await file.writeAsBytes(bytes, flush: true);
        }
        existing.add(row);
      }
    }
    garage.state = next;
    try {
      await garage.save();
    } catch (_) {
      garage.state = previous;
      rethrow;
    }
  }
}
