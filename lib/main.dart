import 'guidance.dart';

import 'package:flutter/services.dart' show rootBundle;

import 'maps.dart';
import 'where_to.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'account.dart';
import 'area.dart';
import 'ride_view.dart';
import 'trip_router.dart';
import 'routing.dart' as routing;
import 'backup.dart';
import 'lookup.dart';
import 'bike_dialog.dart';
import 'fuel.dart';
import 'garage.dart';

const personal = bool.fromEnvironment('PERSONAL');
const localGarage =
    personal || (!kReleaseMode && bool.fromEnvironment('LOCAL_TEST'));
const accentRed = Color(0xffff4957);
const red = Color(0xffd52531);
const park = LatLng(14.5825, 120.9785);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GalaMoto());
}

Widget galaLogo(double size) => Center(
  child: ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: Image.asset(
      'assets/galamoto.jpeg',
      width: size,
      height: size,
      fit: BoxFit.cover,
      alignment: Alignment.bottomCenter,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    ),
  ),
);

class GalaMoto extends StatefulWidget {
  const GalaMoto({super.key});
  @override
  State<GalaMoto> createState() => _GalaMotoState();
}

class _GalaMotoState extends State<GalaMoto> {
  final account = Account();
  final area = OfflineArea.load();
  Garage? garage;
  String info = 'Your motorcycles, rides and photos stay on this device.';
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (personal || !localGarage) enter(false);
  }

  Future<void> enter(bool interactive) async {
    setState(() => busy = true);
    try {
      final rider = localGarage
          ? await Garage.open('test-only-offline-v1')
          : await account.open(interactive: interactive);
      if (localGarage &&
          rider?.settings['lock'] == true &&
          !await account.unlock()) {
        return;
      }
      garage = rider;
    } catch (_) {
      info = localGarage
          ? 'Could not open local storage. Check free space and device lock.'
          : 'Sign-in unavailable. Check Firebase configuration, your connection and device lock.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accentRed,
      brightness: Brightness.dark,
    ).copyWith(primary: accentRed);
    return MaterialApp(
      title: 'GalaMoto',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme.copyWith(
          surface: const Color(0xff101010),
          onPrimary: Colors.white,
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.black,
          indicatorColor: red,
        ),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.black),
        scaffoldBackgroundColor: const Color(0xff050505),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: red,
            foregroundColor: Colors.white,
            minimumSize: const Size(96, 54),
          ),
        ),
        inputDecorationTheme: const InputDecorationThemeData(
          border: OutlineInputBorder(),
        ),
      ),
      home: garage == null
          ? Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      galaLogo(104),
                      const SizedBox(height: 16),
                      const Text(
                        'GalaMoto',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(info, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      const Text(
                        'GPS measures rides and tags stops. Camera access is used for private memories. Permissions are requested when needed.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      FilledButton(
                        onPressed: busy ? null : () => enter(true),
                        child: Text(
                          busy
                              ? 'Opening…'
                              : localGarage
                              ? 'Open my garage'
                              : 'Continue with Google',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : Dashboard(
              garage: garage!,
              account: account,
              area: area,
              leave: () => setState(() => garage = null),
            ),
    );
  }
}

class Dashboard extends StatefulWidget {
  final Garage garage;
  final Account account;
  final Future<OfflineArea> area;
  final VoidCallback leave;
  const Dashboard({
    super.key,
    required this.garage,
    required this.account,
    required this.area,
    required this.leave,
  });
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  Garage get db => widget.garage;
  Bike? get bike => db.active;
  RecordMap get prefs => db.settings;
  int tab = 0;
  int memoriesMode = 0;
  MapLibreMapController? map;

  String status = '';
  final stops = <String>[];
  StreamSubscription<Position>? gps;
  final speech = FlutterTts();
  final track = <List<double>>[];
  Position? last;
  bool moving = false, working = false, warned = false;
  double speed = 0, km = 0;
  DateTime? started;
  bool get riding => started != null;
  bool simulation = false;
  Timer? watchdog;
  DateTime? lastGood;
  bool outside = false;
  OfflineArea? rideArea;
  Guidance? guidance;
  void pauseGuidance() {
    if (guidance?.route != null) {
      unawaited(speech.stop());
    }
    guidance?.pause();
  }

  void lostFix() {
    if (!mounted || !riding || simulation) return;
    pauseGuidance();
    setState(() {
      speed = 0;
      moving = false;
      last = null;
      status = 'GPS lost · Distance paused';
    });
  }

  Future<void> simulate() async {
    rideArea = await widget.area;
    simulation = true;
    here = null;
    gpsLabel = "Tap to use GPS";
    expiry?.cancel();
    started = DateTime.now();
  }

  Future<void> finishRide() async {
    if (simulation) {
      await speech.stop();
      simulation = false;
      started = null;
    } else {
      await end();
    }
  }

  void demoSpeak(String text) {
    if (prefs['voice'] != false) {
      unawaited(announce(text, text, text));
    }
  }

  String get recording => prefs['recording'] ?? 'Off';
  String get language => prefs['language'] ?? 'Automatic';
  String phrase(String en, String fil, String mix) {
    final lang = language == 'Automatic'
        ? PlatformDispatcher.instance.locale.languageCode
        : language;
    if (lang == 'Filipino' || lang == 'fil' || lang == 'tl') return fil;
    return lang == 'Taglish' ? mix : en;
  }

  @override
  void dispose() {
    expiry?.cancel();
    watchdog?.cancel();
    gps?.cancel();
    speech.stop();
    WakelockPlus.disable();
    super.dispose();
  }

  void message(String value) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
    }
  }

  Future<void> perform(Future<void> Function() task) async {
    if (working) return;
    setState(() => working = true);
    try {
      await task();
    } on FormatException catch (e) {
      message(e.message);
    } catch (_) {
      message('Unable to finish. Check permissions, input and storage.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<bool> confirm(String title, String description, String action) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            content: Text(description),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<Map<String, String>?> form(
    String title,
    Map<String, String> values, {
    Map<String, List<String>> choices = const {},
    Set<String> numbers = const {},
    String action = 'Save',
  }) async {
    final fields = {...values};
    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final name in fields.keys)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: choices.containsKey(name)
                      ? DropdownButtonFormField<String>(
                          initialValue: fields[name],
                          isExpanded: true,
                          decoration: InputDecoration(labelText: name),
                          items: choices[name]!
                              .map(
                                (s) =>
                                    DropdownMenuItem(value: s, child: Text(s)),
                              )
                              .toList(),
                          onChanged: (s) => fields[name] = s!,
                        )
                      : TextFormField(
                          initialValue: fields[name],
                          decoration: InputDecoration(labelText: name),
                          obscureText: name.contains('Password'),
                          keyboardType: numbers.contains(name)
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : TextInputType.text,
                          onChanged: (v) => fields[name] = v.trim(),
                        ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, fields),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  bool get onlineLookup => prefs['lookup'] == true;
  Future<void> editBike([Bike? old]) async {
    final input = await showDialog<({String brand, String model})>(
      context: context,
      builder: (_) => BikeDialog(
        brand: old?.data['brand'] ?? '',
        model: old?.model ?? '',
        online: onlineLookup,
      ),
    );
    if (input == null) return;
    final name = bikeName(input.brand, input.model);
    final same = old != null && keyFor(old.label) == keyFor(name);
    final data = <String, dynamic>{
      'id': newId(),
      'km': 0.0,
      'reserve': 20.0,
      'mode': 'percent',
      'logs': <dynamic>[],
      if (old != null) ...old.data,
      'brand': input.brand,
      'model': input.model,
    };
    if (!same) {
      for (final k in [
        'cc',
        'tank',
        'efficiency',
        'fuel',
        'source',
        'learned',
        'lastFull',
        'partial',
      ]) {
        data.remove(k);
      }
      data['reserve'] = 20.0;
      data['mode'] = 'percent';
    }
    await fillSpecs(data);
    final original = db.state['active'];
    final index = old == null ? db.bikes.length : db.bikes.indexOf(old.data);
    if (old == null) {
      db.bikes.add(data);
    } else {
      db.bikes[index] = data;
    }
    db.state['active'] = data['id'];
    try {
      await db.save();
    } catch (_) {
      db.state['active'] = original;
      if (old == null) {
        db.bikes.removeAt(index);
      } else {
        db.bikes[index] = old.data;
      }
      rethrow;
    }
    message(
      data['cc'] == null
          ? 'Motorcycle saved. Some specs are unavailable.'
          : '$name saved',
    );
  }

  Future<void> fillSpecs(RecordMap data) async {
    final specs = await findSpecs(Bike(data).label, online: onlineLookup);
    for (final entry in specs.entries) {
      data[entry.key] ??= entry.value;
    }
    if (data['tank'] != null &&
        data['fuel'] != null &&
        data['fuel'] > data['tank']) {
      data['fuel'] = null;
    }
  }

  Future<void> retrySpecs() async {
    final current = bike!;
    await fillSpecs(current.data);
    await db.save();
    message(
      current.data['source'] == null
          ? 'No exact match available. Your bike is saved.'
          : 'Catalog checked',
    );
  }

  Future<void> fuelOptions() async {
    final b = bike!;
    final fields = await form(
      'Fuel settings',
      {
        'Current liters': b.data['fuel']?.toString() ?? '',
        'Reserve unit': b.data['mode'],
        'Reserve': b.data['reserve'].toString(),
      },
      numbers: {'Current liters', 'Reserve'},
      choices: {'Reserve unit': Reserve.values.map((v) => v.name).toList()},
    );
    if (fields == null) return;
    final reserve = double.tryParse(fields['Reserve']!);
    final unit = fields['Reserve unit'];
    final limit = switch (unit) {
      'percent' => 100.0,
      'liters' => b.tank ?? 0.0,
      _ => (b.tank ?? 0) * (b.efficiency ?? 0),
    };
    if (reserve == null ||
        !reserve.isFinite ||
        reserve < 0 ||
        reserve > limit) {
      throw const FormatException(
        'Choose a valid reserve. Use percent when specs are pending.',
      );
    }
    if (fields['Current liters']!.isNotEmpty) {
      final liters = double.tryParse(fields['Current liters']!);
      if (liters == null) {
        throw const FormatException('Enter a valid fuel level.');
      }
      if (liters != b.data['fuel']) b.setLevel(liters);
    }
    b.data['mode'] = unit;
    b.data['reserve'] = reserve;
    await db.save();
  }

  Future<void> refuel() async {
    final f = await form(
      'Log fuel',
      {'Liters': '', 'Type': 'Partial'},
      numbers: {'Liters'},
      choices: {
        'Type': ['Partial', 'Full tank'],
      },
    );
    if (f == null) return;
    bike!.refuel(double.parse(f['Liters']!), f['Type'] == 'Full tank');
    await db.save();
  }

  Future<bool> locationAllowed() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    return p == LocationPermission.whileInUse || p == LocationPermission.always;
  }

  Future<Position?> position() async {
    if (!await locationAllowed()) return null;
    try {
      final fix = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 14),
        ),
      );
      return fix.accuracy > 0 && fix.accuracy < 50 ? fix : null;
    } on TimeoutException {
      return null;
    }
  }

  routing.Point? here;
  bool focusDestination = false, locating = false;
  int revision = 0;
  String gpsLabel = 'Tap to use GPS';
  Timer? expiry;
  @override
  void initState() {
    super.initState();
    if (personal) {
      widget.area.then((area) {
        if (mounted) searchIndex ??= prepareSearch(area);
      }, onError: (Object _) {});
    }
    unawaited(locate(automatic: true));
  }

  Future<void> locate({bool automatic = false}) async {
    if (locating || riding) return;
    setState(() {
      locating = true;
      if (!automatic) {
        focusDestination = false;
        revision++;
      }
      gpsLabel = 'Finding your location…';
    });
    try {
      final access = await Geolocator.checkPermission();
      if (automatic &&
          access != LocationPermission.whileInUse &&
          access != LocationPermission.always) {
        gpsLabel = 'Tap to use GPS';
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        here = null;
        gpsLabel = 'Turn on phone location, then retry';
        return;
      }
      final p = await position();
      if (!mounted || riding) return;
      if (p == null ||
          DateTime.now().difference(p.timestamp).abs() >
              const Duration(seconds: 30)) {
        here = null;
        final perm = await Geolocator.checkPermission();
        gpsLabel = perm == LocationPermission.deniedForever
            ? 'Allow location in Android settings'
            : perm == LocationPermission.denied
            ? 'Location denied · Tap to retry'
            : 'Weak GPS · Tap to retry';
        return;
      }
      here = (lat: p.latitude, lon: p.longitude);
      gpsLabel = 'GPS snapshot · ±${p.accuracy.round()} m';
      expiry?.cancel();
      expiry = Timer(const Duration(seconds: 60), () {
        if (mounted) {
          setState(() {
            here = null;
            gpsLabel = 'GPS expired · Tap to refresh';
          });
          if (tab < 2 &&
              !riding &&
              ModalRoute.of(context)?.isCurrent == true &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed) {
            unawaited(locate(automatic: true));
          }
        }
      });
    } catch (_) {
      here = null;
      gpsLabel = 'GPS unavailable · Tap to retry';
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  routing.Point? destination(OfflineArea area) {
    if (stops.isEmpty) return null;
    final label = stops.last;
    if (label == 'Trece Martires, Cavite') return trecePoint;
    final ids = area.streets.names[label];
    if (ids != null && ids.isNotEmpty) return area.streets.points[ids.first];
    return area.metro.point(label) ?? coordinates(label);
  }

  void selectPin(String name, {bool add = false}) {
    setState(() {
      if (!add && stops.isNotEmpty) stops.removeLast();
      stops.add(name);
      focusDestination = true;
      revision++;
    });
  }

  Future<void> announce(String en, String fil, String mix) async {
    if (prefs['voice'] == false) return;
    final choice =
        prefs['voiceLanguage'] == null || prefs['voiceLanguage'] == 'Automatic'
        ? language
        : prefs['voiceLanguage'];
    final filipino = ['Filipino', 'Taglish', 'fil', 'tl'].contains(choice);
    final locale = filipino ? 'fil-PH' : 'en-US';
    try {
      if (await speech.isLanguageAvailable(locale) == true) {
        await speech.setLanguage(locale);
        await speech.speak(
          choice == 'Taglish'
              ? mix
              : filipino
              ? fil
              : en,
        );
      }
    } on Exception {
      message('Voice unavailable. Check offline voices in Android settings.');
    }
  }

  Future<void> start() async {
    if (bike == null || riding || stops.isEmpty || locating) return;
    final selected = stops.last;
    final activeId = bike!.id;
    if (!await locationAllowed()) {
      message('Enable location to measure your ride.');
      return;
    }
    rideArea = await widget.area;
    guidance = null;
    final target = destination(rideArea!);
    if (target == null || stops.isEmpty || stops.last != selected) {
      message('Choose a destination on the map first.');
      return;
    }
    final network = TreceNetwork.load(
      await rootBundle.loadString('assets/trece_reviews.json'),
    );
    if (network != null && stops.length == 1) {
      guidance = Guidance(
        network,
        target,
        rideArea!.metro.covers,
        const routing.Rider(0),
      );
    } else {
      if (!mounted ||
          !await confirm(
            'Turn guidance unavailable',
            'Road and turn checks are incomplete for this trip. Free ride tracks GPS only. No directions or rerouting will be provided.',
            'Start GPS tracking',
          )) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => gpsLabel = 'Checking GPS before start…');
    final origin = await position();
    if (!mounted ||
        bike?.id != activeId ||
        stops.isEmpty ||
        stops.last != selected ||
        destination(rideArea!) != target) {
      return;
    }
    if (origin == null ||
        origin.accuracy > 30 ||
        !origin.longitude.isFinite ||
        !origin.latitude.isFinite ||
        DateTime.now().difference(origin.timestamp).abs() >
            const Duration(seconds: 12)) {
      here = null;
      gpsLabel = 'A fresh GPS fix within 30 m is needed. Tap to retry.';
      message('Ride not started. Wait for a stronger GPS signal.');
      return;
    }
    await WakelockPlus.toggle(enable: prefs['awake'] != false);

    moving = false;
    outside = false;
    lastGood = DateTime.now();
    watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (lastGood != null &&
          DateTime.now().difference(lastGood!).inSeconds > 12 &&
          status != 'GPS lost · Distance paused') {
        lostFix();
      }
    });
    here = null;
    gpsLabel = "Tap to use GPS";
    expiry?.cancel();
    started = DateTime.now();
    km = 0;
    speed = 0;
    warned = false;
    track.clear();
    last = origin;
    status = 'GPS tracking · Foreground ride only';
    gps =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
          ),
        ).listen(
          updateRide,
          onError: (Object error) {
            pauseGuidance();
            if (mounted) {
              setState(() {
                last = null;
                moving = false;
                speed = 0;
                status = 'GPS lost · Distance paused';
              });
            }
          },
        );
  }

  void updateRide(Position p) {
    if (!mounted || !riding || simulation) return;
    if (DateTime.now().difference(p.timestamp).inSeconds.abs() > 12 ||
        !p.latitude.isFinite ||
        !p.longitude.isFinite) {
      lostFix();
      return;
    }
    if (last != null && !p.timestamp.isAfter(last!.timestamp)) return;
    if (!p.accuracy.isFinite || p.accuracy <= 0 || p.accuracy > 30) {
      pauseGuidance();
      setState(() {
        last = null;
        moving = false;
        status = 'Weak GPS · Distance paused';
        speed = 0;
      });
      return;
    }
    lastGood = DateTime.now();
    final nowOutside = !rideArea!.metro.covers((
      lat: p.latitude,
      lon: p.longitude,
    ));
    if (nowOutside && !outside) {
      unawaited(
        announce(
          'Outside offline map. No guidance.',
          'Labas sa mapa. Walang gabay.',
          'Outside the map. Walang guidance.',
        ),
      );
    }
    outside = nowOutside;
    final previous = last;
    speed = p.speed.isFinite && p.speed > 0 ? p.speed * 3.6 : 0;
    moving = speed > 5;
    if (previous != null) {
      final dt =
          p.timestamp.difference(previous.timestamp).inMilliseconds / 1000;
      final meters = Geolocator.distanceBetween(
        previous.latitude,
        previous.longitude,
        p.latitude,
        p.longitude,
      );
      if (dt > 0 && dt < 16 && meters / dt < 60 && meters > 2 && moving) {
        km += meters / 1000;
        if (track.isEmpty) {
          track.add([previous.latitude, previous.longitude]);
        }
        track.add([p.latitude, p.longitude]);
        if (recording != 'Full' && track.length > 200) {
          track.removeAt(0);
        }
      }
    }
    last = p;
    final guide = guidance;
    if (guide != null) {
      final hadRoute = guide.route != null;
      guide.update(
        (lat: p.latitude, lon: p.longitude),
        p.accuracy,
        speed > 5 ? p.heading : -1,
      );
      if (hadRoute && guide.route == null) unawaited(speech.stop());
      if (guide.voice != null) demoSpeak(guide.voice!);
    }
    final f = bike!.fuel;
    if (f != null && km >= f.usableKm && !warned) {
      warned = true;
      unawaited(
        announce(
          'Fuel reserve reached',
          'Reserba na ang gasolina',
          'Fuel reserve na',
        ),
      );
    }
    setState(
      () => status = warned
          ? 'Reserve reached · Stop for fuel'
          : 'Ride tracking · No route guidance',
    );
  }

  Future<void> end() async {
    if (moving || !riding) return;
    watchdog?.cancel();
    pauseGuidance();
    guidance = null;
    await gps?.cancel();
    gps = null;
    await WakelockPlus.disable();
    final active = bike!;
    if (recording != 'Off') {
      db.rides.add({
        'id': newId(),
        'bike': active.id,
        'date': started!.toIso8601String(),
        'km': km,
        'minutes': DateTime.now().difference(started!).inMinutes,
        'liters': active.efficiency == null ? null : km / active.efficiency!,
        if (recording == 'Full') 'track': List.of(track),
      });
    }
    active.ride(km);
    stops.clear();
    focusDestination = false;
    revision++;
    started = null;
    track.clear();
    last = null;
    status = 'Ride ended · ${km.toStringAsFixed(1)} km';
    km = 0;
    await db.save();
  }

  Future<void> photo() async {
    if (moving) return;
    final p = await position();
    if (p != null && p.speed > 1.4) {
      message('Stop before taking a photo.');
      return;
    }
    if (p == null &&
        !await confirm(
          'GPS unavailable',
          'Save a memory without coordinates only if stopped?',
          'I am stopped',
        )) {
      return;
    }
    final image = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1920,
      imageQuality: 85,
    );
    if (image == null) return;
    final time = DateTime.now();
    final source = File(image.path);
    try {
      final note = await form('Save memory', {'Title': '', 'Note': ''});
      if (note == null) return;
      final id = newId();
      await source.copy(db.photo(id).path);
      db.memories.add({
        'id': id,
        'bike': bike?.id,
        'date': time.toIso8601String(),
        'title': note['Title'],
        'note': note['Note'],
        if (p != null) 'lat': p.latitude,
        if (p != null) 'lon': p.longitude,
      });
      await db.save();
    } finally {
      if (await source.exists()) await source.delete();
    }
  }

  Future<void> exportData() async {
    final choice = await form(
      'Save a local backup',
      {'Include': 'Everything', 'Password (optional)': ''},
      choices: {
        'Include': [
          'Everything',
          'Motorcycles & fuel',
          'Rides & plans',
          'Memories',
          'Settings',
        ],
      },
      action: 'Prepare',
    );
    if (choice == null) return;
    final selected = switch (choice['Include']) {
      'Motorcycles & fuel' => {'bikes'},
      'Rides & plans' => {'rides', 'plans'},
      'Memories' => {'memories'},
      'Settings' => {'settings'},
      _ => Backup.sections.toSet(),
    };
    final pass = choice['Password (optional)']!;
    final bytes = await Backup.export(db, selected, pass);
    if (!await confirm(
      'Export ${(bytes.length / 1048576).toStringAsFixed(2)} MB?',
      pass.isEmpty
          ? 'Unencrypted. Choose a private local folder.'
          : 'Keep your password safe. Choose a local folder.',
      'Export',
    )) {
      return;
    }
    final file = await FilePicker.saveFile(
      fileName: 'GalaMoto-${newId()}.backup',
      bytes: bytes,
    );
    if (file != null) message('Backup exported');
  }

  Future<void> importData() async {
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final response = await form('Open backup', {
      'Password (optional)': '',
    }, action: 'Preview');
    if (response == null) return;
    final data = await Backup.read(
      await file.readAsBytes(),
      response.values.first,
      db.owner,
    );
    final rows = <String>[];
    for (final k in Backup.sections.where(data.containsKey)) {
      if (k == 'settings') {
        rows.add('Replace settings');
        continue;
      }
      final ids = (db.state[k] as List).map((e) => e['id']).toSet();
      final fresh = (data[k] as List)
          .where((e) => !ids.contains(e['id']))
          .length;
      rows.add('$fresh new $k');
    }
    if (await confirm(
      'Merge backup?',
      '${rows.join('\n')}\nExisting records are kept.',
      'Import',
    )) {
      await Backup.merge(db, data);
      message('Import complete');
    }
  }

  Future<void> removeAccount() async {
    if (await confirm(
      'Back up first?',
      'Save your rides and photos before deletion.',
      'Back up',
    )) {
      await exportData();
      return;
    }
    if (!await confirm(
      localGarage ? 'Delete local garage?' : 'Delete account?',
      'Permanently delete this account and all its private data on this phone? Exported copies are kept.',
      'Delete',
    )) {
      return;
    }
    if (localGarage) {
      await db.erase();
    } else {
      await widget.account.delete(db);
    }
    widget.leave();
  }

  Future<PlaceIndex>? searchIndex;
  Future<PlaceIndex> prepareSearch(OfflineArea area) {
    final atlas = area.metro;
    final input = (
      [
        ('', atlas.streets, atlas.stations),
        for (final l in atlas.layers.entries)
          (l.key, l.value.streets, l.value.stations),
      ],
      {
        for (final e in area.streets.names.entries)
          if (e.value.isNotEmpty) e.key: area.streets.points[e.value.first]!,
      },
    );
    return kDebugMode
        ? Future.value(buildPlaces(input))
        : compute(buildPlaces, input);
  }

  Future<void> pickStop(OfflineArea area, {bool add = false}) async {
    final index = await (searchIndex ??= prepareSearch(area));
    if (!mounted) return;
    final selected = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => WhereTo(index.places, here, index: index),
      ),
    );
    if (mounted && selected != null) selectPin(selected, add: add);
  }

  Widget planner(OfflineArea area) {
    final target = destination(area);
    final covered = here == null || area.metro.covers(here!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            alignment: Alignment.centerLeft,
            backgroundColor: Colors.white,
            foregroundColor: ink,
          ),
          onPressed: working ? null : () => perform(() => pickStop(area)),
          icon: const Icon(Icons.search, size: 26),
          label: Text(
            phrase('Where to?', 'Saan ka pupunta?', 'Saan tayo?'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.my_location, color: Color(0xffff5664)),
          title: const Text('Your location'),
          subtitle: Text(
            covered ? gpsLabel : 'Outside offline coverage · No guidance',
          ),
          trailing: const Icon(Icons.refresh),
          onTap: locating ? null : () => locate(),
        ),
        if (stops.isNotEmpty) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_pin, color: Color(0xffff596a)),
            title: Text(
              stops.last,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              target == null || !area.metro.covers(target)
                  ? 'Map unavailable for this pin'
                  : here == null
                  ? 'Destination preview'
                  : gapLabel(here!, target),
            ),
            onTap: () => setState(() {
              focusDestination = true;
              revision++;
            }),
            trailing: IconButton(
              tooltip: 'Clear destination',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                stops.removeLast();
                focusDestination = stops.isNotEmpty;
                revision++;
              }),
            ),
          ),
          if (bike != null && target != null)
            if (here == null || locating)
              FilledButton.icon(
                onPressed: locating || working
                    ? null
                    : () => perform(() => locate()),
                icon: const Icon(Icons.my_location),
                label: const Text('Use GPS'),
              )
            else
              action(
                phrase('Start ride', 'Simulan ang biyahe', 'Start biyahe'),
                Icons.play_circle_fill,
                start,
              ),
          const Text(
            'Approximate pin · No verified route or turn guidance',
            style: TextStyle(color: Colors.amber),
          ),
        ] else
          const Text('Choose a destination or hold the map to drop a pin.'),
        if (!covered ||
            stops.isNotEmpty && (target == null || !area.metro.covers(target)))
          TextButton(
            onPressed: () => perform(maps),
            child: const Text('Manage offline coverage'),
          ),
      ],
    );
  }

  Future<void> savePlan() async {
    final name = await form('Save itinerary', {'Name': stops.last});
    if (name == null || name['Name']!.isEmpty) return;
    db.plans.add({
      'id': newId(),
      'name': name['Name'],
      'stops': List.of(stops),
      'bike': bike?.id,
    });
    await db.save();
  }

  Widget action(String text, IconData icon, Future<void> Function() work) =>
      FilledButton.icon(
        onPressed: working ? null : () => perform(work),
        icon: Icon(icon),
        label: Text(text),
      );
  Widget title(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 23),
    ),
  );
  Widget setting(String label, String key, List<String> values) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$key-${prefs[key]}'),
        initialValue: prefs[key] ?? values.first,
        decoration: InputDecoration(labelText: label),
        items: values
            .map((v) => DropdownMenuItem(value: v, child: Text(v)))
            .toList(),
        onChanged: (v) => perform(() async {
          prefs[key] = v;
          await db.save();
        }),
      );
  Widget toggle(String label, String key, {bool initial = false}) =>
      SwitchListTile(
        title: Text(label),
        value: prefs[key] ?? initial,
        onChanged: (v) => perform(() async {
          if (key == 'lock' && !await widget.account.unlock()) return;
          prefs[key] = v;
          await db.save();
        }),
      );
  Widget mapPanel(OfflineArea area) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .34,
      child: MapLibreMap(
        key: ValueKey('map-$tab-$memoriesMode'),
        styleString: area.style,
        initialCameraPosition: const CameraPosition(target: park, zoom: 14.8),
        rotateGesturesEnabled: false,
        tiltGesturesEnabled: false,
        onMapCreated: (c) {
          map = c;
        },
        onStyleLoadedCallback: () async {
          if (!mounted) return;

          if (tab == 3) {
            for (final item in db.memories) {
              if (item['lat'] != null) {
                await map?.addCircle(
                  CircleOptions(
                    geometry: LatLng(item['lat'], item['lon']),
                    circleRadius: 7,
                    circleColor: '#c91621',
                  ),
                );
              }
            }
          }
        },
      ),
    );
  }

  Widget fuelCard(Bike b) {
    final f = b.fuel;
    final usable = f == null
        ? null
        : (f.usableKm - km).clamp(0.0, double.infinity);
    final source = Uri.tryParse(b.data['source'] ?? '')?.host;
    final details = [
      if (b.data['cc'] != null) "${b.data['cc']} cc",
      if (b.tank != null) "${b.tank} L tank",
      if (b.efficiency != null) "${b.efficiency!.toStringAsFixed(1)} km/L",
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              b.label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
            if (details.isNotEmpty) Text(details.join(' · ')),
            if (source != null && source.isNotEmpty)
              Text('Reference · $source'),
            if (b.data['learned'] == true)
              const Text('Efficiency learned from refuels'),
            if (f != null) ...[
              Text(
                '${usable!.floor()} km',
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                'Estimated range before reserve · ${f.afterRide(km).toStringAsFixed(2)} L left',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(
                  value: f.afterRide(km) / f.tank,
                  minHeight: 9,
                  color: usable == 0 ? Colors.amber : Colors.tealAccent,
                ),
              ),
            ] else if (b.tank == null)
              const Text('Tank capacity unavailable · Range pending')
            else if (b.efficiency == null)
              const Text('Range pending · Learning from full refuels')
            else
              const Text('Range pending · Log a full tank or set current fuel'),
            Text(
              '${(b.km + km).toStringAsFixed(1)} km · Expressways locked',
              style: const TextStyle(color: Colors.amber),
            ),
          ],
        ),
      ),
    );
  }

  Widget cockpit(Bike b) {
    Widget stat(String label, String value) => Expanded(
      child: Column(
        children: [
          FittedBox(
            child: Text(
              value,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xffe1dada),
              fontSize: 11,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xff582128)),
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff320e14), Color(0xff080808)],
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.two_wheeler, color: accentRed, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  b.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => tab = 2),
                child: const Text('Change'),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              stat('KM', b.km.toStringAsFixed(1)),
              stat('FUEL L', b.fuel?.afterRide(0).toStringAsFixed(1) ?? '—'),
              stat('RANGE KM', b.fuel?.usableKm.floor().toString() ?? '—'),
            ],
          ),
          const SizedBox(height: 14),
          if (b.fuel != null)
            LinearProgressIndicator(
              value: (b.fuel!.afterRide(0) / b.fuel!.tank).clamp(0, 1),
              color: accentRed,
              minHeight: 5,
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> home() => [
    if (riding)
      Text(
        '${speed.round()} km/h   ${km.toStringAsFixed(1)} km',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 29),
      ),
    if (status.startsWith('Ride ended')) Text(status),
    if (bike != null) cockpit(bike!),
    if (bike == null)
      action('Add motorcycle', Icons.two_wheeler, () => editBike())
    else if (!riding) ...[
      const Text(
        'Foreground tracking only. Keep the app open. No turn guidance.',
      ),
      OutlinedButton.icon(
        onPressed: working ? null : () => perform(refuel),
        icon: const Icon(Icons.local_gas_station),
        label: const Text('Log fuel'),
      ),
    ] else if (!moving)
      action('End ride', Icons.stop, end),
    if (!moving)
      OutlinedButton.icon(
        onPressed: working ? null : () => perform(photo),
        icon: const Icon(Icons.camera_alt),
        label: const Text('Capture stop'),
      ),
  ];
  Widget routeCheck(OfflineArea area) {
    final graph = area.streets;
    final nodes = <int>[];
    for (final stop in stops) {
      final choices = graph.names[stop];
      if (choices == null || choices.isEmpty) {
        return const Text(
          'Map-only coverage. Turn restrictions unavailable for these stops.',
        );
      }
      nodes.add(choices.first);
    }
    // The street extract has no trusted turn reviews. Never infer clearance.
    final rules = area.reviews;
    if (rules == null) {
      final gap = List.generate(
        nodes.length - 1,
        (i) => routing.distance(
          graph.points[nodes[i]]!,
          graph.points[nodes[i + 1]]!,
        ),
      ).fold<double>(0, (a, b) => a + b);
      return Text(
        '${(gap / 1000).toStringAsFixed(2)} km straight-line between pins · No verified route',
      );
    }
    final rider = routing.Rider((bike?.data['cc'] as num?)?.toInt() ?? 0);
    final options = routing.Preference.values
        .map(
          (mode) => Journey.verified(
            graph,
            nodes,
            rules,
            rider,
            preference: mode,
            avoidHighways: prefs['highways'] != false,
            avoidTolls: prefs['tolls'] != false,
          ),
        )
        .whereType<Journey>()
        .toList();
    return Text(
      options.isEmpty
          ? 'No verified route for these stops'
          : '${options.length} verified routes',
    );
  }

  Future<void> maps() async {
    final area = await widget.area;
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => MapDownloads(area.metro)),
    );
    area.metro.invalidate();
    searchIndex = null;
    revision++;
  }

  List<Widget> navigation(OfflineArea area) => [
    action('Offline maps', Icons.download_for_offline_outlined, maps),
    action('Test offline navigation', Icons.route, simulate),
    const Text(
      'Stationary demo · Fictional streets, turn prompts and rerouting.',
    ),
    title('Plan a ride'),
    const Text(
      'Guidance blocked · Unverified roads and turns. Street pins are approximate. No verified station coverage.',
      style: TextStyle(color: Colors.amber),
    ),
    for (var i = 0; i < stops.length; i++)
      ListTile(
        leading: Text('${i + 1}'),
        title: Text(stops[i]),
        trailing: Wrap(
          children: [
            if (i > 0)
              IconButton(
                icon: const Icon(Icons.arrow_upward),
                onPressed: () => setState(() {
                  final s = stops.removeAt(i);
                  stops.insert(i - 1, s);
                }),
              ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => stops.removeAt(i)),
            ),
          ],
        ),
      ),
    action('Add stop', Icons.add_location_alt, () => pickStop(area, add: true)),
    if (stops.length >= 2) routeCheck(area),
    if (stops.isNotEmpty) ...[
      TextButton(
        onPressed: () => setState(() => stops.add(stops.first)),
        child: const Text('Return to first stop'),
      ),
      action('Save itinerary', Icons.bookmark_add, savePlan),
    ],
    for (final p in db.plans)
      ListTile(
        title: Text(p['name']),
        subtitle: Text(p['stops'].join(' → ')),
        onTap: () => setState(() {
          stops.clear();
          stops.addAll(List<String>.from(p['stops']));
        }),
      ),
  ];
  List<Widget> garage() => [
    title('My garage'),
    for (final item in db.bikes)
      ListTile(
        leading: Icon(
          item['id'] == bike?.id ? Icons.check_circle : Icons.two_wheeler,
        ),
        title: Text(Bike(item).label),
        subtitle: Text(
          item['cc'] == null ? 'Specs pending' : '${item['cc']} cc',
        ),
        onTap: () => perform(() async {
          db.state['active'] = item['id'];
          await db.save();
        }),
        trailing: IconButton(
          icon: const Icon(Icons.edit),
          onPressed: () => perform(() => editBike(Bike(item))),
        ),
      ),
    action('Add motorcycle', Icons.add, () => editBike()),
    if (bike != null) ...[
      fuelCard(bike!),
      action('Log fuel', Icons.local_gas_station, refuel),
      OutlinedButton(
        onPressed: working ? null : () => perform(fuelOptions),
        child: const Text('Fuel level & reserve'),
      ),
      if (bike!.tank == null ||
          bike!.efficiency == null ||
          bike!.data['cc'] == null)
        OutlinedButton(
          onPressed: working ? null : () => perform(retrySpecs),
          child: const Text('Check for specs'),
        ),
      title('Refueling history'),
      for (final log in bike!.logs.reversed)
        ListTile(
          title: Text(
            '${log['liters']} L · ${log['full'] ? 'Full' : 'Partial'}',
          ),
          subtitle: Text(
            '${log['date'].substring(0, 10)} · ${log['km'].round()} km',
          ),
        ),
    ],
  ];
  List<Widget> journal() => [
    SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 0, label: Text('Gallery')),
        ButtonSegment(value: 1, label: Text('Map')),
        ButtonSegment(value: 2, label: Text('Journal')),
      ],
      selected: {memoriesMode},
      onSelectionChanged: (v) => setState(() => memoriesMode = v.first),
    ),
    action('Capture stop', Icons.add_a_photo, photo),
    if (memoriesMode == 2)
      for (final ride in db.rides.reversed.where((r) => r['bike'] == bike?.id))
        ListTile(
          leading: const Icon(Icons.route),
          title: Text(
            '${ride['km'].toStringAsFixed(1)} km · ${ride['minutes']} min',
          ),
          subtitle: Text(
            '${ride['date'].substring(0, 10)} · ${ride['liters']?.toStringAsFixed(2) ?? '—'} L estimated',
          ),
        ),
    if (db.memories.isEmpty)
      const Text('Your private stop photos will appear here.'),
    for (final m in db.memories.reversed)
      Card(
        child: Column(
          children: [
            if (memoriesMode != 1)
              Image.file(db.photo(m['id']), cacheWidth: 900, fit: BoxFit.cover),
            ListTile(
              title: Text(
                m['title'] == '' ? m['date'].substring(0, 10) : m['title'],
              ),
              subtitle: Text('${m['note']}\n${m['date'].substring(0, 16)}'),
              onTap: () => perform(() async {
                final change = await form('Edit memory', {
                  'Title': m['title'],
                  'Note': m['note'],
                });
                if (change == null) return;
                m['title'] = change['Title'];
                m['note'] = change['Note'];
                await db.save();
              }),
            ),
          ],
        ),
      ),
  ];
  List<Widget> settings() => [
    action('Offline maps', Icons.download_for_offline_outlined, maps),
    title('Ride preferences'),
    setting('Recording', 'recording', ['Off', 'Summary', 'Full']),
    setting('Language preview', 'language', [
      'Automatic',
      'English',
      'Filipino',
      'Taglish',
    ]),
    setting('Voice', 'voiceLanguage', [
      'Automatic',
      'English',
      'Filipino',
      'Taglish',
    ]),
    toggle('Voice reminders', 'voice', initial: true),
    toggle('Keep screen on during rides', 'awake', initial: true),
    toggle('Night map during evening rides', 'nightMap', initial: true),
    toggle('Avoid highways', 'highways', initial: true),
    toggle('Avoid tolls', 'tolls', initial: true),
    toggle('Online motorcycle lookup', 'lookup'),
    title('Private data'),
    toggle('Device lock on opening', 'lock'),
    action('Export backup', Icons.file_upload, exportData),
    action('Import backup', Icons.file_download, importData),
    OutlinedButton(
      onPressed: () => perform(() async {
        if (!localGarage) await widget.account.signOut();
        widget.leave();
      }),
      child: const Text(localGarage ? 'Close garage' : 'Sign out'),
    ),
    TextButton(
      onPressed: () => perform(removeAccount),
      child: const Text(localGarage ? 'Delete local garage' : 'Delete account'),
    ),
  ];
  @override
  Widget build(BuildContext context) {
    if (riding) {
      final hour = DateTime.now().hour;
      final range = bike?.fuel?.usableKm;
      return RideView(
        atlas: rideArea!.metro,
        guidance: simulation ? null : guidance,
        targetName: stops.isEmpty ? null : stops.last.split(" · ").first,
        target: simulation ? null : destination(rideArea!),
        fix: last == null ? null : (lat: last!.latitude, lon: last!.longitude),
        heading: last?.heading ?? 0,
        speed: speed,
        km: km,
        range: range == null ? null : range - km,
        status: status,
        moving: moving,
        started: started!,
        demo: simulation,
        night: prefs['nightMap'] != false && (hour < 6 || hour >= 18),
        trace: track,
        finish: () => perform(finishRide),
        speak: demoSpeak,
        camera: last == null ? null : () => perform(photo),
      );
    }
    final showMap = tab < 2 || tab == 3 && memoriesMode == 1;
    return Scaffold(
      appBar: AppBar(
        leading: galaLogo(40),
        title: const Text(
          'GalaMoto',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          if (localGarage && !personal) const Text('LOCAL TEST  '),
          if (tab < 2 && !moving)
            IconButton(
              tooltip: "Offline maps",
              onPressed: working ? null : () => perform(maps),
              icon: const Icon(Icons.download_for_offline_outlined),
            ),
        ],
      ),
      bottomNavigationBar: riding
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() {
                tab = i;
              }),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.navigation_outlined),
                  label: 'Plan',
                ),
                NavigationDestination(
                  icon: Icon(Icons.two_wheeler),
                  label: 'Garage',
                ),
                NavigationDestination(
                  icon: Icon(Icons.photo_library_outlined),
                  label: 'Memories',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  label: 'Settings',
                ),
              ],
            ),
      body: SafeArea(
        child: FutureBuilder<OfflineArea>(
          future: widget.area,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Map data unavailable'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final area = snapshot.requireData;
            return Column(
              children: [
                if (showMap) ...[
                  if (tab < 2)
                    SizedBox(
                      height: MediaQuery.sizeOf(context).height * .26,
                      child: LocalMap(
                        atlas: area.metro,
                        here: here,
                        target: destination(area),
                        focus:
                            (focusDestination ? destination(area) : here) ??
                            here ??
                            destination(area) ??
                            trecePoint,
                        revision: revision,
                        drop: (p) => selectPin(pinLabel(p)),
                        locate: () => locate(),
                      ),
                    )
                  else
                    mapPanel(area),
                  const Text(
                    '© OpenMapTiles · © OpenStreetMap contributors',
                    style: TextStyle(fontSize: 11),
                  ),
                ],
                if (working) const LinearProgressIndicator(),
                Expanded(
                  child: ListView(
                    key: ValueKey(tab),
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (tab < 2) planner(area),
                      for (final row in switch (tab) {
                        0 => home(),
                        1 => navigation(area),
                        2 => garage(),
                        3 => journal(),
                        _ => settings(),
                      })
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: row,
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
