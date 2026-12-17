import 'dart:math' as math;

/// Punkt geograficzny (stopnie).
class LatLon {
  final double lat;
  final double lon;
  const LatLon(this.lat, this.lon);

  @override
  String toString() => '($lat, $lon)';
}

const double _earthR = 6371000.0;
double _rad(double d) => d * math.pi / 180.0;
double _deg(double r) => r * 180.0 / math.pi;

/// Odległość po kole wielkim w metrach.
double distanceM(LatLon a, LatLon b) {
  final dLat = _rad(b.lat - a.lat);
  final dLon = _rad(b.lon - a.lon);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(a.lat)) *
          math.cos(_rad(b.lat)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * _earthR * math.asin(math.min(1.0, math.sqrt(h)));
}

/// Azymut a -> b w stopniach 0..360.
double bearingDeg(LatLon a, LatLon b) {
  final la1 = _rad(a.lat), la2 = _rad(b.lat);
  final dLon = _rad(b.lon - a.lon);
  final y = math.sin(dLon) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) -
      math.sin(la1) * math.cos(la2) * math.cos(dLon);
  return (_deg(math.atan2(y, x)) + 360.0) % 360.0;
}

/// Najmniejsza różnica kątów (0..180).
double angleDiff(double a, double b) {
  final d = ((a - b) % 360.0 + 360.0) % 360.0;
  return d > 180.0 ? 360.0 - d : d;
}

/// Wynik rzutu punktu na odcinek: odległość i parametr t (0..1) wzdłuż odcinka.
class SegmentHit {
  final double distanceM;
  final double t;
  const SegmentHit(this.distanceM, this.t);
}

/// Odległość punktu p od odcinka a-b (lokalne przybliżenie płaskie, ok do kilku km).
SegmentHit pointToSegment(LatLon p, LatLon a, LatLon b) {
  final cosLat = math.cos(_rad(p.lat));
  double x(LatLon q) => _rad(q.lon - p.lon) * cosLat * _earthR;
  double y(LatLon q) => _rad(q.lat - p.lat) * _earthR;
  final ax = x(a), ay = y(a), bx = x(b), by = y(b);
  final dx = bx - ax, dy = by - ay;
  final len2 = dx * dx + dy * dy;
  double t = 0.0;
  if (len2 > 1e-6) {
    t = (-(ax * dx + ay * dy)) / len2;
    t = t.clamp(0.0, 1.0);
  }
  final cx = ax + t * dx, cy = ay + t * dy;
  return SegmentHit(math.sqrt(cx * cx + cy * cy), t);
}

/// Interpolacja liniowa między dwoma punktami.
LatLon lerp(LatLon a, LatLon b, double t) =>
    LatLon(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t);

/// Długość łamanej w metrach.
double pathLengthM(List<LatLon> path) {
  double s = 0;
  for (var i = 1; i < path.length; i++) {
    s += distanceM(path[i - 1], path[i]);
  }
  return s;
}

/// Punkt leżący w odległości [d] metrów wzdłuż łamanej (lub jej koniec).
LatLon pointAlong(List<LatLon> path, double d) {
  double s = 0;
  for (var i = 1; i < path.length; i++) {
    final seg = distanceM(path[i - 1], path[i]);
    if (s + seg >= d && seg > 0) {
      return lerp(path[i - 1], path[i], (d - s) / seg);
    }
    s += seg;
  }
  return path.last;
}
