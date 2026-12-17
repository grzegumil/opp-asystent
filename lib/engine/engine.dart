import 'dart:math' as math;

import 'geo.dart';
import 'phrases.dart';
import 'section.dart';

/// Pojedynczy odczyt GPS.
class Fix {
  final LatLon pos;

  /// Prędkość z GPS w m/s (ujemna = brak).
  final double speedMs;

  /// Dokładność pozycji w metrach.
  final double accuracyM;
  final DateTime time;
  const Fix(this.pos, this.time, {this.speedMs = -1, this.accuracyM = 10});
}

enum EventKind { enter, halfway, warning, exit }

/// Zdarzenie na odcinku: tekst do wypowiedzenia + liczby (do historii i testów).
class EngineEvent {
  final EventKind kind;
  final Section section;
  final String text;
  final int? avgKmh;
  final int? maxKmh;
  final bool speak;
  final DateTime? enteredAt;
  const EngineEvent(this.kind, this.section, this.text,
      {this.avgKmh, this.maxKmh, this.speak = true, this.enteredAt});
  @override
  String toString() => text;
}

/// Stan do pokazania na ekranie.
class EngineStatus {
  final Section? section;
  final double avgKmh;
  final double remainingM;
  final double predictedKmh;

  /// Maksymalna prędkość na resztę odcinka (null = bez ograniczenia z budżetu).
  final double? maxKmh;
  final double currentKmh;
  final double? nearestM;
  final Section? nearest;
  const EngineStatus({
    this.section,
    this.avgKmh = 0,
    this.remainingM = 0,
    this.predictedKmh = 0,
    this.maxKmh,
    this.currentKmh = 0,
    this.nearestM,
    this.nearest,
  });
  bool get inSection => section != null;
}

class _Active {
  final Section s;
  final DateTime tEnter;
  double travelledM;
  bool halfwaySaid = false;
  DateTime? lastWarn;
  DateTime? okSince; // od kiedy prognoza znów jest OK (do ponownego uzbrojenia ostrzeżenia)
  bool warnArmed = true;
  _Active(this.s, this.tEnter, this.travelledM);
}

/// Logika odcinkowego pomiaru: wykrywa wjazd/wyjazd, liczy średnią
/// i budżet czasu, zwraca teksty do wypowiedzenia.
class SectionEngine {
  List<Section> sections;

  /// Margines bezpieczeństwa: celujemy w (limit - margin) km/h.
  double marginKmh;

  /// Czy mówić podsumowanie na końcu odcinka.
  bool sayExit;

  static const double gateRadiusM = 45; // jak blisko bramki musi przejść trasa
  static const double maxHeadingDiff = 60; // stopnie
  static const Duration warnRepeat = Duration(seconds: 60);
  static const Duration rearmAfterOk = Duration(seconds: 10);

  Fix? _prev;
  _Active? _active;
  double _speedMs = 0;
  final Map<String, DateTime> _cooldown = {};
  EngineStatus status = const EngineStatus();

  SectionEngine(this.sections, {this.marginKmh = 3, this.sayExit = true});

  void reset() {
    _prev = null;
    _active = null;
    _speedMs = 0;
    _cooldown.clear();
    status = const EngineStatus();
  }

  /// Przetwarza odczyt GPS. Zwraca zdarzenia (komunikaty do wypowiedzenia).
  List<EngineEvent> update(Fix f) {
    final say = <EngineEvent>[];
    final prev = _prev;

    // Odrzucamy bardzo niedokładne odczyty.
    if (f.accuracyM > 50) return say;

    // Wygładzona prędkość bieżąca.
    double v = f.speedMs;
    if (v < 0 && prev != null) {
      final dt = f.time.difference(prev.time).inMilliseconds / 1000.0;
      if (dt > 0) v = distanceM(prev.pos, f.pos) / dt;
    }
    if (v >= 0) _speedMs = _speedMs == 0 ? v : 0.6 * _speedMs + 0.4 * v;

    final bool continuous = prev != null &&
        f.time.difference(prev.time).inSeconds <= 10 &&
        f.time.isAfter(prev.time);
    // (prev != null jest sprawdzane jeszcze raz niżej, dla promocji typu)

    final act = _active;
    if (act != null) {
      // Licznik przejechanej drogi.
      if (prev != null && continuous) {
        final d = distanceM(prev.pos, f.pos);
        if (!(_speedMs < 1 && d < 5)) {
          // sprawdzamy wyjazd przez bramkę końcową
          final hit = pointToSegment(act.s.end, prev.pos, f.pos);
          if (hit.distanceM <= gateRadiusM &&
              act.travelledM + d * hit.t >= act.s.lengthM * 0.5) {
            final tEnd = _interp(prev.time, f.time, hit.t);
            act.travelledM += d * hit.t;
            _finish(act, tEnd, say);
            _prev = f;
            // ta sama próbka może od razu wjechać w kolejny odcinek
            _checkEnter(prev, f, say);
            _updateIdleStatus(f);
            return say;
          }
          act.travelledM += d;
        }
      }
      // Zabezpieczenie: przejechaliśmy dużo więcej niż długość odcinka,
      // a bramki końcowej nie wykryto (np. zjazd z drogi) - kończymy po cichu.
      if (act.travelledM > act.s.lengthM + 1500) {
        _cooldown[act.s.id] = f.time;
        _active = null;
      } else {
        _evaluate(act, f, say);
      }
    } else if (prev != null && continuous) {
      _checkEnter(prev, f, say);
    }

    _prev = f;
    if (_active == null) _updateIdleStatus(f);
    return say;
  }

  // ---------------------------------------------------------------------

  DateTime _interp(DateTime a, DateTime b, double t) =>
      a.add(Duration(milliseconds: (b.difference(a).inMilliseconds * t).round()));

  void _checkEnter(Fix prev, Fix f, List<EngineEvent> say) {
    final moved = distanceM(prev.pos, f.pos);
    if (moved < 5) return;
    final heading = bearingDeg(prev.pos, f.pos);
    for (final s in sections) {
      final cd = _cooldown[s.id];
      if (cd != null && f.time.difference(cd).inSeconds < 120) continue;
      // szybkie odrzucenie dalekich odcinków
      if (distanceM(f.pos, s.start) > moved + 500) continue;
      final hit = pointToSegment(s.start, prev.pos, f.pos);
      if (hit.distanceM > gateRadiusM) continue;
      if (angleDiff(heading, s.startBearing) > maxHeadingDiff) continue;
      final tEnter = _interp(prev.time, f.time, hit.t);
      final a = _Active(s, tEnter, moved * (1 - hit.t));
      _active = a;
      _cooldown[s.id] = f.time;
      say.add(EngineEvent(EventKind.enter, s, phraseEnter(s.limitKmh, s.lengthM)));
      _evaluate(a, f, say, silent: true);
      return;
    }
  }

  void _finish(_Active a, DateTime tEnd, List<EngineEvent> say) {
    final secs = tEnd.difference(a.tEnter).inMilliseconds / 1000.0;
    if (secs > 1) {
      final dist = a.s.lengthExact ? a.s.lengthM : a.travelledM;
      final avg = (dist / secs * 3.6).round();
      say.add(EngineEvent(EventKind.exit, a.s, phraseExit(avg, a.s.limitKmh),
          avgKmh: avg, speak: sayExit, enteredAt: a.tEnter));
    }
    _cooldown[a.s.id] = tEnd;
    _active = null;
  }

  /// Liczy średnią, prognozę i budżet czasu; ewentualnie dodaje komunikaty.
  void _evaluate(_Active a, Fix f, List<EngineEvent> say, {bool silent = false}) {
    final s = a.s;
    final elapsed = f.time.difference(a.tEnter).inMilliseconds / 1000.0;
    // Pozostały dystans: przy pewnej długości z licznika, w przeciwnym razie
    // z bieżącej odległości do bramki końcowej (błąd maleje z każdym km).
    final remaining = s.lengthExact
        ? math.max(0.0, s.lengthM - a.travelledM)
        : distanceM(f.pos, s.end) * 1.02;
    final totalM = a.travelledM + remaining;
    final avgMs = elapsed > 1 ? a.travelledM / elapsed : _speedMs;

    // Cel: (limit - margines) km/h.
    final targetMs = math.max(5.0, (s.limitKmh - marginKmh) / 3.6);
    final minTime = totalM / targetMs;
    final budget = minTime - elapsed;
    final double? maxMs = budget > 0 ? remaining / budget : null;

    // Prognoza średniej, jeśli resztę przejedziemy obecną prędkością.
    final vNow = math.max(_speedMs, 1.0);
    final predTime = elapsed + remaining / vNow;
    final predMs = predTime > 0 ? totalM / predTime : vNow;

    status = EngineStatus(
      section: s,
      avgKmh: avgMs * 3.6,
      remainingM: remaining,
      predictedKmh: predMs * 3.6,
      maxKmh: maxMs == null ? null : maxMs * 3.6,
      currentKmh: _speedMs * 3.6,
    );
    if (silent) return;

    final over = predMs > targetMs + 0.15; // ~0.5 km/h tolerancji na szum
    final advice = _advice(s, avgMs, maxMs, over);
    final avgInt = (avgMs * 3.6).round();

    // Połowa odcinka.
    if (!a.halfwaySaid && a.travelledM >= totalM / 2) {
      a.halfwaySaid = true;
      say.add(EngineEvent(EventKind.halfway, s,
          phraseHalfway(remainingM: remaining, avgKmh: avgInt, advice: advice),
          avgKmh: avgInt, maxKmh: advice.maxKmh));
      if (over) {
        a.lastWarn = f.time;
        a.warnArmed = false;
      }
      return;
    }

    // Ostrzeżenie "zwolnij" w dowolnym momencie.
    if (over) {
      a.okSince = null;
      final enoughData = elapsed >= 10 && a.travelledM >= 300;
      final canRepeat =
          a.lastWarn == null || f.time.difference(a.lastWarn!) >= warnRepeat;
      if (enoughData && remaining > 200 && (a.warnArmed || canRepeat)) {
        say.add(EngineEvent(EventKind.warning, s,
            phraseWarning(avgKmh: avgInt, advice: advice),
            avgKmh: avgInt, maxKmh: advice.maxKmh));
        a.lastWarn = f.time;
        a.warnArmed = false;
      }
    } else {
      a.okSince ??= f.time;
      if (f.time.difference(a.okSince!) >= rearmAfterOk) a.warnArmed = true;
    }
  }

  Advice _advice(Section s, double avgMs, double? maxMs, bool over) {
    if (over) {
      if (maxMs == null) return const Advice(AdviceKind.ok);
      final maxKmh = maxMs * 3.6;
      // Nie podpowiadamy absurdalnie niskiej prędkości na szybkiej drodze.
      if (maxKmh < s.limitKmh * 0.6) return const Advice(AdviceKind.tooHigh);
      return Advice(AdviceKind.slowTo, math.min(maxKmh.floor(), s.limitKmh));
    }
    if (avgMs * 3.6 > s.limitKmh - marginKmh) {
      return const Advice(AdviceKind.hold);
    }
    return const Advice(AdviceKind.ok);
  }

  void _updateIdleStatus(Fix f) {
    Section? best;
    double bestD = double.infinity;
    for (final s in sections) {
      final d = distanceM(f.pos, s.start);
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    status = EngineStatus(
      currentKmh: _speedMs * 3.6,
      nearest: best,
      nearestM: best == null ? null : bestD,
    );
  }
}
