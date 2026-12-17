/// Teksty komunikatów głosowych (po polsku, pod syntezator mowy).

String _plural(int n, String one, String few, String many) {
  if (n == 1) return one;
  final d = n % 10, dd = n % 100;
  if (d >= 2 && d <= 4 && !(dd >= 12 && dd <= 14)) return few;
  return many;
}

/// "800 metrów", "1 kilometr", "3 kilometry", "4,2 kilometra", "12 kilometrów".
String sayDistance(double meters) {
  if (meters < 950) {
    final m = ((meters / 100).round() * 100).clamp(100, 900);
    return '$m metrów';
  }
  final tenths = (meters / 100).round(); // dziesiąte części km
  if (tenths % 10 == 0) {
    final km = tenths ~/ 10;
    return '$km ${_plural(km, 'kilometr', 'kilometry', 'kilometrów')}';
  }
  final txt = '${tenths ~/ 10},${tenths % 10}';
  return '$txt kilometra';
}

String phraseEnter(int limit, double lengthM) =>
    'Odcinkowy pomiar prędkości. Ograniczenie do $limit. '
    'Długość ${sayDistance(lengthM)}.';

String phraseHalfway({
  required double remainingM,
  required int avgKmh,
  required Advice advice,
}) {
  return 'Połowa odcinka. Zostało ${sayDistance(remainingM)}. '
      'Średnia $avgKmh. ${advice.text}';
}

String phraseWarning({required int avgKmh, required Advice advice}) =>
    'Uwaga. Średnia $avgKmh. ${advice.text}';

String phraseExit(int avgKmh, int limit) => avgKmh <= limit
    ? 'Koniec odcinka. Średnia $avgKmh. W porządku.'
    : 'Koniec odcinka. Średnia $avgKmh.';

/// Rada co do dalszej jazdy.
class Advice {
  final AdviceKind kind;
  final int? maxKmh;
  const Advice(this.kind, [this.maxKmh]);

  String get text {
    switch (kind) {
      case AdviceKind.ok:
        return 'Jest dobrze.';
      case AdviceKind.hold:
        return 'Utrzymaj tempo, nie przyspieszaj.';
      case AdviceKind.slowTo:
        return 'Zwolnij, do końca jedź maksymalnie $maxKmh.';
      case AdviceKind.tooHigh:
        return 'Zwolnij, średnia jest za wysoka.';
    }
  }
}

enum AdviceKind { ok, hold, slowTo, tooHigh }
