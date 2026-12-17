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

  /// Polskie głosy dostępne w telefonie: [{name, locale}].
  Future<List<Map<String, String>>> polishVoices() async {
    try {
      final raw = await _tts.getVoices;
      final out = <Map<String, String>>[];
      for (final v in (raw as List? ?? const [])) {
        final m = Map<String, dynamic>.from(v as Map);
        final locale = (m['locale'] ?? '').toString();
        if (!locale.toLowerCase().startsWith('pl')) continue;
        out.add({'name': (m['name'] ?? '').toString(), 'locale': locale});
      }
      out.sort((a, b) => a['name']!.compareTo(b['name']!));
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> setVoice(String name, String locale) async {
    try {
      await _tts.setVoice({'name': name, 'locale': locale});
    } catch (_) {}
  }

  Future<void> setRate(double rate) async {
    try {
      await _tts.setSpeechRate(rate);
    } catch (_) {}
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
