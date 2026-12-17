import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data_store.dart';
import 'engine/engine.dart';
import 'engine/geo.dart';
import 'engine/section.dart';
import 'voice.dart';

/// Spina GPS, silnik i głos. Ekran tylko obserwuje ten obiekt.
class Tracker extends ChangeNotifier {
  final Voice voice = Voice();
  final DataStore store = DataStore();
  SectionEngine engine = SectionEngine(const []);
  SectionData? data;

  StreamSubscription<Position>? _sub;
  Timer? _simTimer;
  SectionEngine? _simEngine;

  bool running = false;
  String? message;
  double? accuracyM;
  double marginKmh = 3;
  bool sayExit = true;
  double speechRate = 0.5;
  String? voiceName;
  List<Map<String, String>> voices = const [];

  bool get simulating => _simTimer != null;
  EngineStatus get status => (_simEngine ?? engine).status;

  Future<void> init() async {
    await voice.init();
    final prefs = await SharedPreferences.getInstance();
    marginKmh = prefs.getDouble('margin') ?? 3;
    sayExit = prefs.getBool('sayExit') ?? true;
    speechRate = prefs.getDouble('rate') ?? 0.5;
    await voice.setRate(speechRate);
    voices = await voice.polishVoices();
    voiceName = prefs.getString('voice');
    final chosen = voices.where((v) => v['name'] == voiceName);
    if (chosen.isNotEmpty) {
      await voice.setVoice(chosen.first['name']!, chosen.first['locale']!);
    } else {
      voiceName = null;
    }
    try {
      data = await store.load();
      engine = SectionEngine(data!.sections,
          marginKmh: marginKmh, sayExit: sayExit);
    } catch (e) {
      message = 'Nie udało się wczytać listy odcinków: $e';
    }
    notifyListeners();
  }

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

  Future<void> setVoiceByName(String name) async {
    final v = voices.firstWhere((x) => x['name'] == name);
    voiceName = name;
    await voice.setVoice(v['name']!, v['locale']!);
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('voice', name);
    voice.say('Odcinkowy pomiar prędkości. Ograniczenie do 120.');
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
    voice.say('Asystent wyłączony.');
    notifyListeners();
  }

  void _onPosition(Position p) {
    accuracyM = p.accuracy;
    final f = Fix(LatLon(p.latitude, p.longitude), p.timestamp,
        speedMs: p.speed, accuracyM: p.accuracy);
    for (final s in engine.update(f)) {
      voice.say(s);
    }
    notifyListeners();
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
      for (final s in sim.update(Fix(LatLon(lat, lon + toLon(x)), t,
          speedMs: v, accuracyM: 5))) {
        voice.say(s);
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
