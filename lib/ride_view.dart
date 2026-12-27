import 'guidance.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'metro.dart';
import 'routing.dart';
import 'trip_router.dart';

const riderRed = Color(0xffec2039);
const trecePoint = (lat: 14.2822208, lon: 120.868397);
const ink = Color(0xff08080a);
const homePoint = (lat: 14.5825, lon: 120.9785);

String? nearStreet(Point p, List<List<dynamic>> roads) {
  double best = 55 * 55;
  String? name;
  final unit = math.cos(p.lat * math.pi / 180) * 1.11195;
  for (final row in roads) {
    if (row[1] == '' || row[0] == 0) continue;
    var x = ((row[2] as num).toDouble() - p.lon * 100000) * unit;
    var y = ((row[3] as num).toDouble() - p.lat * 100000) * 1.11195;
    for (int i = 4; i < row.length; i += 2) {
      final u = ((row[i] as num).toDouble() - p.lon * 100000) * unit;
      final v = ((row[i + 1] as num).toDouble() - p.lat * 100000) * 1.11195;
      final a = u - x, b = v - y;
      final len = a * a + b * b;
      final t = len == 0 ? 0.0 : (-(x * a + y * b) / len).clamp(0.0, 1.0);
      final d = (x + t * a) * (x + t * a) + (y + t * b) * (y + t * b);
      if (d < best) {
        best = d;
        name = row[1];
      }
      x = u;
      y = v;
    }
  }
  return name;
}

// Gradually widen the visible area instead of jumping at 60 km/h.
double rideZoomFactor(double speed) =>
    speed.isFinite ? 1.0 - .28 * ((speed - 40) / 40).clamp(0.0, 1.0) : 1.0;

class RideView extends StatefulWidget {
  final Metro atlas;
  final Point? fix, target;
  final double heading, speed, km;
  final double? range;
  final String status;
  final String? targetName;
  final Guidance? guidance;
  final bool moving, demo, night;
  final DateTime started;
  final VoidCallback finish;
  final VoidCallback? camera;
  final void Function(String) speak;
  final List<List<double>> trace;
  const RideView({
    super.key,
    required this.atlas,
    required this.fix,
    this.targetName,
    this.guidance,
    this.target,
    required this.heading,
    required this.speed,
    required this.km,
    required this.range,
    required this.status,
    required this.moving,
    required this.started,
    required this.finish,
    required this.speak,
    required this.trace,
    this.camera,
    this.demo = false,
    this.night = false,
  });
  @override
  State<RideView> createState() => _RideViewState();
}

class _RideViewState extends State<RideView> {
  Timer? timer;
  DemoGrid? grid;
  Journey? route;
  int leg = 0;
  double travel = 0;
  double zoom = 1;
  bool muted = false;
  bool north = false;
  String tile = '';
  List<List<dynamic>> roads = [];
  List<Station> stations = [];
  double course = 0;
  Point? previous, streetFix;
  String? streetLabel;
  bool get arrived => route != null && leg >= route!.roads.length;
  @override
  void initState() {
    super.initState();
    if (widget.demo) {
      grid = DemoGrid();
      route = grid!.plan(0);
      timer = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => advance(),
      );
    } else {
      loadArea();
      timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void didUpdateWidget(RideView old) {
    super.didUpdateWidget(old);
    if (!widget.demo) loadArea();
  }

  void loadArea() {
    final point = widget.fix ?? previous ?? trecePoint;
    if (widget.fix != null) previous = point;
    if (widget.speed > 5 && widget.heading.isFinite && widget.heading >= 0) {
      course = widget.heading;
    }
    final next = widget.atlas.cell(point);
    if (next == tile) return;
    tile = next;
    widget.atlas.loadRoads(point).then((data) {
      if (mounted && tile == next) {
        setState(() {
          roads = data;
          streetFix = null;
        });
      }
    });
    stations = widget.atlas.nearby(point);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void advance() {
    final path = route!;
    if (arrived) return;
    setState(() {
      travel += 1.8;
      if (travel >= path.roads[leg].meters) {
        travel = 0;
        leg++;
        if (!muted && !arrived) {
          widget.speak(
            'Demo. ${path.instruction(leg)} in ${path.roads[leg].meters.round()} meters.',
          );
        }
      }
    });
  }

  void detour() {
    final here = arrived ? 29 : route!.roads[leg].key.from;
    final options = grid!.graph.outgoing[here]!;
    final missed = options.firstWhere(
      (e) =>
          e.key.to != 29 && (arrived || e.key.to != route!.roads[leg].key.to),
    );
    setState(() {
      route = grid!.plan(missed.key.to);
      travel = 0;
      leg = 0;
    });
    if (!muted) widget.speak('Demo. Route recalculated.');
  }

  Point simulated() {
    final path = route!;
    if (arrived) return path.shape.last;
    final a = path.shape[leg], b = path.shape[leg + 1];
    final t = travel / path.roads[leg].meters;
    return (lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t);
  }

  @override
  Widget build(BuildContext context) {
    final demo = widget.demo;
    final p = demo ? simulated() : widget.fix ?? previous ?? trecePoint;
    final valid = demo || widget.fix != null;
    final covered = demo || widget.atlas.covers(p);
    final guide = widget.guidance;
    final live =
        valid && covered && guide != null && guide.valid && guide.route != null;
    final path = demo ? route : (live && !guide.arrived ? guide.route : null);
    final angle = demo && !arrived
        ? bearing(path!.shape[leg], path.shape[leg + 1])
        : course;
    final instruction = demo
        ? (arrived ? 'Arrived' : path!.instruction(leg))
        : live
        ? (guide.arrived ? 'Arrived' : path!.instruction(0))
        : '';
    final direction = switch (instruction) {
      'Turn left' => Icons.turn_left,
      'Turn right' => Icons.turn_right,
      'Arrived' => Icons.flag_rounded,
      _ => Icons.navigation_rounded,
    };
    final remaining = demo
        ? path!.roads.skip(leg).fold<double>(0, (a, b) => a + b.meters) - travel
        : 0.0;
    final eta = DateTime.now().add(Duration(seconds: (remaining / 18).ceil()));
    final elapsed = DateTime.now().difference(widget.started);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final heading = demo
        ? (arrived
              ? 'Finish'
              : '${(path!.roads[leg].meters - travel).ceil()} m  ·  $instruction')
        : !valid
        ? 'Waiting for GPS'
        : !covered
        ? 'Outside offline map'
        : (widget.range ?? 1) <= 0
        ? 'Fuel reserve reached'
        : live
        ? (guide.arrived
              ? 'Arrived'
              : '${guide.remaining.round()} m · $instruction')
        : widget.targetName ?? 'Free ride';
    final detail = demo
        ? (arrived
              ? 'Test route complete'
              : path!.roads[math.min(leg + 1, path.roads.length - 1)].name)
        : !valid
        ? widget.status
        : !covered
        ? 'No local streets · Guidance unavailable'
        : live
        ? (guide.arrived
              ? 'Destination reached'
              : path!.roads[math.min(1, path.roads.length - 1)].name)
        : guide != null
        ? 'Route unverified · Guidance paused'
        : widget.target == null
        ? 'GPS tracking · No turn guidance'
        : !widget.atlas.covers(widget.target!)
        ? 'Pin outside map · No guidance'
        : '${(distance(p, widget.target!) / 1000).toStringAsFixed(2)} km straight-line · No guidance';
    final double scale =
        zoom * (landscape ? 1.0 : 1.35) * rideZoomFactor(widget.speed);
    if (!demo && valid && covered && streetFix != p) {
      streetFix = p;
      streetLabel = nearStreet(p, roads);
    }
    final roadName = demo || !valid || !covered ? null : streetLabel;
    final stats = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        spacing: 24,
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          metric(
            demo
                ? '${eta.hour.toString().padLeft(2, '0')}:${eta.minute.toString().padLeft(2, '0')}'
                : '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
            demo ? 'ETA' : 'Ride time',
          ),
          metric(
            demo
                ? '${remaining.round()} m'
                : '${widget.km.toStringAsFixed(1)} km',
            demo ? 'Remaining' : 'Distance',
          ),
          if (!demo)
            metric(
              widget.range == null
                  ? '—'
                  : '${math.max(0, widget.range!).floor()} km',
              'Range',
            ),
        ],
      ),
    );
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: ink,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onDoubleTap: () =>
                      setState(() => zoom = zoom >= 2 ? 1 : zoom * 1.5),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: StreetPainter(
                        center: p,
                        target: widget.target,
                        scale: scale,
                        heading: angle,
                        north: north,
                        night: widget.night,
                        valid: valid,
                        lines: roads,
                        stations: stations,
                        training: grid,
                        route: path,
                        leg: leg,
                        trace: widget.trace,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: panel(
                  Row(
                    children: [
                      Icon(
                        !valid || !covered
                            ? Icons.warning_amber_rounded
                            : direction,
                        color: !valid || !covered
                            ? Colors.amber
                            : const Color(0xffff4055),
                        size: 44,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              heading,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (demo)
                        IconButton(
                          onPressed: () => setState(() => muted = !muted),
                          icon: Icon(
                            muted ? Icons.volume_off : Icons.volume_up,
                          ),
                        )
                      else
                        IconButton(
                          tooltip: 'Toggle north up',
                          onPressed: () => setState(() => north = !north),
                          icon: Icon(north ? Icons.north : Icons.explore),
                        ),
                    ],
                  ),
                ),
              ),
              if (!demo && !landscape)
                Positioned(
                  top: 102,
                  left: 14,
                  right: 14,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: ink,
                        border: Border.all(color: riderRed),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        !valid
                            ? 'Map preview · No GPS fix'
                            : !covered
                            ? 'No offline streets'
                            : roadName == null
                            ? 'GPS tracking · No directions'
                            : 'Near $roadName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              if (demo)
                const Positioned(
                  top: 99,
                  left: 12,
                  child: ColoredBox(
                    color: Color(0xff90240e),
                    child: Padding(
                      padding: EdgeInsets.all(6),
                      child: Text(
                        'SIMULATION · Fictional streets',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 12,
                bottom: landscape ? 84 : 163,
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    color: ink,
                    shape: BoxShape.circle,
                    border: Border.all(color: riderRed, width: 4),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: metric(
                        !valid
                            ? '—'
                            : demo
                            ? (arrived ? '0' : '65')
                            : '${widget.speed.round()}',
                        'km/h',
                      ),
                    ),
                  ),
                ),
              ),
              if (!landscape)
                Positioned(
                  right: 12,
                  bottom: 170,
                  child: Column(
                    children: [
                      IconButton.filled(
                        tooltip: 'Zoom in',
                        onPressed: () =>
                            setState(() => zoom = math.min(zoom * 1.4, 4)),
                        icon: const Icon(Icons.add),
                      ),
                      IconButton.filled(
                        tooltip: 'Zoom out',
                        onPressed: () =>
                            setState(() => zoom = math.max(zoom / 1.4, .55)),
                        icon: const Icon(Icons.remove),
                      ),
                    ],
                  ),
                ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: Column(
                  children: [
                    if (!demo)
                      const Align(
                        alignment: Alignment.centerRight,
                        child: ColoredBox(
                          color: ink,
                          child: Text(
                            ' © OpenMapTiles · © OpenStreetMap ',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    panel(
                      Flex(
                        direction: landscape ? Axis.horizontal : Axis.vertical,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (landscape) Expanded(child: stats) else stats,
                          if (!landscape) const SizedBox(height: 8),
                          if (!widget.moving || demo)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (demo)
                                    TextButton(
                                      onPressed: detour,
                                      child: const Text('Miss turn'),
                                    ),
                                  if (!demo && widget.camera != null)
                                    IconButton(
                                      tooltip: 'Capture stop',
                                      onPressed: widget.camera,
                                      icon: const Icon(Icons.photo_camera),
                                    ),
                                  FilledButton(
                                    onPressed: widget.finish,
                                    child: Text(
                                      demo ? 'Exit demo' : 'End ride',
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            const Text(
                              'Tracking',
                              style: TextStyle(color: Color(0xff73e7bc)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget panel(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: ink,
      border: Border.all(color: const Color(0xff73202b)),
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10)],
    ),
    child: child,
  );
  Widget metric(String value, String caption) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
      ),
      Text(
        caption,
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
    ],
  );
}

class StreetPainter extends CustomPainter {
  final Point center;
  final double scale, heading;
  final bool north, night, valid;
  final List<List<dynamic>> lines;
  final List<Station> stations;
  final DemoGrid? training;
  final Journey? route;
  final int leg;
  final List<List<double>> trace;
  final Point? target;
  StreetPainter({
    this.target,
    required this.center,
    required this.scale,
    required this.heading,
    required this.north,
    required this.night,
    required this.valid,
    required this.lines,
    required this.stations,
    required this.training,
    required this.route,
    required this.leg,
    required this.trace,
  });

  @override
  bool shouldRepaint(StreetPainter old) =>
      old.target != target ||
      old.lines != lines ||
      old.center != center ||
      old.heading != heading ||
      old.scale != scale ||
      old.valid != valid ||
      old.north != north ||
      old.night != night ||
      old.leg != leg ||
      old.route != route;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final origin = Offset(
      size.width * .5,
      size.height * (valid && size.height > size.width ? 0.60 : 0.52),
    );
    final radians = north ? 0.0 : -heading * math.pi / 180;
    final cos = math.cos(radians), sin = math.sin(radians);
    final unit = 111195 * scale;
    final lonUnit = unit * math.cos(center.lat * math.pi / 180);
    Offset project(double x, double y) {
      final dx = (x - center.lon) * lonUnit, dy = (center.lat - y) * unit;
      return origin + Offset(dx * cos - dy * sin, dx * sin + dy * cos);
    }

    Offset xy(Point point) => project(point.lon, point.lat);
    canvas.clipRect(bounds);
    canvas.drawColor(
      night ? const Color(0xff18181a) : const Color(0xffdae4e6),
      BlendMode.src,
    );
    final roads = List.generate(5, (_) => Path());
    final labels = <String, Offset>{};
    final region = bounds.inflate(40);
    final radius =
        math.sqrt(size.width * size.width + size.height * size.height) * .65 +
        50;
    final dxLimit = radius / lonUnit * 100000, dyLimit = radius / unit * 100000;
    final cx = center.lon * 100000, cy = center.lat * 100000;
    for (final row in lines) {
      if (row.length == 6) {
        final x = row[2] - cx, y = row[3] - cy;
        if ((x > dxLimit && row[4] - cx > dxLimit) ||
            (x < -dxLimit && row[4] - cx < -dxLimit) ||
            (y > dyLimit && row[5] - cy > dyLimit) ||
            (y < -dyLimit && row[5] - cy < -dyLimit)) {
          continue;
        }
      }
      final level = row[0] as int;
      if (level == 0 && scale < .95) continue;
      final path = roads[level];
      var a = project(row[2] / 100000, row[3] / 100000);
      for (int i = 4; i < row.length; i += 2) {
        final b = project(row[i] / 100000, row[i + 1] / 100000);
        if (region.overlaps(Rect.fromPoints(a, b).inflate(1))) {
          path.moveTo(a.dx, a.dy);
          path.lineTo(b.dx, b.dy);
          if (row[1] != '' && level >= 1 && bounds.contains(a)) {
            labels.putIfAbsent(row[1], () => a);
          }
        }
        a = b;
      }
    }
    if (training != null) {
      for (final edges in training!.graph.outgoing.values) {
        for (final r in edges) {
          final a = xy(training!.graph.points[r.key.from]!);
          final b = xy(training!.graph.points[r.key.to]!);
          final road = roads[r.speed == 45 ? 3 : 1];
          road.moveTo(a.dx, a.dy);
          road.lineTo(b.dx, b.dy);
          if (bounds.contains(a)) labels.putIfAbsent(r.name, () => a);
        }
      }
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (int i = 0; i < roads.length; i++) {
      final width = [2.5, 5.0, 7.0, 10.0, 12.0][i] * (scale * .22 + .78);
      canvas.drawPath(
        roads[i],
        paint
          ..color = night ? const Color(0xff070708) : const Color(0xffb9cacc)
          ..strokeWidth = width + 1.5,
      );
      canvas.drawPath(
        roads[i],
        paint
          ..color = night
              ? const Color(0xff505055)
              : i >= 3
              ? const Color(0xffffefbd)
              : Colors.white
          ..strokeWidth = width,
      );
    }
    final path = Path();
    if (route != null) {
      path.moveTo(origin.dx, origin.dy);
      for (final p in route!.shape.skip(leg + 1)) {
        final o = xy(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        paint
          ..color = Colors.white
          ..strokeWidth = 13,
      );
      canvas.drawPath(
        path,
        paint
          ..color = riderRed
          ..strokeWidth = 9,
      );
      canvas.drawCircle(
        xy(route!.shape.last),
        10,
        Paint()..color = const Color(0xffd52531),
      );
    } else if (trace.isNotEmpty) {
      final recent = trace.skip(math.max(0, trace.length - 500));
      path.addPolygon(recent.map((p) => project(p[1], p[0])).toList(), false);
      canvas.drawPath(
        path,
        paint
          ..color = const Color(0xffbc2537)
          ..strokeWidth = 4,
      );
    }
    final occupied = <Rect>[Rect.fromCircle(center: origin, radius: 38)];
    for (final station in stations) {
      final pos = xy(station.point);
      if (!bounds.contains(pos) || (pos - origin).distance < 38) continue;
      canvas.drawCircle(pos, 13, Paint()..color = const Color(0xff176b56));
      final icon = Icons.local_gas_station;
      final glyph = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            fontSize: 17,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      glyph.paint(canvas, pos - Offset(glyph.width / 2, glyph.height / 2));
      occupied.add(Rect.fromCircle(center: pos, radius: 16));
    }
    for (final entry in labels.entries) {
      if (occupied.length > 24) break;
      if (occupied.any((rect) => rect.inflate(18).contains(entry.value))) {
        continue;
      }
      final label = TextPainter(
        text: TextSpan(
          text: entry.key,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: night ? Colors.white : ink,
            backgroundColor: night
                ? const Color(0xdd182533)
                : const Color(0xdfffffff),
          ),
        ),
        textDirection: TextDirection.ltr,
        ellipsis: '…',
        maxLines: 1,
      )..layout(maxWidth: 165);
      final rect = Rect.fromCenter(
        center: entry.value,
        width: label.width + 6,
        height: label.height + 6,
      );
      if (rect.left < 0 ||
          rect.right > size.width ||
          occupied.any(rect.overlaps)) {
        continue;
      }
      occupied.add(rect);
      label.paint(canvas, rect.topLeft + const Offset(3, 3));
    }
    if (valid && target != null) {
      final pin = xy(target!);
      canvas.drawCircle(pin, 12, Paint()..color = Colors.white);
      canvas.drawCircle(pin, 9, Paint()..color = const Color(0xffcf2030));
    }
    if (valid) {
      canvas.drawCircle(origin, 32, Paint()..color = const Color(0x44ed1731));
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      if (north) canvas.rotate(heading * math.pi / 180);
      final arrow = Path()
        ..moveTo(0, -23)
        ..lineTo(17, 17)
        ..lineTo(0, 10)
        ..lineTo(-17, 17)
        ..close();
      canvas.drawShadow(arrow, Colors.black, 5, true);
      canvas.drawPath(
        arrow,
        paint
          ..color = Colors.white
          ..strokeWidth = 6,
      );
      canvas.drawPath(arrow, Paint()..color = riderRed);
      canvas.restore();
    }
  }
}

class StreetPreview extends StatefulWidget {
  final Metro atlas;
  final Point center;
  final String title;
  const StreetPreview({
    super.key,
    required this.atlas,
    required this.center,
    required this.title,
  });
  @override
  State<StreetPreview> createState() => _StreetPreviewState();
}

class _StreetPreviewState extends State<StreetPreview> {
  late final lines = widget.atlas.roads(widget.center);
  late final stops = widget.atlas.nearby(widget.center);
  double scale = 1;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: StreetPainter(
                      center: widget.center,
                      scale: scale,
                      heading: 0,
                      north: true,
                      night: false,
                      valid: false,
                      lines: lines,
                      stations: stops,
                      training: null,
                      route: null,
                      leg: 0,
                      trace: const [],
                    ),
                  ),
                ),
                const Align(
                  alignment: Alignment(0, .04),
                  child: Icon(
                    Icons.location_pin,
                    color: Color(0xffb61820),
                    size: 36,
                  ),
                ),
                Positioned(
                  right: 12,
                  bottom: 10,
                  child: Column(
                    children: [
                      IconButton.filled(
                        onPressed: () =>
                            setState(() => scale = math.min(4, scale * 1.5)),
                        icon: const Icon(Icons.add),
                      ),
                      IconButton.filled(
                        onPressed: () =>
                            setState(() => scale = math.max(.55, scale / 1.5)),
                        icon: const Icon(Icons.remove),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Text(
            '© OpenMapTiles · © OpenStreetMap contributors',
            style: TextStyle(fontSize: 11),
          ),
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'Nearby fuel · Straight-line distance only. Access and opening hours unverified.',
            ),
          ),
          if (stops.isEmpty) const Text('No mapped stations within 2.5 km'),
          for (final station in stops.take(2))
            ListTile(
              leading: const Icon(Icons.local_gas_station),
              title: Text(
                station.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                '${distance(widget.center, station.point).round()} m',
              ),
            ),
          const SizedBox(height: 10),
        ],
      ),
    ),
  );
}
