import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import 'fuel.dart';
import 'lookup.dart';

typedef RecordMap = Map<String, dynamic>;
String newId() => DateTime.now().microsecondsSinceEpoch.toString();

class Bike {
  final RecordMap data;
  Bike(this.data);
  String get id => data['id'];
  String get model => data['model'];
  double get km => (data['km'] as num).toDouble();
  String get label =>
      data['brand'] == null ? model : bikeName(data['brand'], model);
  double? get efficiency => (data['efficiency'] as num?)?.toDouble();
  double? get tank => (data['tank'] as num?)?.toDouble();
  Fuel? get fuel {
    if (tank == null || efficiency == null || data['fuel'] == null) return null;
    return Fuel(
      tank!,
      (data['fuel'] as num).toDouble(),
      efficiency!,
      reserve: (data['reserve'] as num).toDouble(),
      mode: Reserve.values.byName(data['mode']),
    );
  }

  void setLevel(double value) {
    if (!value.isFinite || value < 0 || (tank != null && value > tank!)) {
      throw const FormatException('Check fuel level.');
    }
    data['fuel'] = value;
    data.remove('lastFull');
    data.remove('partial');
  }

  List get logs => data['logs'];
  void ride(double distance) {
    if (!distance.isFinite || distance < 0) {
      throw const FormatException('Invalid distance');
    }
    final current = data['fuel'];
    if (current != null && distance > 0) {
      data['fuel'] = efficiency == null
          ? null
          : (current - distance / efficiency!).clamp(0.0, double.infinity);
    }
    data['km'] = km + distance;
  }

  void refuel(double liters, bool full) {
    final remaining = data['fuel'];
    final capacity = tank;
    if (!liters.isFinite ||
        liters <= 0 ||
        (capacity != null &&
            (liters > capacity ||
                !full &&
                    remaining != null &&
                    remaining + liters > capacity + .001))) {
      throw const FormatException('Check liters and current fuel.');
    }
    final double total = (data['partial'] ?? 0.0) + liters;
    if (full) {
      final baseline = data['lastFull'];
      if (baseline != null) {
        final double distance = km - baseline;
        final measured = distance / total;
        if (distance >= 20 && measured >= 5 && measured <= 100) {
          final rate = efficiency == null
              ? measured
              : efficiency! * .75 + measured * .25;
          if (data['mode'] != 'kilometers' ||
              capacity == null ||
              rate * capacity >= data['reserve']) {
            data['efficiency'] = rate;
            data['learned'] = true;
          }
        }
      }
      data['lastFull'] = km;
      data['partial'] = 0.0;
      data['fuel'] = capacity;
    } else {
      data['partial'] = total;
      if (remaining != null) {
        data['fuel'] = (remaining + liters).clamp(
          0.0,
          capacity ?? double.infinity,
        );
      }
    }
    logs.add({
      'id': newId(),
      'date': DateTime.now().toIso8601String(),
      'km': km,
      'liters': liters,
      'full': full,
    });
  }
}

class Garage {
  final Directory folder;
  final String owner;
  RecordMap state;
  Garage._(this.folder, this.owner, this.state);
  static Future<Garage> open(String googleId) async {
    final digest = await Sha256().hash(utf8.encode('GalaMoto-v1:$googleId'));
    final owner = base64UrlEncode(digest.bytes);
    return openAt(await getApplicationSupportDirectory(), owner);
  }

  static Future<Garage> openAt(Directory root, String owner) async {
    final dir = await Directory('${root.path}/$owner').create(recursive: true);
    final file = File('${dir.path}/rider.json');
    final RecordMap state = await file.exists()
        ? jsonDecode(await file.readAsString())
        : {
            'bikes': [],
            'rides': [],
            'memories': [],
            'plans': [],
            'settings': <String, dynamic>{},
          };
    return Garage._(dir, owner, state);
  }

  List get bikes => state['bikes'];
  List get rides => state['rides'];
  List get memories => state['memories'];
  List get plans => state['plans'];
  RecordMap get settings => state['settings'];
  Bike? get active {
    if (bikes.isEmpty) return null;
    return Bike(
      bikes.firstWhere(
        (item) => item['id'] == state['active'],
        orElse: () => bikes.first,
      ),
    );
  }

  File photo(String id) {
    if (!RegExp(r'^[0-9]{1,22}$').hasMatch(id)) {
      throw const FormatException('Invalid photo name');
    }
    return File('${folder.path}/$id.jpg');
  }

  Future<void> _pending = Future.value();
  Future<void> save() {
    final snapshot = jsonEncode(state);
    final next = _pending.then((_) async {
      final temp = File('${folder.path}/rider.tmp');
      await temp.writeAsString(snapshot, flush: true);
      await temp.rename('${folder.path}/rider.json');
    });
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> erase() async {
    await _pending;
    if (await folder.exists()) await folder.delete(recursive: true);
  }
}
