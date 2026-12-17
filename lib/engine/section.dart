import 'geo.dart';

/// Jeden odcinkowy pomiar prędkości w jednym kierunku jazdy.
class Section {
  final String id;
  final String name;
  final int limitKmh;
  final LatLon start;
  final LatLon end;

  /// Przebieg drogi (opcjonalny). Jeśli jest, długość liczona po drodze.
  final List<LatLon> path;

  /// Długość odcinka w metrach.
  final double lengthM;

  /// Czy długość jest pewna (z danych / po drodze), czy tylko szacowana.
  final bool lengthExact;

  /// Kierunek jazdy tuż za bramką początkową (stopnie).
  final double startBearing;

  Section._({
    required this.id,
    required this.name,
    required this.limitKmh,
    required this.start,
    required this.end,
    required this.path,
    required this.lengthM,
    required this.lengthExact,
    required this.startBearing,
  });

  factory Section({
    required String id,
    required String name,
    required int limitKmh,
    required LatLon start,
    required LatLon end,
    List<LatLon> path = const [],
    double? lengthM,
  }) {
    final hasPath = path.length >= 2;
    double len;
    bool exact;
    if (lengthM != null && lengthM > 0) {
      len = lengthM;
      exact = true;
    } else if (hasPath) {
      len = pathLengthM(path);
      exact = true;
    } else {
      // Brak przebiegu: odległość w linii prostej + 2% na łuki drogi.
      len = distanceM(start, end) * 1.02;
      exact = false;
    }
    // Kierunek: z bramki do punktu ~250 m dalej po drodze (albo do końca odcinka).
    double bearing = bearingDeg(start, end);
    if (hasPath) {
      final ahead = pointAlong(path, 250);
      if (distanceM(start, ahead) > 20) bearing = bearingDeg(start, ahead);
    }
    return Section._(
      id: id,
      name: name,
      limitKmh: limitKmh,
      start: start,
      end: end,
      path: path,
      lengthM: len,
      lengthExact: exact,
      startBearing: bearing,
    );
  }

  static LatLon _ll(dynamic v) =>
      LatLon((v[0] as num).toDouble(), (v[1] as num).toDouble());

  factory Section.fromJson(Map<String, dynamic> j) {
    final rawPath = (j['path'] as List?) ?? const [];
    return Section(
      id: j['id'].toString(),
      name: (j['name'] ?? 'Odcinkowy pomiar').toString(),
      limitKmh: (j['limit'] as num).toInt(),
      start: _ll(j['start']),
      end: _ll(j['end']),
      path: rawPath.map(_ll).toList(),
      lengthM: (j['length_m'] as num?)?.toDouble(),
    );
  }
}

/// Wczytuje listę odcinków z JSON-a ({"sections": [...]}), pomijając błędne wpisy.
List<Section> parseSections(Map<String, dynamic> json) {
  final out = <Section>[];
  for (final raw in (json['sections'] as List? ?? const [])) {
    try {
      final s = Section.fromJson(Map<String, dynamic>.from(raw as Map));
      if (s.limitKmh > 0 && s.lengthM > 200) out.add(s);
    } catch (_) {
      // pomijamy uszkodzony wpis
    }
  }
  return out;
}
