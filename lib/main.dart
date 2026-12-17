import 'package:flutter/material.dart';

import 'engine/phrases.dart' show showDistance;
import 'history_page.dart';
import 'tracker.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OppApp());
}

class OppApp extends StatelessWidget {
  const OppApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OPP Asystent',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final Tracker tracker = Tracker();

  @override
  void initState() {
    super.initState();
    tracker.init();
  }

  @override
  void dispose() {
    tracker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        final t = tracker;
        return Scaffold(
          appBar: AppBar(
            title: const Text('OPP Asystent'),
            actions: [
              IconButton(
                tooltip: 'Historia',
                icon: const Icon(Icons.history),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => HistoryPage(store: t.history))),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _StatusCard(tracker: t),
              const SizedBox(height: 16),
              SizedBox(
                height: 64,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.running ? Colors.red.shade700 : null,
                    textStyle: const TextStyle(fontSize: 20),
                  ),
                  onPressed: () => t.running ? t.stop() : t.start(),
                  icon: Icon(t.running ? Icons.stop : Icons.play_arrow),
                  label: Text(t.running ? 'Zatrzymaj' : 'Start'),
                ),
              ),
              if (t.message != null) ...[
                const SizedBox(height: 12),
                Text(t.message!, style: const TextStyle(color: Colors.amber)),
              ],
              const SizedBox(height: 24),
              _section('Ustawienia'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    'Margines bezpieczeństwa: ${t.marginKmh.round()} km/h'),
                subtitle: const Text(
                    'Aplikacja pilnuje średniej o tyle niższej od limitu.'),
              ),
              Slider(
                value: t.marginKmh,
                min: 0,
                max: 10,
                divisions: 10,
                label: '${t.marginKmh.round()} km/h',
                onChanged: t.setMargin,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Podsumowanie na końcu odcinka'),
                value: t.sayExit,
                onChanged: t.setSayExit,
              ),
              const SizedBox(height: 8),
              _section('Głos'),
              if (t.voice.options.isEmpty)
                const Text('Używany jest domyślny głos telefonu.',
                    style: TextStyle(color: Colors.white54))
              else ...[
                SegmentedButton<String>(
                  segments: [
                    for (final o in t.voice.options)
                      ButtonSegment(value: o.id, label: Text(o.label)),
                  ],
                  selected: {t.voice.selected?.id ?? t.voice.options.first.id},
                  onSelectionChanged: (v) => t.selectVoice(v.first),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lepszy głos z internetu, bez zasięgu automatycznie offline.'
                  '${t.voice.modeLabel.isEmpty ? '' : ' Teraz: ${t.voice.modeLabel}.'}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
              const SizedBox(height: 8),
              Text('Szybkość mowy: ${(t.speechRate * 100).round()}%'),
              Slider(
                value: t.speechRate,
                min: 0.3,
                max: 0.8,
                divisions: 10,
                onChanged: t.setSpeechRate,
                onChangeEnd: (_) => t.voice.say(
                    'Połowa odcinka. Do końca: dwa kilometry. Średnia: sto szesnaście. Jest dobrze.'),
              ),
              const SizedBox(height: 16),
              _section('Lista odcinków'),
              Text(t.data == null
                  ? 'Wczytywanie…'
                  : '${t.data!.sections.length} odcinków '
                      '(stan: ${t.data!.generated}, ${t.data!.origin})'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: t.updateData,
                icon: const Icon(Icons.download),
                label: const Text('Aktualizuj listę'),
              ),
              const SizedBox(height: 16),
              _section('Test w domu'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(
                  onPressed: () => t.voice.say(
                      'Odcinkowy pomiar prędkości. Limit: sto dwadzieścia. Długość: cztery i pół kilometra.'),
                  child: const Text('Test głosu'),
                ),
                OutlinedButton(
                  onPressed: t.running ? null : () => t.simulate(112),
                  child: const Text('Przejazd 112 km/h'),
                ),
                OutlinedButton(
                  onPressed: t.running ? null : () => t.simulate(135),
                  child: const Text('Przejazd 135 km/h'),
                ),
                if (t.simulating)
                  TextButton(
                      onPressed: t.stopSimulation,
                      child: const Text('Przerwij test')),
              ]),
              const SizedBox(height: 8),
              const Text(
                'Test to wymyślony odcinek 4 km z limitem 120, '
                'odtwarzany 3 razy szybciej.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(title,
            style: const TextStyle(
                fontSize: 13,
                color: Colors.white60,
                fontWeight: FontWeight.w600)),
      );
}

class _StatusCard extends StatelessWidget {
  final Tracker tracker;
  const _StatusCard({required this.tracker});

  @override
  Widget build(BuildContext context) {
    final st = tracker.status;
    final active = tracker.running || tracker.simulating;

    if (st.inSection) {
      final s = st.section!;
      final over = st.predictedKmh > s.limitKmh - tracker.marginKmh + 0.5;
      final avgOver = st.avgKmh > s.limitKmh;
      final color = over
          ? Colors.red
          : (avgOver ? Colors.orange : Colors.green);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            Text(s.name,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.white70)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _limitSign(s.limitKmh),
              const SizedBox(width: 24),
              Column(children: [
                const Text('średnia', style: TextStyle(color: Colors.white60)),
                Text('${st.avgKmh.round()}',
                    style: TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.bold,
                        color: color)),
              ]),
            ]),
            const SizedBox(height: 8),
            Text('Zostało: ${showDistance(st.remainingM)}',
                style: const TextStyle(fontSize: 18)),
            if (st.maxKmh != null && st.maxKmh! < s.limitKmh)
              Text('Do końca maks. ${st.maxKmh!.floor()} km/h',
                  style: TextStyle(fontSize: 18, color: color)),
            Text('Teraz: ${st.currentKmh.round()} km/h',
                style: const TextStyle(color: Colors.white60)),
          ]),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          Icon(active ? Icons.gps_fixed : Icons.gps_off,
              size: 40, color: active ? Colors.teal : Colors.white38),
          const SizedBox(height: 8),
          Text(
              active
                  ? 'Poza odcinkowym pomiarem'
                  : 'Wyłączone – naciśnij Start przed jazdą',
              style: const TextStyle(fontSize: 18)),
          if (active) ...[
            const SizedBox(height: 4),
            Text('Prędkość: ${st.currentKmh.round()} km/h'),
            if (st.nearest != null && st.nearestM != null)
              Text(
                'Najbliższy: ${st.nearest!.name}, '
                '${(st.nearestM! / 1000).toStringAsFixed(1)} km',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60),
              ),
            if (tracker.accuracyM != null && tracker.running)
              Text('Dokładność GPS: ${tracker.accuracyM!.round()} m',
                  style: const TextStyle(color: Colors.white38)),
          ],
        ]),
      ),
    );
  }

  Widget _limitSign(int limit) => Container(
        width: 72,
        height: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.red, width: 8),
        ),
        child: Text('$limit',
            style: const TextStyle(
                color: Colors.black,
                fontSize: 22,
                fontWeight: FontWeight.bold)),
      );
}
