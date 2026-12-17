/// Teksty komunikatów głosowych (po polsku, pod syntezator mowy).

String _plural(int n, String one, String few, String many) {
  if (n == 1) return one;
  final d = n % 10, dd = n % 100;
  if (d >= 2 && d <= 4 && !(dd >= 12 && dd <= 14)) return few;
  return many;
}

const _ones = [
  'zero', 'jeden', 'dwa', 'trzy', 'cztery', 'pięć', 'sześć', 'siedem',
  'osiem', 'dziewięć', 'dziesięć', 'jedenaście', 'dwanaście', 'trzynaście',
  'czternaście', 'piętnaście', 'szesnaście', 'siedemnaście', 'osiemnaście',
  'dziewiętnaście'
];
const _tens = [
  '', '', 'dwadzieścia', 'trzydzieści', 'czterdzieści', 'pięćdziesiąt',
  'sześćdziesiąt', 'siedemdziesiąt', 'osiemdziesiąt', 'dziewięćdziesiąt'
];
const _hundreds = [
  '', 'sto', 'dwieście', 'trzysta', 'czterysta', 'pięćset', 'sześćset',
  'siedemset', 'osiemset', 'dziewięćset'
];

/// Liczba 0..999 słownie (mianownik), np. 124 -> "sto dwadzieścia cztery".
String numberWords(int n) {
  if (n < 0 || n > 999) return '$n';
  if (n < 20) return _ones[n];
  final parts = <String>[];
  if (n >= 100) parts.add(_hundreds[n ~/ 100]);
  final r = n % 100;
  if (r >= 20) {
    parts.add(_tens[r ~/ 10]);
    if (r % 10 != 0) parts.add(_ones[r % 10]);
  } else if (r > 0) {
    parts.add(_ones[r]);
  }
  return parts.join(' ');
}

/// Odległość słownie, żeby syntezator nie odmieniał cyfr po swojemu:
/// "osiemset metrów", "jeden kilometr", "cztery kilometry",
/// "cztery przecinek dwa kilometra", "dwanaście kilometrów".
String sayDistance(double meters) {
  if (meters < 950) {
    final m = ((meters / 100).round() * 100).clamp(100, 900);
    return '${numberWords(m)} metrów';
  }
  final tenths = (meters / 100).round(); // dziesiąte części km
  final km = tenths ~/ 10;
  if (tenths % 10 == 0) {
    return '${numberWords(km)} ${_plural(km, 'kilometr', 'kilometry', 'kilometrów')}';
  }
  return '${numberWords(km)} przecinek ${numberWords(tenths % 10)} kilometra';
}

/// Krótki zapis do ekranu: "800 m", "4,2 km".
String showDistance(double meters) {
  if (meters < 950) return '${((meters / 100).round() * 100).clamp(100, 900)} m';
  final tenths = (meters / 100).round();
  return '${tenths ~/ 10},${tenths % 10} km';
}

String phraseEnter(int limit, double lengthM) =>
    'Odcinkowy pomiar prędkości. Ograniczenie do $limit. '
    'Długość: ${sayDistance(lengthM)}.';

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
