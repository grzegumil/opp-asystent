import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:opp_asystent/engine/engine.dart';
import 'package:opp_asystent/engine/geo.dart';
import 'package:opp_asystent/engine/phrases.dart';
import 'package:opp_asystent/engine/section.dart';

const double lat0 = 52.0, lon0 = 19.0;
double mToLon(double m) =>
    m / (6371000 * math.cos(lat0 * math.pi / 180) * math.pi / 180);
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
/// z przesunięciem w bok [northM], 1 odczyt/s.
List<EngineEvent> drive(SectionEngine e,
    {required double kmh,
    double xFrom = -300,
    double xTo = 5300,
    double northM = 0,
    double Function(double x)? speedAt}) {
  final out = <EngineEvent>[];
  var t = DateTime(2026, 1, 1, 12);
  var x = xFrom;
  final dir = xTo > xFrom ? 1.0 : -1.0;
  while ((xTo - x) * dir > 0) {
    final v = (speedAt?.call(x) ?? kmh) / 3.6;
    out.addAll(e.update(Fix(
        LatLon(lat0 + mToLat(northM), lon0 + mToLon(x)), t,
        speedMs: v, accuracyM: 5)));
    x += v * dir;
    t = t.add(const Duration(seconds: 1));
  }
  return out;
}

EngineEvent first(List<EngineEvent> ev, EventKind k) =>
    ev.firstWhere((e) => e.kind == k);

void main() {
  group('liczby i odległości słownie', () {
    test('odległości', () {
      expect(sayDistance(300), 'trzysta metrów');
      expect(sayDistance(800), 'osiemset metrów');
      expect(sayDistance(1000), 'jeden kilometr');
      expect(sayDistance(1500), 'półtora kilometra');
      expect(sayDistance(2000), 'dwa kilometry');
      expect(sayDistance(4000), 'cztery kilometry');
      expect(sayDistance(4500), 'cztery i pół kilometra');
      expect(sayDistance(5000), 'pięć kilometrów');
      expect(sayDistance(4200), 'cztery przecinek dwa kilometra');
      expect(sayDistance(12000), 'dwanaście kilometrów');
      expect(sayDistance(22000), 'dwadzieścia dwa kilometry');
    });
    test('prędkości', () {
      expect(saySpeed(50), 'pięćdziesiąt');
      expect(saySpeed(70), 'siedemdziesiąt');
      expect(saySpeed(108), 'sto osiem');
      expect(saySpeed(120), 'sto dwadzieścia');
      expect(saySpeed(124), 'sto dwadzieścia cztery');
      expect(saySpeed(140), 'sto czterdzieści');
    });
    test('w komunikatach nie ma cyfr (nic do odmieniania)', () {
      final texts = [
        phraseEnter(120, 4200),
        phraseHalfway(
            remainingM: 2100,
            avgKmh: 126,
            advice: const Advice(AdviceKind.slowTo, 108)),
        phraseWarning(avgKmh: 131, advice: const Advice(AdviceKind.tooHigh)),
        phraseExit(117, 120),
        phraseExit(123, 120),
      ];
      for (final t in texts) {
        expect(RegExp(r'\d').hasMatch(t), isFalse, reason: t);
      }
      expect(phraseEnter(120, 4000),
          'Odcinkowy pomiar prędkości. Limit: sto dwadzieścia. Długość: cztery kilometry.');
    });
  });

  group('silnik', () {
    test('przepisowa jazda: wjazd, połowa OK, wyjazd, bez ostrzeżeń', () {
      final e = SectionEngine([eastSection()], marginKmh: 3);
      final ev = drive(e, kmh: 112);
      expect(ev.map((x) => x.kind).toList(),
          [EventKind.enter, EventKind.halfway, EventKind.exit]);
      expect(first(ev, EventKind.halfway).text, contains('Jest dobrze'));
      expect((first(ev, EventKind.exit).avgKmh! - 112).abs(),
          lessThanOrEqualTo(1));
      expect(first(ev, EventKind.exit).text, contains('W porządku'));
    });

    test('za szybko: ostrzeżenie i rada w połowie', () {
      final ev = drive(SectionEngine([eastSection()], marginKmh: 3), kmh: 135);
      expect(ev.where((x) => x.kind == EventKind.warning), isNotEmpty);
      expect(first(ev, EventKind.halfway).text, contains('Zwolnij'));
      expect(first(ev, EventKind.exit).text, contains('Powyżej limitu'));
    });

    test('rada z połowy wystarcza, żeby zmieścić się w limicie', () {
      final ev = drive(SectionEngine([eastSection()], marginKmh: 3), kmh: 135);
      final advised = first(ev, EventKind.halfway).maxKmh!;
      expect(advised, lessThan(120));
      final ev2 = drive(SectionEngine([eastSection()], marginKmh: 3),
          kmh: 135, speedAt: (x) => x < 2500 ? 135 : advised.toDouble());
      expect(first(ev2, EventKind.exit).avgKmh!, lessThanOrEqualTo(120));
    });

    test('wyłączone podsumowanie: zdarzenie jest, ale cicho', () {
      final ev = drive(SectionEngine([eastSection()], sayExit: false), kmh: 110);
      expect(first(ev, EventKind.exit).speak, isFalse);
    });

    test('przeciwny kierunek: brak wjazdu', () {
      final ev = drive(SectionEngine([eastSection()]),
          kmh: 120, xFrom: 5300, xTo: -300);
      expect(ev, isEmpty);
    });

    test('równoległa droga 120 m obok: brak wjazdu', () {
      final ev = drive(SectionEngine([eastSection()]), kmh: 120, northM: 120);
      expect(ev, isEmpty);
    });

    test('długość szacowana (bez przebiegu drogi) też działa', () {
      final ev = drive(SectionEngine([eastSection(exact: false)]), kmh: 112);
      expect(ev.any((x) => x.kind == EventKind.halfway), isTrue);
      expect((first(ev, EventKind.exit).avgKmh! - 112).abs(),
          lessThanOrEqualTo(1));
    });

    test('parsowanie JSON', () {
      final list = parseSections({
        'sections': [
          {
            'id': 'a',
            'name': 'A',
            'limit': 120,
            'start': [52.0, 19.0],
            'end': [52.0, 19.1]
          },
          {'id': 'zly'},
        ]
      });
      expect(list.length, 1);
      expect(list.first.lengthExact, isFalse);
    });
  });
}
