// The circuit's shape, shared by tool/make_models.dart (the road, its kerbs
// and lines) and tool/make_track.dart (the racing line, the grid, the
// barriers, the scenery): change it here and run both again.
//
// Pure Dart. Engine axes: metres on the ground (x, z), +Y down. The cars
// start at the origin running along -Z; the driver's right of a direction
// (dx, dz) is (dz, -dx).
import 'dart:math' as math;

/// The road's half width, metres.
const double roadHalfWidth = 7;

/// How far the barriers stand from the middle of the road, metres: the road,
/// then grass to run wide on.
const double barrierOffset = 14;

/// A kerb's width outside the road's edge, metres.
const double kerbWidth = 1.4;

/// Where the track's points are, in driving order: a long start straight
/// along -Z, a right-hander into a long sweep, the esses, the hairpin, a
/// short back straight and the last corner onto the straight.
const List<(double, double)> controlPoints = [
  (0, 60),
  (0, -80),
  (0, -200),
  (-20, -245),
  (-70, -262),
  (-130, -242),
  (-168, -200),
  (-175, -140),
  (-160, -92),
  (-152, -40),
  (-200, -12),
  (-250, 8),
  (-282, 58),
  (-268, 108),
  (-222, 120),
  (-160, 96),
  (-100, 112),
  (-60, 150),
  (-25, 142),
  (-5, 105),
];

/// A point on the middle of the road.
final class CircuitPoint {
  CircuitPoint(this.x, this.z, this.distance);

  /// Where it is, metres.
  final double x, z;

  /// How far round from the first point, metres.
  final double distance;

  /// The road's direction here (unit).
  double dx = 0, dz = -1;

  /// How sharply it turns here, radians a metre: above 0 to the right.
  double curvature = 0;

  /// The driver's right here (unit).
  (double, double) get right => (dz, -dx);

  /// The point [lateral] metres to the right of this one.
  (double, double) offset(double lateral) => (x + dz * lateral, z - dx * lateral);
}

/// The middle of the road, a point every [spacing] metres round from the
/// start line (the point nearest the origin), as a closed centripetal
/// Catmull-Rom curve through [controlPoints].
List<CircuitPoint> sampleCircuit({double spacing = 2}) {
  final dense = <(double, double)>[];
  final n = controlPoints.length;
  for (var i = 0; i < n; i++) {
    final p0 = controlPoints[(i - 1 + n) % n], p1 = controlPoints[i];
    final p2 = controlPoints[(i + 1) % n], p3 = controlPoints[(i + 2) % n];
    final steps = math.max(8, (_dist(p1, p2) / 0.5).ceil());
    for (var j = 0; j < steps; j++) {
      dense.add(_catmullRom(p0, p1, p2, p3, j / steps));
    }
  }
  // Even spacing along the curve.
  final out = <CircuitPoint>[];
  var travelled = 0.0, next = 0.0;
  for (var i = 0; i < dense.length; i++) {
    final a = dense[i], b = dense[(i + 1) % dense.length];
    final len = _dist(a, b);
    while (next <= travelled + len) {
      final t = len == 0 ? 0.0 : (next - travelled) / len;
      out.add(CircuitPoint(a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t, next));
      next += spacing;
    }
    travelled += len;
  }
  // The last one would sit on the first.
  while (out.length > 1 && travelled - out.last.distance < spacing * 0.5) {
    out.removeLast();
  }
  // Started on the start line, at the origin, a quarter of the way down the
  // straight.
  var first = 0;
  for (var i = 1; i < out.length; i++) {
    if (out[i].x * out[i].x + out[i].z * out[i].z < out[first].x * out[first].x + out[first].z * out[first].z) {
      first = i;
    }
  }
  final from = out[first].distance;
  final rotated = [
    for (var i = 0; i < out.length; i++)
      () {
        final p = out[(first + i) % out.length];
        final d = p.distance - from;
        return CircuitPoint(p.x, p.z, d < 0 ? d + travelled : d);
      }(),
  ];
  out
    ..clear()
    ..addAll(rotated);
  final count = out.length;
  for (var i = 0; i < count; i++) {
    final a = out[(i - 1 + count) % count], b = out[(i + 1) % count];
    final dx = b.x - a.x, dz = b.z - a.z;
    final len = math.sqrt(dx * dx + dz * dz);
    out[i]
      ..dx = dx / len
      ..dz = dz / len;
  }
  for (var i = 0; i < count; i++) {
    // Heading change over ±4 samples; turning right makes dx·dz' - dz·dx'
    // negative on the ground (+Y down).
    final a = out[(i - 4 + count) % count], b = out[(i + 4) % count];
    final cross = a.dx * b.dz - a.dz * b.dx;
    final dot = a.dx * b.dx + a.dz * b.dz;
    out[i].curvature = -math.atan2(cross, dot) / (8 * spacing);
  }
  return out;
}

/// How many cars the grid holds.
const int gridSize = 5;

/// Grid slot [slot]'s place: [gridBack] + 8 m a slot behind the start
/// line, staggered left and right (pole on the left), and the road's
/// direction there.
({double x, double z, double dx, double dz}) gridPlace(List<CircuitPoint> points, int slot) {
  final length = lapLength(points);
  final back = gridBack + slot * 8.0;
  final d = length - back;
  var i = 0;
  while (i < points.length - 1 && points[i + 1].distance <= d) {
    i++;
  }
  final p = points[i];
  final (x, z) = p.offset(slot.isEven ? -3.2 : 3.2);
  return (x: x, z: z, dx: p.dx, dz: p.dz);
}

/// How far behind the start line pole is, metres.
const double gridBack = 10;

/// How long one lap is, metres.
double lapLength(List<CircuitPoint> points) {
  final last = points.last, first = points.first;
  return last.distance + _dist((last.x, last.z), (first.x, first.z));
}

double _dist((double, double) a, (double, double) b) => math.sqrt(math.pow(b.$1 - a.$1, 2) + math.pow(b.$2 - a.$2, 2));

(double, double) _catmullRom((double, double) p0, (double, double) p1, (double, double) p2, (double, double) p3, double t) {
  double next(double ti, (double, double) a, (double, double) b) => ti + math.pow(math.max(1e-6, _dist(a, b)), 0.5);
  const t0 = 0.0;
  final t1 = next(t0, p0, p1), t2 = next(t1, p1, p2), t3 = next(t2, p2, p3);
  final tt = t1 + (t2 - t1) * t;
  (double, double) lerp((double, double) a, (double, double) b, double ta, double tb) =>
      (((tb - tt) * a.$1 + (tt - ta) * b.$1) / (tb - ta), ((tb - tt) * a.$2 + (tt - ta) * b.$2) / (tb - ta));
  final a1 = lerp(p0, p1, t0, t1), a2 = lerp(p1, p2, t1, t2), a3 = lerp(p2, p3, t2, t3);
  final b1 = lerp(a1, a2, t0, t2), b2 = lerp(a2, a3, t1, t3);
  return lerp(b1, b2, t1, t2);
}
