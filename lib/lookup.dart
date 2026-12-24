import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

String keyFor(String label) =>
    label.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
String bikeName(String brand, String model) {
  final prefix = RegExp(
    '^${RegExp.escape(brand)}'
    r'\s+',
    caseSensitive: false,
  );
  final short = model.replaceFirst(prefix, '').trim();
  return '$brand $short';
}

typedef Specs = Map<String, dynamic>;

// Published model estimates only. Never feed these into rider eligibility.
const _ph = <String, (int, double, double?, String)>{
  'hondawinnerx': (149, 4.5, 52.3, 'winner-x-standard'),
  'hondawinnerxstandard': (149, 4.5, 52.3, 'winner-x-standard'),
  'hondawinnerxabspremium': (149, 4.5, 52.3, 'winner-x-abs-premium'),
  'hondaclick125': (125, 5.5, 49.3, 'click125-standard'),
  'hondaclick125standard': (125, 5.5, 49.3, 'click125-standard'),
  'hondaclick160': (157, 5.5, 46.7, 'click160'),
  'hondaadv160': (157, 8.1, 45, 'adv160-abs'),
  'hondaadv160abs': (157, 8.1, 45, 'adv160-abs'),
  'hondapcx160': (157, 8.1, 46, 'pcx160-standard'),
  'hondapcx160standard': (157, 8.1, 46, 'pcx160-standard'),
  'hondabeatpremium': (110, 4.2, 58.2, 'beat-premium'),
  'hondacrf150l': (149, 7.2, 45.5, 'crf150l'),
  'suzukiraiderr150fi': (147, 4, null, 'raider'),
  'suzukiraider150fi': (147, 4, null, 'raider'),
};

Specs catalog(String name) {
  final entry = _ph[keyFor(name)];
  if (entry == null) return {};
  return {
    'cc': entry.$1,
    'tank': entry.$2,
    if (entry.$3 != null) 'efficiency': entry.$3,
    'source': entry.$4 == 'raider'
        ? 'https://mc.suzuki.com.ph/wp-content/uploads/2025/11/Raide-Series-Brochure.pdf'
        : 'https://www.hondaph.com/motorcycle/${entry.$4}',
  };
}

// Accept only a single, metric value in a motorcycle infobox. Model families
// often list several trims together; do not use the first number by default.
Specs parseArticle(String name, String title, String article) {
  if (keyFor(name) != keyFor(title) ||
      !RegExp(
        r'\{\{\s*infobox[ _]+motorcycle\b',
        caseSensitive: false,
      ).hasMatch(article)) {
    return {};
  }
  double? read(String field, String unit, double limit) {
    final rows = RegExp(
      r'^\|\s*' + field + r'[ \t]*=[ \t]*([^\r\n]*)',
      multiLine: true,
      caseSensitive: false,
    ).allMatches(article).toList();
    if (rows.length != 1) return null;
    final raw = rows.single
        .group(1)!
        .replaceAll(RegExp(r'<ref.*'), '')
        .replaceAll(
          RegExp(r'\{\{\s*(convert|cvt)\s*\|', caseSensitive: false),
          ' ',
        )
        .replaceAll('|', ' ');
    if (RegExp(
      r'\d\s*(?:–|—|-|to|/)\s*\d|<br',
      caseSensitive: false,
    ).hasMatch(raw)) {
      return null;
    }
    final numbers = RegExp(
      r'(?<![\d.,])(\d+(?:\.\d+)?)\s*(?:' + unit + r')(?![a-z0-9])',
      caseSensitive: false,
    ).allMatches(raw).toList();
    if (numbers.length != 1) return null;
    final n = double.tryParse(numbers.single.group(1)!);
    return n != null && n > 0 && n <= limit ? n : null;
  }

  final cc = read('engine', r'cc|cm³|cm3', 3000);
  final tank = read('fuel_capacity', r'l|litres?|liters?', 80);
  final economy = read('fuel_consumption', r'km/l', 150);
  return {
    'cc': ?cc,
    'tank': ?tank,
    'efficiency': ?economy,
    if (cc != null || tank != null || economy != null)
      'source': Uri.https(
        'en.wikipedia.org',
        '/wiki/${title.replaceAll(' ', '_')}',
      ).toString(),
  };
}

Future<Specs> onlineSpecs(String name) async {
  if (name.length > 100 || name.contains('|')) return {};
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..userAgent =
        'GalaMoto/0.1.1 (ph.galamoto.galamoto; Android motorcycle specifications)';
  Future<Specs> fetch() async {
    final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'generator': 'search',
      'gsrsearch': 'intitle:"$name"',
      'gsrlimit': '3',
      'gsrnamespace': '0',
      'format': 'json',
      'formatversion': '2',
      'prop': 'revisions',
      'rvprop': 'content',
      'rvslots': 'main',
    });
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200) return {};
    final bytes = BytesBuilder();
    await for (final part in response) {
      if (bytes.length + part.length > 1500000) return {};
      bytes.add(part);
    }
    final result = jsonDecode(utf8.decode(bytes.takeBytes()));
    for (final page in result['query']?['pages'] ?? []) {
      if (keyFor(page['title']) != keyFor(name)) continue;
      final revisions = page['revisions'];
      if (revisions is List && revisions.isNotEmpty) {
        final text = revisions.first['slots']?['main']?['content'];
        if (text is String) return parseArticle(name, page['title'], text);
      }
    }
    return {};
  }

  try {
    return await fetch().timeout(const Duration(seconds: 8));
  } on Exception {
    return {};
  } finally {
    client.close(force: true);
  }
}

Future<Specs> findSpecs(String name, {required bool online}) async {
  final local = catalog(name);
  if (!online || local['efficiency'] != null) return local;
  final remote = await onlineSpecs(name);
  return {...remote, ...local};
}
