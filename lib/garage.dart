import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import 'fuel.dart';

typedef RecordMap = Map<String, dynamic>;
String newId() => DateTime.now().microsecondsSinceEpoch.toString();

class Bike {
  final RecordMap data;
  Bike(this.data);
  String get id => data['id'];
  String get model => data['model'];
  double get km => (data['km'] as num).toDouble();
  Fuel get fuel => Fuel(
    data['tank'] * 1.0,
    data['fuel'] * 1.0,
    data['efficiency'] * 1.0,
    reserve: data['reserve'] * 1.0,
    mode: Reserve.values.byName(data['mode']),
  );
  List get logs => data['logs'];
  void ride(double distance) {
    data['fuel'] = fuel.afterRide(distance);
    data['km'] = km + distance;
  }

  void refuel(double liters, bool full) {
    final f = fuel;
    if (!liters.isFinite ||
        liters <= 0 ||
        liters > f.tank ||
        (!full && liters + f.remaining > f.tank + .001)) {
      throw const FormatException('Check liters and current fuel.');
    }
    final total = (data['partial'] ?? 0.0) + liters;
    if (full) {
      if (data['lastFull'] != null) {
        final learned = f.learn(distance: km - data['lastFull'], liters: total);
        if (f.mode != Reserve.kilometers || learned * f.tank >= f.reserve) {
          data['efficiency'] = learned;
        }
      }
      data['lastFull'] = km;
      data['partial'] = 0.0;
    } else {
      data['partial'] = total;
    }
    data['fuel'] = full ? f.tank : (f.remaining + liters).clamp(0.0, f.tank);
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
