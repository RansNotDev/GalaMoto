import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:galamoto/bike_dialog.dart';
import 'package:galamoto/garage.dart';
import 'package:galamoto/lookup.dart';

void main() {
  testWidgets('add form needs exactly brand and model', (tester) async {
    ({String brand, String model})? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<({String brand, String model})>(
                context: context,
                builder: (_) => const BikeDialog(online: true),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final inputs = find.byType(TextFormField);
    expect(inputs, findsNWidgets(2));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the model'), findsOneWidget);
    await tester.enterText(inputs.first, 'Honda');
    await tester.enterText(inputs.last, 'Winner X');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result, (brand: 'Honda', model: 'Winner X'));
  });
  test('brand, punctuation and duplicate prefixes', () async {
    final specs = await findSpecs(
      bikeName('Honda', 'Honda Winner-X'),
      online: false,
    );
    expect(specs['cc'], 149);
    expect(specs['tank'], 4.5);
    expect(specs['efficiency'], 52.3);
    expect(await findSpecs('Unknown XYZ', online: false), isEmpty);
  });
  test('only read unambiguous motorcycle fields for the exact model', () {
    const page =
        '{{Infobox motorcycle\n| engine = {{convert|155|cc|abbr=on}}\n| fuel_capacity = 5.5 L\n| fuel_consumption = 41 km/L\n}}';
    final s = parseArticle('Bike XYZ', 'Bike XYZ', page);
    expect(s['cc'], 155);
    expect(s['tank'], 5.5);
    expect(s['efficiency'], 41);
    expect(parseArticle('Bike Z', 'Bike XYZ', page), isEmpty);
    expect(
      parseArticle(
        'Bike XYZ',
        'Bike XYZ',
        page.replaceFirst('155', '125|–|155'),
      )['cc'],
      isNull,
    );
  });
  test(
    'unknown bike still records trips and refills without imaginary range',
    () {
      final b = Bike({
        'brand': 'Bike',
        'model': 'XYZ',
        'logs': [],
        'km': 0.0,
        'mode': 'percent',
        'reserve': 20,
      });
      b.ride(42);
      b.refuel(3, true);
      b.ride(120);
      b.refuel(1, false);
      b.refuel(2, true);
      expect(b.efficiency, 40);
      expect(b.km, 162);
      expect(b.fuel, isNull);
      expect(b.logs.length, 3);
    },
  );
  test('known capacity does not imply a full tank', () {
    final b = Bike({
      ...catalog('Honda Winner X'),
      'logs': [],
      'km': 0.0,
      'mode': 'percent',
      'reserve': 20,
    });
    expect(b.fuel, isNull);
    b.refuel(3, true);
    expect(b.fuel!.remaining, 4.5);
    expect(b.fuel!.usableKm, closeTo(188.28, .01));
    expect(() => b.setLevel(6), throwsFormatException);
  });
}
