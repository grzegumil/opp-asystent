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
  if (tenths % 10 == 5) {
    return km == 1 ? 'półtora kilometra' : '${numberWords(km)} i pół kilometra';
  }
  return '${numberWords(km)} przecinek ${numberWords(tenths % 10)} kilometra';
}

/// Krótki zapis do ekranu: "800 m", "4,2 km".
String showDistance(double meters) {
  if (meters < 950) return '${((meters / 100).round() * 100).clamp(100, 900)} m';
  final tenths = (meters / 100).round();
  return '${tenths ~/ 10},${tenths % 10} km';
}

// Zasada: każda liczba jest wypowiadana słownie, w mianowniku, po etykiecie
// z dwukropkiem ("Limit: sto dwadzieścia."). Dzięki temu syntezator nie musi
// niczego odmieniać i każdy komunikat brzmi poprawnie.

/// Prędkość słownie, np. 120 -> "sto dwadzieścia".
String saySpeed(int kmh) => numberWords(kmh);

String phraseEnter(int limit, double lengthM) =>
    'Odcinkowy pomiar prędkości. Limit: ${saySpeed(limit)}. '
    'Długość: ${sayDistance(lengthM)}.';

String phraseHalfway({
  required double remainingM,
  required int avgKmh,
  required Advice advice,
}) =>
    'Połowa odcinka. Do końca: ${sayDistance(remainingM)}. '
    'Średnia: ${saySpeed(avgKmh)}. ${advice.text}';

String phraseWarning({required int avgKmh, required Advice advice}) =>
    'Uwaga, za szybko. Średnia: ${saySpeed(avgKmh)}. ${advice.text}';

String phraseExit(int avgKmh, int limit) =>
    'Koniec odcinka. Średnia: ${saySpeed(avgKmh)}. '
    '${avgKmh <= limit ? 'W porządku.' : 'Powyżej limitu.'}';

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
        return 'Zwolnij. Do końca jedź maksymalnie ${saySpeed(maxKmh ?? 0)}.';
      case AdviceKind.tooHigh:
        return 'Zwolnij. Średnia jest za wysoka.';
    }
  }
}

enum AdviceKind { ok, hold, slowTo, tooHigh }
