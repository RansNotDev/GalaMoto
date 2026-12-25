import 'direct_map.dart';

import 'package:flutter/services.dart' show rootBundle;

import 'cavite.dart';
import 'coverage.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'metro.dart';
import 'regions.dart';

Future<File> mapFile(Region r) async =>
    File('${(await getApplicationSupportDirectory()).path}/${r.id}.gmap');

Future<Metro> checkedMap((Region, Uint8List) input) async {
  final (r, bytes) = input;
  if (bytes.length != r.size ||
      (await Sha256().hash(bytes)).bytes
              .map((n) => n.toRadixString(16).padLeft(2, '0'))
              .join() !=
          r.digest) {
    throw const FormatException(
      'File mismatch. Choose the matching GalaMoto map for this version.',
    );
  }
  return Metro.decode(bytes);
}

Future<Metro> loadMaps() async {
  final atlas = await Metro.load();
  final data = await rootBundle.load('assets/trece.bin');
  atlas.layers['Trece Martires'] = await compute(checkedMap, (
    cavite.firstWhere((r) => r.detail == 'C3'),
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  ));
  for (final r in [...regions, ...cavite.where((r) => r.detail != 'C3')]) {
    try {
      final f = await mapFile(r);
      if (await f.exists() && await f.length() == r.size) {
        atlas.layers[r.name] = await compute(checkedMap, (
          r,
          await f.readAsBytes(),
        ));
      }
    } on FileSystemException {
      continue;
    } on FormatException {
      continue;
    }
  }
  for (final r in cavite) {
    try {
      final file = File('${(await mapFile(r)).path}.phone');
      if (await file.exists()) {
        atlas.layers['${r.name} online map'] = await compute(PhoneMap.read, (
          r.detail,
          await file.readAsBytes(),
        ));
      }
    } on Exception {
      continue;
    }
  }
  return atlas;
}

class MapDownloads extends StatefulWidget {
  final Metro atlas;
  const MapDownloads(this.atlas, {super.key});
  @override
  State<MapDownloads> createState() => _Downloads();
}

class _Downloads extends State<MapDownloads> {
  Region? busy;
  Future<void> choose() async {
    final picked = await Navigator.push<(List<Region>, bool)>(
      context,
      MaterialPageRoute(
        builder: (_) => CavitePicker(widget.atlas.layers.keys.toSet()),
      ),
    );
    if (picked == null) return;
    if (picked.$2) {
      final source = PhoneMap();
      try {
        for (final r in picked.$1) {
          if (!mounted) break;
          setState(() {
            busy = r;
            error = null;
            progress = 0;
          });
          final bytes = await source.fetch(r.detail, (value) {
            if (mounted) setState(() => progress = value);
          });
          final layer = await compute(PhoneMap.read, (r.detail, bytes));
          final path = '${(await mapFile(r)).path}.phone';
          final temp = File('$path.part');
          try {
            await temp.writeAsBytes(bytes, flush: true);
            await temp.rename(path);
          } finally {
            if (await temp.exists()) await temp.delete();
          }
          widget.atlas.layers['${r.name} online map'] = layer;
        }
      } on FormatException catch (e) {
        error = e.message;
      } on FileSystemException {
        error = 'Check phone storage.';
      } catch (_) {
        error = 'Download interrupted. Saved maps retained. Check internet and retry.';
      } finally {
        source.client.close(force: true);
        if (mounted) setState(() => busy = null);
      }
      return;
    }
    for (final r in picked.$1) {
      if (!mounted) return;
      await install(r, true);
      if (error != null) break;
    }
  }

  double? progress;
  String? error;
  Future<void> install(Region r, bool usb) async {
    setState(() {
      busy = r;
      progress = null;
      error = null;
    });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      Uint8List bytes;
      if (usb) {
        final req = await client.getUrl(
          Uri.parse('http://127.0.0.1:18745/${r.id}.gmap'),
        );
        req.followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 6));
        if (res.statusCode != 200 || res.contentLength != r.size) {
          throw const FormatException('Wrong pack version on PC.');
        }
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(const Duration(seconds: 8))) {
          buffer.add(chunk);
          if (buffer.length > r.size) {
            throw const FormatException('Invalid map size.');
          }
          if (mounted) setState(() => progress = buffer.length / r.size);
        }
        bytes = buffer.takeBytes();
      } else {
        final f = await FilePicker.pickFile();
        if (f == null) return;
        if (await f.length() != r.size) {
          throw FormatException('Select ${r.id}.gmap for this app version.');
        }
        bytes = await f.readAsBytes();
      }
      final layer = await compute(checkedMap, (r, bytes));
      final dest = await mapFile(r);
      final temp = File('${dest.path}.part');
      try {
        await temp.writeAsBytes(bytes, flush: true);
        await temp.rename(dest.path);
      } finally {
        if (await temp.exists()) await temp.delete();
      }
      widget.atlas.layers[r.name] = layer;
    } on FormatException catch (e) {
      error = e.message;
    } on FileSystemException {
      error = 'Check available storage and file access.';
    } catch (_) {
      error = usb
          ? 'Connect the PC and run tool/serve_maps.py, or import the .gmap file.'
          : 'Unable to import. Check the selected file.';
    } finally {
      client.close(force: true);
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> remove(Region r, {bool direct = false}) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${r.name}?'),
        content: const Text('Saved trips and photos will stay on this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      busy = r;
      error = null;
    });
    try {
      final file = direct
          ? File('${(await mapFile(r)).path}.phone')
          : await mapFile(r);
      if (await file.exists()) await file.delete();
      widget.atlas.layers.remove(direct ? '${r.name} online map' : r.name);
    } on FileSystemException {
      error = 'Could not remove map.';
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: busy == null,
    child: Scaffold(
      appBar: AppBar(title: const Text('Offline maps')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.offline_pin),
              title: Text('Trece Martires center'),
              subtitle: Text('Built in · C3 · 216 KB'),
            ),
            FilledButton.icon(
              onPressed: busy == null ? choose : null,
              icon: const Icon(Icons.crop_free),
              label: const Text('Select Cavite coverage'),
            ),
            if (busy != null) ...[
              Text('Downloading ${busy!.name}'),
              LinearProgressIndicator(value: progress),
            ],
            for (final r in cavite.where(
              (r) => widget.atlas.layers.containsKey('${r.name} online map'),
            ))
              ListTile(
                title: Text('${r.name} · Downloaded'),
                subtitle: const Text('OpenFreeMap · Available offline'),
                trailing: IconButton(
                  tooltip: 'Remove phone map',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: busy == null
                      ? () => remove(r, direct: true)
                      : null,
                ),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            for (final r in cavite.where(
              (r) =>
                  r.detail != 'C3' && widget.atlas.layers.containsKey(r.name),
            ))
              ListTile(
                title: Text(r.name),
                subtitle: const Text('Available offline'),
                trailing: IconButton(
                  tooltip: 'Remove section',
                  onPressed: busy == null ? () => remove(r) : null,
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            const Text(
              'Roads, street search and fuel stations. Turn guidance stays locked on unverified roads.',
            ),
            const SizedBox(height: 12),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.offline_pin),
              title: Text('Metro Manila'),
              subtitle: Text('Built in · 6.9 MB · Available offline'),
            ),
            for (final r in regions)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        '${r.detail} · ${(r.size / 1e6).toStringAsFixed(1)} MB',
                      ),
                      const SizedBox(height: 8),
                      if (widget.atlas.layers.containsKey(r.name)) ...[
                        const Text('✓ Available offline'),
                        TextButton(
                          onPressed: busy == null ? () => remove(r) : null,
                          child: const Text('Remove map'),
                        ),
                      ] else if (busy == r)
                        LinearProgressIndicator(value: progress)
                      else
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: busy == null
                                  ? () => install(r, true)
                                  : null,
                              icon: const Icon(Icons.download),
                              label: const Text('Download via USB'),
                            ),
                            TextButton(
                              onPressed: busy == null
                                  ? () => install(r, false)
                                  : null,
                              child: const Text('Import file'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 10),
            const Text(
              'Cavite sections download directly. Full regional packs still use USB or file import.',
            ),
            const SizedBox(height: 12),
            const Text(
              'OpenFreeMap · © OpenMapTiles · © OpenStreetMap contributors · Geofabrik · ODbL 1.0\nopenstreetmap.org/copyright',
            ),
          ],
        ),
      ),
    ),
  );
}
