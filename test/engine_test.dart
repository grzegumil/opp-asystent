import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:opp_asystent/engine/engine.dart';
import 'package:opp_asystent/engine/geo.dart';
import 'package:opp_asystent/engine/phrases.dart';
import 'package:opp_asystent/engine/section.dart';

const double lat0 = 52.0, lon0 = 19.0;
double mToLon(double m) => m / (6371000 * math.cos(lat0 * math.pi / 180) * math.pi / 180);
double mToLat(double m) => m / (6371000 * math.pi / 180);

/// Odcinek 5 km na wschód, limit 120.
Section eastSection({bool exact = true}) => Section(
      id: 't1',
      name: 'Test',
      limitKmh: 120,
      start: const LatLon(lat0, lon0),
      end: LatLon(lat0, lon0 + mToLon(5000)),
      lengthM: exact ? 5000 : null,
    );

/// Jazda wzdłuż równoleżnika od xFrom do xTo metrów (względem bramki startowej),
/// z przesunięciem w bok [northM], ze stałą prędkością (km/h), 1 odczyt/s.
List<String> drive(SectionEngine e,
    {required double kmh,
    double xFrom = -300,
    double xTo = 5300,
    double northM = 0,
    double Function(double x)? speedAt}) {
  final said = <String>[];
  var t = DateTime(2026, 1, 1, 12);
  var x = xFrom;
  final dir = xTo > xFrom ? 1.0 : -1.0;
  while ((xTo - x) * dir > 0) {
    final v = (speedAt?.call(x) ?? kmh) / 3.6;
    said.addAll(e.update(Fix(LatLon(lat0 + mToLat(northM), lon0 + mToLon(x)), t,
        speedMs: v, accuracyM: 5)));
    x += v * dir;
    t = t.add(const Duration(seconds: 1));
  }
  return said;
}

int? avgIn(String s) {
  final m = RegExp(r'Średnia (\d+)').firstMatch(s);
  return m == null ? null : int.parse(m.group(1)!);
}

void main() {
  group('odległości', () {
    test('odmiana', () {
      expect(sayDistance(800), 'osiemset metrów');
      expect(sayDistance(1000), 'jeden kilometr');
      expect(sayDistance(2000), 'dwa kilometry');
      expect(sayDistance(4000), 'cztery kilometry');
      expect(sayDistance(5000), 'pięć kilometrów');
      expect(sayDistance(4200), 'cztery przecinek dwa kilometra');
      expect(sayDistance(12000), 'dwanaście kilometrów');
      expect(sayDistance(22000), 'dwadzieścia dwa kilometry');
      expect(numberWords(124), 'sto dwadzieścia cztery');
      expect(numberWords(140), 'sto czterdzieści');
      expect(numberWords(300), 'trzysta');
    });
  });

  group('silnik', () {
    test('przepisowa jazda: wjazd, połowa OK, wyjazd, bez ostrzeżeń', () {
      final e = SectionEngine([eastSection()], marginKmh: 3);
      final said = drive(e, kmh: 112);
      expect(said.first, startsWith('Odcinkowy pomiar prędkości. Ograniczenie do 120'));
      final half = said.firstWhere((s) => s.startsWith('Połowa'));
      expect(half, contains('Jest dobrze'));
      expect(said.where((s) => s.startsWith('Uwaga')), isEmpty);
      final exit = said.firstWhere((s) => s.startsWith('Koniec'));
      expect((avgIn(exit)! - 112).abs(), lessThanOrEqualTo(1));
      expect(said.length, 3);
    });

    test('za szybko: ostrzeżenie i rada w połowie', () {
      final e = SectionEngine([eastSection()], marginKmh: 3);
      final said = drive(e, kmh: 135);
      expect(said.where((s) => s.startsWith('Uwaga')), isNotEmpty);
      final half = said.firstWhere((s) => s.startsWith('Połowa'));
      expect(half, contains('Zwolnij'));
    });

    test('rada z połowy wystarcza, żeby zmieścić się w limicie', () {
      // 1. przejazd: 135 km/h, odczytujemy radę z komunikatu w połowie
      final said = drive(SectionEngine([eastSection()], marginKmh: 3), kmh: 135);
      final half = said.firstWhere((s) => s.startsWith('Połowa'));
      final advised =
          int.parse(RegExp(r'maksymalnie (\d+)').firstMatch(half)!.group(1)!);
      // 2. przejazd: 135 do połowy, potem dokładnie tyle, ile kazała aplikacja
      final said2 = drive(SectionEngine([eastSection()], marginKmh: 3),
          kmh: 135, speedAt: (x) => x < 2500 ? 135 : advised.toDouble());
      final exit = said2.firstWhere((s) => s.startsWith('Koniec'));
      expect(avgIn(exit)!, lessThanOrEqualTo(120));
    });

    test('przeciwny kierunek: brak wjazdu', () {
      final e = SectionEngine([eastSection()]);
      final said = drive(e, kmh: 120, xFrom: 5300, xTo: -300);
      expect(said, isEmpty);
    });

    test('równoległa droga 120 m obok: brak wjazdu', () {
      final e = SectionEngine([eastSection()]);
      final said = drive(e, kmh: 120, northM: 120);
      expect(said, isEmpty);
    });

    test('długość szacowana (bez przebiegu drogi) też działa', () {
      final e = SectionEngine([eastSection(exact: false)], marginKmh: 3);
      final said = drive(e, kmh: 112);
      expect(said.any((s) => s.startsWith('Połowa')), isTrue);
      final exit = said.firstWhere((s) => s.startsWith('Koniec'));
      expect((avgIn(exit)! - 112).abs(), lessThanOrEqualTo(1));
    });

    test('parsowanie JSON', () {
      final list = parseSections({
        'sections': [
          {'id': 'a', 'name': 'A', 'limit': 120, 'start': [52.0, 19.0], 'end': [52.0, 19.1]},
          {'id': 'zly'},
        ]
      });
      expect(list.length, 1);
      expect(list.first.lengthExact, isFalse);
    });
  });
}
