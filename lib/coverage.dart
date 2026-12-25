import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'regions.dart';
import 'cavite.dart';

class CavitePicker extends StatefulWidget {
  final Set<String> saved;
  const CavitePicker(this.saved, {super.key});
  @override
  State<CavitePicker> createState() => _Picker();
}

class _Picker extends State<CavitePicker> {
  bool direct = true;
  final chosen = <Region>{};
  late final roads = rootBundle
      .loadString('assets/cavite.json')
      .then((s) => jsonDecode(s) as List);
  @override
  Widget build(BuildContext context) {
    final full = widget.saved.contains('CALABARZON');
    final kb = chosen.fold<int>(0, (a, b) => a + b.size) / 1000;
    return Scaffold(
      appBar: AppBar(title: const Text('Select Cavite coverage')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Trece Martires · C3',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
            ),
            Text('Tap sections. Pinch to zoom. C3 has a built-in fallback.'),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Internet')),
                ButtonSegment(value: false, label: Text('USB')),
              ],
              selected: {direct},
              onSelectionChanged: (v) => setState(() {
                direct = v.first;
                chosen.clear();
              }),
            ),
            Text(
              '${chosen.length} selected · ${direct ? "50 MB maximum" : "${kb.toStringAsFixed(0)} KB"}',
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: InteractiveViewer(
                    maxScale: 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FutureBuilder<List>(
                          future: roads,
                          builder: (context, s) =>
                              CustomPaint(painter: _Roads(s.data ?? const [])),
                        ),
                        for (final r in cavite)
                          cell(
                            r,
                            direct
                                ? widget.saved.contains('${r.name} online map')
                                : full ||
                                      r.detail == 'C3' ||
                                      widget.saved.contains(r.name),
                          ),
                        const _Place(.50, .49, 'Trece'),
                        const _Place(.86, .40, 'Dasma'),
                        const _Place(.24, .40, 'Naic'),
                        const _Place(.52, .71, 'Indang'),
                        const _Place(.62, .25, 'Gen. Trias'),
                        const _Place(.70, .87, 'Mendez'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '✓ Saved    •    Red = selected    •    Each section ≈ 9 km across',
            ),
            const Text('Major roads only · © OpenStreetMap contributors'),
            const SizedBox(height: 12),

            FilledButton.icon(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.pop(context, (chosen.toList(), direct)),
              icon: const Icon(Icons.download),
              label: Text(direct ? 'Download to phone' : 'Download via USB'),
            ),
            Text(
              direct
                  ? 'Uses Wi-Fi or mobile data. OpenFreeMap receives the selected area, not your GPS. Downloaded roads do not certify turns.'
                  : 'Connect the PC map tool first.',
            ),
          ],
        ),
      ),
    );
  }

  Widget cell(Region r, bool saved) {
    final code = r.detail;
    final selected = chosen.contains(r);
    return FractionallySizedBox(
      widthFactor: .2,
      heightFactor: .2,
      alignment: Alignment(
        (code.codeUnitAt(1) - 51) / 2,
        (code.codeUnitAt(0) - 67) / 2,
      ),
      child: Semantics(
        label: 'Section $code',
        selected: selected,
        child: GestureDetector(
          onTap: saved
              ? null
              : () => setState(() {
                  if (!chosen.add(r)) chosen.remove(r);
                }),
          child: Container(
            alignment: Alignment.topLeft,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white54),
              color: selected
                  ? const Color(0xaadb1020)
                  : saved
                  ? const Color(0x55349e89)
                  : Colors.transparent,
            ),
            child: Text(
              saved ? '✓ $code' : code,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                backgroundColor: Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Place extends StatelessWidget {
  final double x, y;
  final String name;
  const _Place(this.x, this.y, this.name);
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment(2 * x - 1, 2 * y - 1),
      child: Text(
        name,
        style: const TextStyle(
          color: Colors.white,
          backgroundColor: Colors.black,
          fontWeight: FontWeight.bold,
          fontSize: 11,
        ),
      ),
    ),
  );
}

class _Roads extends CustomPainter {
  final List lines;
  _Roads(this.lines);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(const Color(0xff202126), BlendMode.src);
    final p = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1.2;
    for (final a in lines) {
      canvas.drawLine(
        Offset(size.width * a[0] / 1000, size.height * a[1] / 1000),
        Offset(size.width * a[2] / 1000, size.height * a[3] / 1000),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Roads old) => old.lines != lines;
}
