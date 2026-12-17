import 'dart:async';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';

/// Jeden głos do wyboru. Może mieć dwa warianty: z internetu (lepszy)
/// i offline (zapasowy). Wariant wybierany jest automatycznie przed każdym
/// komunikatem, zależnie od tego, czy jest połączenie.
class VoiceOption {
  final String id;
  final String label;
  final Map<String, String>? network;
  final Map<String, String>? offline;
  const VoiceOption(this.id, this.label, {this.network, this.offline});
}

/// Kolejka komunikatów głosowych (mówi po kolei, nie przerywa się nawzajem).
class Voice {
  static const int maxOptions = 3;

  final FlutterTts _tts = FlutterTts();
  final List<String> _queue = [];
  bool _busy = false;

  List<VoiceOption> options = const [];
  VoiceOption? selected;
  String? _activeName; // nazwa wariantu aktualnie ustawionego w syntezatorze

  bool? _online;
  DateTime? _onlineCheckedAt;

  Future<void> init({String? selectedId, double rate = 0.5}) async {
    try {
      await _tts.setLanguage('pl-PL');
      await _tts.setSpeechRate(rate);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}
    options = await _loadOptions();
    final match = options.where((o) => o.id == selectedId);
    selected = match.isNotEmpty ? match.first : (options.isEmpty ? null : options.first);
  }

  /// Polskie głosy z telefonu, zgrupowane w maks. 3 opcje.
  Future<List<VoiceOption>> _loadOptions() async {
    List raw;
    try {
      raw = (await _tts.getVoices) as List? ?? const [];
    } catch (_) {
      return const [];
    }
    final groups = <String, Map<String, Map<String, String>>>{};
    for (final v in raw) {
      final m = Map<String, dynamic>.from(v as Map);
      final name = (m['name'] ?? '').toString();
      final locale = (m['locale'] ?? '').toString();
      if (!locale.toLowerCase().startsWith('pl') || name.isEmpty) continue;
      final lower = name.toLowerCase();
      final netFlag = m['network_required']?.toString();
      final isNetwork = lower.endsWith('-network') ||
          (netFlag != null && (netFlag == '1' || netFlag == 'true'));
      final key = lower.replaceAll(RegExp(r'-(network|local)$'), '');
      groups.putIfAbsent(key, () => {})[isNetwork ? 'net' : 'off'] = {
        'name': name,
        'locale': locale,
      };
    }
    // Najpierw głosy, które mają oba warianty (internet + offline).
    final keys = groups.keys.toList()
      ..sort((a, b) {
        final ca = groups[a]!.length, cb = groups[b]!.length;
        return ca != cb ? cb.compareTo(ca) : a.compareTo(b);
      });
    final out = <VoiceOption>[];
    for (final k in keys.take(maxOptions)) {
      final g = groups[k]!;
      out.add(VoiceOption(k, 'Głos ${out.length + 1}',
          network: g['net'], offline: g['off']));
    }
    return out;
  }

  void select(String id) {
    final m = options.where((o) => o.id == id);
    if (m.isNotEmpty) selected = m.first;
  }

  Future<void> setRate(double rate) async {
    try {
      await _tts.setSpeechRate(rate);
    } catch (_) {}
  }

  /// Czy jest internet (sprawdzane najwyżej co 30 s, maks. 1,5 s czekania).
  Future<bool> _isOnline() async {
    final now = DateTime.now();
    if (_online != null &&
        _onlineCheckedAt != null &&
        now.difference(_onlineCheckedAt!) < const Duration(seconds: 30)) {
      return _online!;
    }
    try {
      final r = await InternetAddress.lookup('www.google.com')
          .timeout(const Duration(milliseconds: 1500));
      _online = r.isNotEmpty;
    } catch (_) {
      _online = false;
    }
    _onlineCheckedAt = now;
    return _online!;
  }

  /// Opis bieżącego wariantu do pokazania w ustawieniach.
  String get modeLabel {
    final s = selected;
    if (s == null) return 'domyślny głos telefonu';
    if (_activeName == null) return '';
    return _activeName == s.network?['name'] ? 'z internetu' : 'offline';
  }

  Future<void> _applyVariant() async {
    final s = selected;
    if (s == null) return;
    Map<String, String>? v;
    if (s.network != null && s.offline != null) {
      v = await _isOnline() ? s.network : s.offline;
    } else {
      v = s.network ?? s.offline;
    }
    if (v == null || v['name'] == _activeName) return;
    try {
      await _tts.setVoice(v);
      _activeName = v['name'];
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
        await _applyVariant();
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
