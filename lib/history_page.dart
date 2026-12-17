import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'history.dart';

const _green = Color(0xFF2E9E4F);
const _red = Color(0xFFE53935);
const _grey = Color(0xFF7A8A99);

String _date(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _dur(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return h > 0 ? '$h h $m min' : '$m min';
}

/// Lista zapisanych przejazdów.
class HistoryPage extends StatefulWidget {
  final HistoryStore store;
  const HistoryPage({super.key, required this.store});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<TripSummary>? trips;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await widget.store.list();
    if (mounted) setState(() => trips = t);
  }

  @override
  Widget build(BuildContext context) {
    final t = trips;
    return Scaffold(
      appBar: AppBar(title: const Text('Historia przejazdów')),
      body: t == null
          ? const Center(child: CircularProgressIndicator())
          : t.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Brak przejazdów. Trasa zapisuje się sama '
                    'od naciśnięcia Start do Zatrzymaj.',
                    textAlign: TextAlign.center,
                  ),
                ))
              : ListView.separated(
                  itemCount: t.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final s = t[i];
                    final color = s.sections == 0
                        ? _grey
                        : (s.over > 0 ? _red : _green);
                    return ListTile(
                      leading: Icon(Icons.route, color: color),
                      title: Text(_date(s.start)),
                      subtitle: Text(
                          '${(s.distanceM / 1000).toStringAsFixed(1)} km · '
                          '${_dur(s.durationS)} · odcinków: ${s.sections}'
                          '${s.over > 0 ? ' · powyżej limitu: ${s.over}' : ''}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => TripPage(
                                    store: widget.store, summary: s)));
                        _load();
                      },
                    );
                  },
                ),
    );
  }
}

/// Mapa jednego przejazdu: na odcinkach zielono (w limicie) / czerwono (powyżej),
/// poza odcinkami szaro.
class TripPage extends StatefulWidget {
  final HistoryStore store;
  final TripSummary summary;
  const TripPage({super.key, required this.store, required this.summary});
  @override
  State<TripPage> createState() => _TripPageState();
}

class _TripPageState extends State<TripPage> {
  Trip? trip;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    widget.store.load(widget.summary.id).then((t) {
      if (mounted) {
        setState(() {
          trip = t;
          loaded = true;
        });
      }
    });
  }

  Color _colorOf(TrackPoint p) =>
      p.limit == 0 ? _grey : (p.kmh > p.limit ? _red : _green);

  /// Dzieli trasę na kawałki jednego koloru.
  List<Polyline> _lines(List<TrackPoint> pts) {
    final out = <Polyline>[];
    if (pts.length < 2) return out;
    var cur = <LatLng>[LatLng(pts[0].lat, pts[0].lon)];
    var color = _colorOf(pts[1]);
    for (var i = 1; i < pts.length; i++) {
      final c = _colorOf(pts[i]);
      final ll = LatLng(pts[i].lat, pts[i].lon);
      if (c != color) {
        out.add(Polyline(points: cur, color: color, strokeWidth: color == _grey ? 4 : 6));
        cur = [cur.last];
        color = c;
      }
      cur.add(ll);
    }
    out.add(Polyline(points: cur, color: color, strokeWidth: color == _grey ? 4 : 6));
    // szare na spód, kolorowe na wierzch
    out.sort((a, b) => (a.color == _grey ? 0 : 1).compareTo(b.color == _grey ? 0 : 1));
    return out;
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Usunąć ten przejazd?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Anuluj')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Usuń')),
        ],
      ),
    );
    if (ok == true) {
      await widget.store.delete(widget.summary.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = trip;
    return Scaffold(
      appBar: AppBar(
        title: Text(_date(widget.summary.start)),
        actions: [
          IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : (t == null || t.points.length < 2)
              ? const Center(child: Text('Brak zapisanej trasy.'))
              : Column(children: [
                  Expanded(
                    flex: 3,
                    child: FlutterMap(
                      options: MapOptions(
                        initialCameraFit: CameraFit.coordinates(
                          coordinates:
                              t.points.map((p) => LatLng(p.lat, p.lon)).toList(),
                          padding: const EdgeInsets.all(32),
                        ),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'pl.oppasystent.opp_asystent',
                        ),
                        PolylineLayer(polylines: _lines(t.points)),
                        const SimpleAttributionWidget(
                            source: Text('OpenStreetMap contributors')),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(children: const [
                      _Legend(_green, 'w limicie'),
                      SizedBox(width: 16),
                      _Legend(_red, 'powyżej limitu'),
                      SizedBox(width: 16),
                      _Legend(_grey, 'poza odcinkiem'),
                    ]),
                  ),
                  Expanded(
                    flex: 2,
                    child: t.passes.isEmpty
                        ? const Center(
                            child: Text('Na tej trasie nie było odcinkowych pomiarów.'))
                        : ListView(
                            children: [
                              for (final p in t.passes)
                                ListTile(
                                  dense: true,
                                  leading: Icon(
                                      p.over ? Icons.warning_amber : Icons.check_circle,
                                      color: p.over ? _red : _green),
                                  title: Text(p.name),
                                  subtitle: Text(
                                      '${_date(p.at)} · limit ${p.limit} km/h'),
                                  trailing: Text('${p.avgKmh} km/h',
                                      style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: p.over ? _red : _green)),
                                ),
                            ],
                          ),
                  ),
                ]),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend(this.color, this.label);
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 18, height: 5, color: color),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ]);
}
