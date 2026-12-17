import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Punkt trasy. limit = 0 poza odcinkowym pomiarem.
class TrackPoint {
  final double lat, lon, kmh;
  final int t; // sekundy od początku przejazdu
  final int limit;
  const TrackPoint(this.lat, this.lon, this.kmh, this.t, this.limit);

  List<num> toJson() => [
        double.parse(lat.toStringAsFixed(6)),
        double.parse(lon.toStringAsFixed(6)),
        kmh.round(),
        t,
        limit
      ];
  static TrackPoint fromJson(List j) => TrackPoint((j[0] as num).toDouble(),
      (j[1] as num).toDouble(), (j[2] as num).toDouble(), j[3] as int, j[4] as int);
}

/// Przejazd przez jeden odcinkowy pomiar.
class SectionPass {
  final String name;
  final int limit;
  final int avgKmh;
  final DateTime at;
  const SectionPass(this.name, this.limit, this.avgKmh, this.at);
  bool get over => avgKmh > limit;

  Map<String, dynamic> toJson() =>
      {'name': name, 'limit': limit, 'avg': avgKmh, 'at': at.toIso8601String()};
  static SectionPass fromJson(Map j) => SectionPass(j['name'] as String,
      j['limit'] as int, j['avg'] as int, DateTime.parse(j['at'] as String));
}

/// Krótki opis przejazdu na listę historii.
class TripSummary {
  final String id;
  final DateTime start;
  final int durationS;
  final double distanceM;
  final int sections;
  final int over;
  const TripSummary(this.id, this.start, this.durationS, this.distanceM,
      this.sections, this.over);

  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toIso8601String(),
        'dur': durationS,
        'dist': distanceM.round(),
        'sec': sections,
        'over': over,
      };
  static TripSummary fromJson(Map j) => TripSummary(
      j['id'] as String,
      DateTime.parse(j['start'] as String),
      j['dur'] as int,
      (j['dist'] as num).toDouble(),
      j['sec'] as int,
      j['over'] as int);
}

/// Cały przejazd (od Start do Zatrzymaj).
class Trip {
  final String id;
  final DateTime start;
  final List<TrackPoint> points = [];
  final List<SectionPass> passes = [];
  double distanceM = 0;
  int lastT = 0;

  Trip(this.start) : id = start.millisecondsSinceEpoch.toString();
  Trip._(this.id, this.start);

  TripSummary get summary => TripSummary(id, start, lastT, distanceM,
      passes.length, passes.where((p) => p.over).length);

  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toIso8601String(),
        'dist': distanceM.round(),
        'dur': lastT,
        'passes': passes.map((p) => p.toJson()).toList(),
        'points': points.map((p) => p.toJson()).toList(),
      };

  static Trip fromJson(Map j) {
    final t = Trip._(j['id'] as String, DateTime.parse(j['start'] as String));
    t.distanceM = (j['dist'] as num).toDouble();
    t.lastT = j['dur'] as int;
    for (final p in (j['passes'] as List)) {
      t.passes.add(SectionPass.fromJson(p as Map));
    }
    for (final p in (j['points'] as List)) {
      t.points.add(TrackPoint.fromJson(p as List));
    }
    return t;
  }
}

/// Zapis historii w pamięci telefonu (najwyżej [keep] ostatnich przejazdów).
class HistoryStore {
  static const keep = 50;

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/trips');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _index() async => File('${(await _dir()).path}/index.json');

  Future<List<TripSummary>> list() async {
    try {
      final f = await _index();
      if (!await f.exists()) return [];
      final raw = jsonDecode(await f.readAsString()) as List;
      return raw.map((e) => TripSummary.fromJson(e as Map)).toList()
        ..sort((a, b) => b.start.compareTo(a.start));
    } catch (_) {
      return [];
    }
  }

  Future<void> save(Trip trip) async {
    if (trip.points.length < 2) return;
    final d = await _dir();
    await File('${d.path}/${trip.id}.json').writeAsString(jsonEncode(trip.toJson()));
    final all = (await list()).where((s) => s.id != trip.id).toList()
      ..insert(0, trip.summary);
    while (all.length > keep) {
      final old = all.removeLast();
      final f = File('${d.path}/${old.id}.json');
      if (await f.exists()) await f.delete();
    }
    await (await _index())
        .writeAsString(jsonEncode(all.map((s) => s.toJson()).toList()));
  }

  Future<Trip?> load(String id) async {
    try {
      final f = File('${(await _dir()).path}/$id.json');
      return Trip.fromJson(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(String id) async {
    final d = await _dir();
    final f = File('${d.path}/$id.json');
    if (await f.exists()) await f.delete();
    final all = (await list()).where((s) => s.id != id).toList();
    await (await _index())
        .writeAsString(jsonEncode(all.map((s) => s.toJson()).toList()));
  }
}
