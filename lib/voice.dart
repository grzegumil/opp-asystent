import 'package:flutter_tts/flutter_tts.dart';

/// Kolejka komunikatów głosowych (mówi po kolei, nie przerywa się nawzajem).
class Voice {
  final FlutterTts _tts = FlutterTts();
  final List<String> _queue = [];
  bool _busy = false;
  bool ready = false;

  Future<void> init() async {
    try {
      await _tts.setLanguage('pl-PL');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
      ready = true;
    } catch (_) {
      ready = false;
    }
  }

  void say(String text) {
    _queue.add(text);
    _pump();
  }

  Future<void> _pump() async {
    if (_busy) return;
    _busy = true;
    while (_queue.isNotEmpty) {
      final t = _queue.removeAt(0);
      try {
        await _tts.speak(t);
      } catch (_) {}
    }
    _busy = false;
  }

  Future<void> stop() async {
    _queue.clear();
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
