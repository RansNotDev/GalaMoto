import 'dart:math';

enum Reserve { percent, liters, kilometers }

class Fuel {
  final double tank, remaining, kmPerLiter, reserve;
  final Reserve mode;
  Fuel(
    this.tank,
    this.remaining,
    this.kmPerLiter, {
    this.mode = Reserve.percent,
    this.reserve = 20,
  }) {
    if ([
          tank,
          remaining,
          kmPerLiter,
          reserve,
        ].any((v) => !v.isFinite || v < 0) ||
        tank == 0 ||
        kmPerLiter == 0 ||
        remaining > tank ||
        reservedLiters > tank) {
      throw ArgumentError('Check tank, fuel, efficiency and reserve.');
    }
  }
  double get reservedLiters => switch (mode) {
    Reserve.percent => tank * reserve / 100,
    Reserve.liters => reserve,
    Reserve.kilometers => reserve / kmPerLiter,
  };
  double get usableKm => max(0, (remaining - reservedLiters) * kmPerLiter);
  double afterRide(double km) {
    if (!km.isFinite || km < 0) throw ArgumentError('Invalid distance');
    return max(0, remaining - km / kmPerLiter);
  }

  double? lastReachable(Iterable<double> distances) {
    final reachable = distances.where(
      (d) => d.isFinite && d >= 0 && d <= usableKm,
    );
    return reachable.isEmpty ? null : reachable.reduce(max);
  }

  double learn({required double distance, required double liters}) {
    if (!distance.isFinite ||
        !liters.isFinite ||
        distance < 20 ||
        liters <= 0) {
      return kmPerLiter;
    }
    final measured = distance / liters;
    if (measured < 5 || measured > 100) return kmPerLiter;
    return kmPerLiter * .75 + measured * .25;
  }
}
