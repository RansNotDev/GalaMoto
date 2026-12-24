import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/fuel.dart';

void main() {
  test('reserve modes agree and fuel cannot go negative', () {
    for (final f in [
      Fuel(10, 5, 40),
      Fuel(10, 5, 40, mode: Reserve.liters, reserve: 2),
      Fuel(10, 5, 40, mode: Reserve.kilometers, reserve: 80),
    ]) {
      expect(f.usableKm, 120);
      expect(f.afterRide(40), 4);
      expect(f.afterRide(250), 0);
      expect(f.lastReachable([130, 100, 120, 60]), 120);
      expect(f.lastReachable([121]), isNull);
    }
    expect(Fuel(10, 1, 40).usableKm, 0);
  });
  test('reject impossible fuel data and ignore unreliable learning', () {
    expect(() => Fuel(4, 5, 30), throwsArgumentError);
    expect(() => Fuel(4, 2, 0), throwsArgumentError);
    final fuel = Fuel(4, 2, 40);
    expect(fuel.learn(distance: 5, liters: 1), 40);
    expect(fuel.learn(distance: 120, liters: 4), 37.5);
  });
}
