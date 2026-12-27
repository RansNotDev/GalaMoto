import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'metro.dart';
import 'ride_view.dart';
import 'routing.dart';

String pinLabel(Point p, [String name = 'Dropped pin']) =>
    '$name · ${p.lat.toStringAsFixed(6)}, ${p.lon.toStringAsFixed(6)}';

Point? coordinates(String s) {
  final values = s.split(' · ').last.split(',');
  if (values.length != 2) return null;
  final lat = double.tryParse(values.first), lon = double.tryParse(values.last);
  if (lat == null ||
      lon == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      lat.abs() > 90 ||
      lon.abs() > 180) {
    return null;
  }
  return (lat: lat, lon: lon);
}

String gapLabel(Point a, Point b) {
  final m = distance(a, b);
  return '${m < 1000 ? "${m.round()} m" : "${(m / 1000).toStringAsFixed(1)} km"} straight-line';
}

typedef PlaceIndex = ({
  Map<String, Point> places,
  List<String> labels,
  List<String> lower,
});
typedef PlaceInput = (
  List<(String, Map<String, dynamic>, List<Station>)>,
  Map<String, Point>,
);
PlaceIndex buildPlaces(PlaceInput input) {
  final places = <String, Point>{'Trece Martires, Cavite': trecePoint};
  for (final (name, streets, stations) in input.$1) {
    final suffix = name.isEmpty ? '' : ' · $name';
    for (final e in streets.entries) {
      final pair = e.value;
      places['${e.key}$suffix'] = (
        lat: pair[1] / 100000 as double,
        lon: pair[0] / 100000 as double,
      );
    }
    for (final station in stations) {
      places[pinLabel(station.point, station.name)] = station.point;
    }
  }
  places.addAll(input.$2);
  final labels = places.keys.toList();
  return (
    places: places,
    labels: labels,
    lower: labels.map((e) => e.toLowerCase()).toList(),
  );
}

class WhereTo extends StatefulWidget {
  final Map<String, Point> places;
  final Point? here;
  final PlaceIndex? index;
  const WhereTo(this.places, this.here, {super.key, this.index});
  @override
  State<WhereTo> createState() => _Search();
}

List<String> photonResults(String body) {
  final data = jsonDecode(body);
  final found = <String>{};
  for (final item in data['features']) {
    final props = item['properties'];
    if (props['countrycode']?.toString().toUpperCase() != 'PH') continue;
    final xy = item['geometry']['coordinates'];
    final point = coordinates('${xy[1]},${xy[0]}');
    final name = {
      props['name'],
      props['street'],
      props['city'],
      props['state'],
    }.whereType<String>().join(', ');
    if (point != null && name.isNotEmpty) found.add(pinLabel(point, name));
  }
  return found.toList();
}

class _Search extends State<WhereTo> {
  bool loading = false;
  List<String> online = [];
  String info = '';
  Future<void> searchOnline() async {
    final term = query;
    FocusScope.of(context).unfocus();
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Search online?'),
        content: Text(
          'Send “$term” to Photon by Komoot. Uses internet, including mobile data when connected. GPS and trip records stay on this phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Search'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      loading = true;
      info = 'Searching…';
    });
    final client = HttpClient()..userAgent = 'GalaMoto/1.0 Android personal';
    try {
      final req = await client
          .getUrl(
            Uri.https('photon.komoot.io', '/api/', {
              'q': term,
              'limit': '8',
              'lat': '14.28222',
              'lon': '120.8684',
              'bbox': '116,4,127,22',
            }),
          )
          .timeout(const Duration(seconds: 6));
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) throw const HttpException('Search failed');
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
      if (mounted && term == query) {
        online = photonResults(body);
        info = online.isEmpty
            ? 'No online matches · Showing offline results'
            : 'Photon · © OpenStreetMap contributors';
      }
    } catch (_) {
      if (mounted && term == query) {
        info = 'Online search unavailable · Offline results below';
      }
    } finally {
      client.close(force: true);
      if (mounted) setState(() => loading = false);
    }
  }

  late final labels = widget.index?.labels ?? widget.places.keys.toList();
  late final lower =
      widget.index?.lower ?? labels.map((s) => s.toLowerCase()).toList();
  List<String> results = [];
  String query = '';
  @override
  void initState() {
    super.initState();
    filter('');
  }

  void filter(String text) {
    online = [];
    info = '';
    query = text.trim().toLowerCase();
    final terms = query.split(RegExp(r'\s+'));
    final groups = List.generate(8, (_) => <String>[]);
    final exact = <String>[];
    final pin = coordinates(query);
    if (pin != null) exact.add(pinLabel(pin));
    for (int i = 0; i < labels.length; i++) {
      final text = lower[i];
      if (text == query) {
        exact.add(labels[i]);
        continue;
      }
      final prefix = text.startsWith(query);
      if (!prefix && !terms.every(text.contains)) continue;
      final rank = text.contains('trece martires')
          ? 0
          : text.contains('cavite')
          ? 1
          : text.contains('calabarzon')
          ? 2
          : 3;
      groups[(prefix ? 0 : 4) + rank].add(labels[i]);
    }
    results = [...exact, for (final g in groups) ...g];
  }

  @override
  Widget build(BuildContext context) {
    final visible = online.isEmpty ? results : [...online, ...results];
    return Scaffold(
      appBar: AppBar(title: const Text('Where to?')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Street, fuel station or coordinates',
                ),
                onChanged: (s) => setState(() => filter(s)),
              ),
            ),
            if (query.length >= 2 && coordinates(query) == null)
              TextButton.icon(
                onPressed: loading ? null : searchOnline,
                icon: const Icon(Icons.public),
                label: const Text('Search online'),
              ),
            Text(
              info.isEmpty
                  ? 'Offline results · Street pins are approximate'
                  : info,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Expanded(
              child: visible.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No offline match. Try another street or hold the map to drop a pin.',
                        ),
                      ),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      key: ValueKey(query),
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final label = visible[i],
                            p = widget.places[label] ?? coordinates(label)!;
                        return ListTile(
                          leading: Icon(
                            i < online.length
                                ? Icons.public
                                : Icons.place_outlined,
                          ),
                          title: Text(label),
                          subtitle: widget.here == null
                              ? null
                              : Text(gapLabel(widget.here!, p)),
                          onTap: () => Navigator.pop(context, label),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class LocalMap extends StatefulWidget {
  final Metro atlas;
  final Point? here, target;
  final Point focus;
  final int revision;
  final ValueChanged<Point> drop;
  final VoidCallback locate;
  const LocalMap({
    super.key,
    required this.atlas,
    required this.here,
    required this.target,
    required this.focus,
    required this.revision,
    required this.drop,
    required this.locate,
  });
  @override
  State<LocalMap> createState() => _LocalMap();
}

class _LocalMap extends State<LocalMap> {
  late Point center = widget.focus;
  double zoom = .68, base = .68;
  double get xUnit => 111195 * zoom * math.cos(center.lat * math.pi / 180);
  Point offset(Offset d) => (
    lat: (center.lat - d.dy / (111195 * zoom)).clamp(-85.0, 85.0),
    lon: (center.lon + d.dx / xUnit).clamp(-180.0, 180.0),
  );
  Offset doubleTapAt = Offset.zero;

  void transformMap(Offset focal, Offset delta, double next) {
    final anchor = offset(focal - delta);
    zoom = next.clamp(.5, 3.5);
    final lat = (anchor.lat + focal.dy / (111195 * zoom)).clamp(-85.0, 85.0);
    final unit = 111195 * zoom * math.cos(lat * math.pi / 180);
    center = (
      lat: lat,
      lon: (anchor.lon - focal.dx / unit).clamp(-180.0, 180.0),
    );
  }

  String? cell;
  int requestId = 0;
  List<List<dynamic>> lines = [];
  List<Station> stations = [];
  @override
  void didUpdateWidget(LocalMap old) {
    super.didUpdateWidget(old);
    if (widget.revision != old.revision || widget.focus != old.focus) {
      center = widget.focus;
      cell = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.atlas.cell(center);
    if (key != cell) {
      cell = key;
      final request = ++requestId;
      widget.atlas.loadRoads(center).then((data) {
        if (mounted && request == requestId) setState(() => lines = data);
      });
      stations = widget.atlas.nearby(center);
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        final origin = Offset(bounds.maxWidth * .5, bounds.maxHeight * .52);
        Offset project(Point p) =>
            origin +
            Offset(
              (p.lon - center.lon) * xUnit,
              (center.lat - p.lat) * 111195 * zoom,
            );
        final here = widget.here, target = widget.target;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTapDown: (e) => doubleTapAt = e.localPosition,
                onDoubleTap: () => setState(
                  () =>
                      transformMap(doubleTapAt - origin, Offset.zero, zoom * 2),
                ),
                onScaleStart: (_) => base = zoom,
                onScaleUpdate: (e) => setState(
                  () => transformMap(
                    e.localFocalPoint - origin,
                    e.focalPointDelta,
                    base * e.scale,
                  ),
                ),
                onLongPressStart: (e) =>
                    widget.drop(offset(e.localPosition - origin)),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: StreetPainter(
                      center: center,
                      scale: zoom,
                      heading: 0,
                      north: true,
                      night: true,
                      valid: false,
                      lines: lines,
                      stations: stations,
                      training: null,
                      route: null,
                      leg: 0,
                      trace: const [],
                    ),
                  ),
                ),
              ),
            ),
            if (here != null)
              Positioned(
                left: project(here).dx - 12,
                top: project(here).dy - 12,
                child: IgnorePointer(
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: riderRed,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(color: Color(0x44ec2039), spreadRadius: 9),
                      ],
                    ),
                  ),
                ),
              ),
            if (target != null)
              Positioned(
                left: project(target).dx - 20,
                top: project(target).dy - 37,
                child: const IgnorePointer(
                  child: Icon(
                    Icons.location_pin,
                    size: 40,
                    color: Color(0xffca182c),
                  ),
                ),
              ),
            if (!widget.atlas.covers(center) || here == null && target == null)
              Positioned(
                top: 8,
                left: 10,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        !widget.atlas.covers(center)
                            ? 'Outside offline coverage'
                            : 'Map preview · GPS not fixed',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 10,
              bottom: 10,
              child: IconButton.filled(
                tooltip: 'Recenter on your location',
                onPressed: widget.locate,
                icon: const Icon(Icons.my_location),
              ),
            ),
          ],
        );
      },
    );
  }
}
