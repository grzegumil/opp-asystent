import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data_store.dart';
import 'engine/engine.dart';
import 'engine/geo.dart';
import 'engine/section.dart';
import 'history.dart';
import 'voice.dart';

/// Spina GPS, silnik, głos i historię. Ekran tylko obserwuje ten obiekt.
class Tracker extends ChangeNotifier {
  final Voice voice = Voice();
  final DataStore store = DataStore();
  final HistoryStore history = HistoryStore();
  SectionEngine engine = SectionEngine(const []);
  SectionData? data;

  StreamSubscription<Position>? _sub;
  Timer? _simTimer;
  SectionEngine? _simEngine;

  Trip? _trip;
  Fix? _lastRecorded;
  DateTime? _lastSaved;

  bool running = false;
  String? message;
  double? accuracyM;
  double marginKmh = 3;
  bool sayExit = true;
  double speechRate = 0.5;

  bool get simulating => _simTimer != null;
  EngineStatus get status => (_simEngine ?? engine).status;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    marginKmh = prefs.getDouble('margin') ?? 3;
    sayExit = prefs.getBool('sayExit') ?? true;
    speechRate = prefs.getDouble('rate') ?? 0.5;
    await voice.init(selectedId: prefs.getString('voiceId'), rate: speechRate);
    try {
      data = await store.load();
      engine = SectionEngine(data!.sections,
          marginKmh: marginKmh, sayExit: sayExit);
    } catch (e) {
      message = 'Nie udało się wczytać listy odcinków: $e';
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ ustawienia

  Future<void> setMargin(double v) async {
    marginKmh = v;
    engine.marginKmh = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setDouble('margin', v);
  }

  Future<void> setSayExit(bool v) async {
    sayExit = v;
    engine.sayExit = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool('sayExit', v);
  }

  Future<void> selectVoice(String id) async {
    voice.select(id);
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('voiceId', id);
    voice.say('Odcinkowy pomiar prędkości. Limit: sto dwadzieścia.');
    Future.delayed(const Duration(seconds: 3), notifyListeners);
  }

  Future<void> setSpeechRate(double r) async {
    speechRate = r;
    await voice.setRate(r);
    notifyListeners();
    (await SharedPreferences.getInstance()).setDouble('rate', r);
  }

  Future<void> updateData() async {
    message = 'Pobieram listę…';
    notifyListeners();
    try {
      data = await store.update();
      engine.sections = data!.sections;
      message = 'Zaktualizowano: ${data!.sections.length} odcinków.';
    } catch (e) {
      message = 'Aktualizacja nie powiodła się: $e';
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ jazda

  Future<void> start() async {
    message = null;
    if (!await Geolocator.isLocationServiceEnabled()) {
      message = 'Włącz lokalizację (GPS) w telefonie.';
      notifyListeners();
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      message = 'Aplikacja potrzebuje dostępu do lokalizacji '
          '(Ustawienia → Aplikacje → OPP Asystent → Uprawnienia).';
      notifyListeners();
      return;
    }
    stopSimulation();
    engine.reset();
    _trip = Trip(DateTime.now());
    _lastRecorded = null;
    _lastSaved = DateTime.now();
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'OPP Asystent działa',
        notificationText: 'Pilnuję odcinkowych pomiarów prędkości',
        enableWakeLock: true,
      ),
    );
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPosition,
      onError: (e) {
        message = 'Błąd GPS: $e';
        notifyListeners();
      },
    );
    running = true;
    voice.say('Asystent włączony.');
    notifyListeners();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    running = false;
    engine.reset();
    final t = _trip;
    _trip = null;
    if (t != null) await history.save(t);
    voice.say('Asystent wyłączony.');
    notifyListeners();
  }

  void _onPosition(Position p) {
    accuracyM = p.accuracy;
    final f = Fix(LatLon(p.latitude, p.longitude), p.timestamp,
        speedMs: p.speed, accuracyM: p.accuracy);
    final events = engine.update(f);
    for (final e in events) {
      if (e.speak) voice.say(e.text);
    }
    _record(f, events);
    notifyListeners();
  }

  /// Zapis trasy: na odcinku co sekundę, poza odcinkiem co ok. 3 s.
  void _record(Fix f, List<EngineEvent> events) {
    final trip = _trip;
    if (trip == null || f.accuracyM > 50) return;
    for (final e in events) {
      if (e.kind == EventKind.exit && e.avgKmh != null) {
        trip.passes.add(SectionPass(e.section.name, e.section.limitKmh,
            e.avgKmh!, e.enteredAt ?? f.time));
      }
    }
    final st = engine.status;
    final limit = st.inSection ? st.section!.limitKmh : 0;
    final prev = _lastRecorded;
    final dt = prev == null ? 999 : f.time.difference(prev.time).inSeconds;
    final justLeft = events.any((e) => e.kind == EventKind.exit);
    if (limit == 0 && !justLeft && dt < 3) return;
    if (prev != null) {
      final d = distanceM(prev.pos, f.pos);
      if (d < 3 && limit == 0) return; // postój
      trip.distanceM += d;
    }
    final t = f.time.difference(trip.start).inSeconds;
    trip.lastT = math.max(trip.lastT, t);
    trip.points.add(TrackPoint(f.pos.lat, f.pos.lon,
        math.max(0.0, f.speedMs) * 3.6, t, limit));
    _lastRecorded = f;
    // Zapis co minutę, żeby nic nie przepadło, gdy system zamknie aplikację.
    if (_lastSaved == null ||
        DateTime.now().difference(_lastSaved!) > const Duration(minutes: 1)) {
      _lastSaved = DateTime.now();
      history.save(trip);
    }
  }

  // ---------------------------------------------------------------- test

  /// Symulowany przejazd przez wymyślony odcinek 4 km z limitem 120,
  /// 3x szybciej niż w rzeczywistości. Do sprawdzenia komunikatów w domu.
  void simulate(double kmh) {
    stopSimulation();
    const lat = 52.0, lon = 19.0;
    double toLon(double m) =>
        m / (6371000 * math.cos(lat * math.pi / 180) * math.pi / 180);
    final sec = Section(
      id: 'symulacja',
      name: 'Odcinek testowy',
      limitKmh: 120,
      start: const LatLon(lat, lon),
      end: LatLon(lat, lon + toLon(4000)),
      lengthM: 4000,
    );
    final sim = SectionEngine([sec], marginKmh: marginKmh, sayExit: sayExit);
    _simEngine = sim;
    var x = -150.0;
    var t = DateTime.now();
    final v = kmh / 3.6;
    _simTimer = Timer.periodic(const Duration(milliseconds: 333), (timer) {
      for (final e in sim.update(
          Fix(LatLon(lat, lon + toLon(x)), t, speedMs: v, accuracyM: 5))) {
        if (e.speak) voice.say(e.text);
      }
      x += v;
      t = t.add(const Duration(seconds: 1));
      notifyListeners();
      if (x > 4150) stopSimulation();
    });
    notifyListeners();
  }

  void stopSimulation() {
    _simTimer?.cancel();
    _simTimer = null;
    _simEngine = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _simTimer?.cancel();
    super.dispose();
  }
}
