// Writes the game's models into assets/models/: low-poly shapes made in
// code, so the template carries no binary file nobody can make again (see
// LICENSES.md). The road follows tool/circuit.dart; run this again after
// changing the circuit, then tool/make_track.dart.
//
//   dart run tool/make_models.dart
//
// glTF axes: +Y up, metres; the engine turns a model 180° about X (its +Y
// down, -Z ahead), so here a car faces +Z, its left at +X, and the road's
// engine point (x, z) is (x, -z). Every model stands on its origin but the
// wheel (centred, its axle along X) and the barrier (a 1 m box centred on
// its origin, stretched along the road by its entity).
import 'dart:io';
import 'dart:math' as math;

// Pure Dart, so this script runs without Flutter.
import 'package:just_graphics_engine/fixtures.dart';

import 'circuit.dart';

/// The cars' colours: body, stripe.
const liveries = <String, ((double, double, double), (double, double, double))>{
  'coral': ((0.96, 0.42, 0.40), (0.05, 0.05, 0.09)),
  'teal': ((0.12, 0.64, 0.66), (0.95, 0.95, 0.95)),
  'gold': ((0.98, 0.74, 0.18), (0.05, 0.05, 0.09)),
  'violet': ((0.50, 0.38, 0.86), (0.95, 0.95, 0.95)),
  'snow': ((0.90, 0.91, 0.93), (0.96, 0.42, 0.40)),
};

void main() {
  Directory('assets/models/cars').createSync(recursive: true);
  for (final MapEntry(key: name, value: (body, stripe)) in liveries.entries) {
    _car(name, body, stripe);
  }
  _wheel();
  final points = sampleCircuit();
  _road(points);
  _ground();
  _barrier();
  _scenery();
}

// ── Cars ──────────────────────────────────────────────────────────────────

/// A coupé 4.4 m long and 1.8 m wide facing +Z, standing on its origin; its
/// wheels' centres at x ±0.82, y 0.34, z +1.35 (front) and -1.3 (rear).
void _car(String name, (double, double, double) body, (double, double, double) stripe) {
  final paint = _shiny(body.$1, body.$2, body.$3, roughness: 0.3, metal: 0.25);
  final trim = _matte(stripe.$1, stripe.$2, stripe.$3);
  final dark = _matte(0.08, 0.08, 0.1);
  final glass = _shiny(0.1, 0.13, 0.18, roughness: 0.12, metal: 0.4);
  // The body's side: bumpers, a long bonnet, a short deck.
  final hull = _extrudeX([
    (-2.15, 0.26),
    (2.12, 0.26),
    (2.22, 0.5),
    (2.06, 0.7),
    (0.8, 0.86),
    (-1.55, 0.9),
    (-2.18, 0.82),
  ], -0.9, 0.9);
  // The glasshouse, narrower.
  final cabin = _extrudeX([
    (0.82, 0.85),
    (0.02, 1.27),
    (-0.92, 1.27),
    (-1.5, 0.89),
  ], -0.74, 0.74);
  _write('cars/car_$name', [
    (hull, paint),
    (cabin, glass),
    // The roof in the body's colour, and a stripe down the middle.
    (_box(1.36, 0.05, 0.9, at: (0, 1.29, -0.45)), paint),
    (_box(0.34, 0.02, 2.0, at: (0, 0.885, 1.35)), trim),
    (_box(0.34, 0.02, 0.92, at: (0, 1.32, -0.45)), trim),
    (_box(0.34, 0.02, 0.62, at: (0, 0.9, -1.85)), trim),
    // Stripes along the sides, a roundel on each door.
    for (final x in const [-0.905, 0.905]) ...[
      (_box(0.02, 0.07, 3.3, at: (x, 0.62, 0.05)), trim),
      (_cylinder(0.24, 0.02, 20, at: (x * 1.002, 0.58, -0.1), alongX: true), _matte(0.95, 0.95, 0.95)),
      // Arches round the wheels.
      (_cylinder(0.43, 0.02, 18, at: (x * 1.004, 0.36, 1.35), alongX: true), dark),
      (_cylinder(0.43, 0.02, 18, at: (x * 1.004, 0.36, -1.3), alongX: true), dark),
    ],
    // Lights: white ahead, red behind; a dark grille and diffuser.
    for (final x in const [-0.62, 0.62]) ...[
      (_box(0.42, 0.1, 0.06, at: (x, 0.62, 2.17)), _glow(1, 0.97, 0.86)),
      (_box(0.4, 0.1, 0.06, at: (x, 0.74, -2.17)), _glow(0.95, 0.1, 0.08)),
    ],
    (_box(0.8, 0.14, 0.05, at: (0, 0.42, 2.2)), dark),
    (_box(1.5, 0.14, 0.05, at: (0, 0.36, -2.17)), dark),
    // A wing on two posts.
    (_box(1.7, 0.05, 0.36, at: (0, 1.12, -1.95)), trim),
    for (final x in const [-0.55, 0.55]) (_box(0.06, 0.22, 0.14, at: (x, 0.99, -1.92)), dark),
    // Mirrors.
    for (final x in const [-0.92, 0.92]) (_box(0.14, 0.08, 0.1, at: (x, 0.98, 0.68)), paint),
  ]);
}

/// One wheel, its axle along X: a tyre, a silver rim, a dark hub.
void _wheel() {
  _write('cars/wheel', [
    (_cylinder(0.34, 0.26, 20, alongX: true), _matte(0.07, 0.07, 0.08)),
    (_cylinder(0.22, 0.27, 16, alongX: true), _shiny(0.72, 0.74, 0.78, roughness: 0.3, metal: 0.8)),
    (_cylinder(0.07, 0.28, 10, alongX: true), _matte(0.12, 0.12, 0.14)),
    // Spokes, so a turning wheel shows it turns.
    for (var i = 0; i < 5; i++)
      (_spoke(i * 2 * math.pi / 5), _shiny(0.5, 0.52, 0.56, roughness: 0.4, metal: 0.8)),
  ]);
}

_Mesh _spoke(double angle) {
  final m = _MeshBuilder();
  final c = math.cos(angle), s = math.sin(angle);
  // A flat bar from the hub to the rim, across both faces of the rim.
  for (final x in const [-0.137, 0.137]) {
    final n = x > 0 ? (1.0, 0.0, 0.0) : (-1.0, 0.0, 0.0);
    (double, double, double) p(double r, double w) => (x, c * r - s * w, s * r + c * w);
    m.face([p(0.06, -0.025), p(0.21, -0.025), p(0.21, 0.025), p(0.06, 0.025)], n);
  }
  return m.mesh;
}

// ── The circuit ───────────────────────────────────────────────────────────

/// The road: asphalt, white edge lines, kerbs on the corners, the start
/// line's chequers and the grid's marks; just above the grass.
void _road(List<CircuitPoint> points) {
  final n = points.length;
  final asphalt = _MeshBuilder(), lines = _MeshBuilder(), red = _MeshBuilder(), white = _MeshBuilder();
  (double, double, double) at(CircuitPoint p, double lateral, double height) {
    final (x, z) = p.offset(lateral);
    return (x, height, -z);
  }

  const up = (0.0, 1.0, 0.0);
  for (var i = 0; i < n; i++) {
    final a = points[i], b = points[(i + 1) % n];
    asphalt.face([
      at(a, -roadHalfWidth, 0.03),
      at(a, roadHalfWidth, 0.03),
      at(b, roadHalfWidth, 0.03),
      at(b, -roadHalfWidth, 0.03),
    ], up);
    for (final side in const [-1.0, 1.0]) {
      lines.face([
        at(a, side * (roadHalfWidth - 0.55), 0.036),
        at(a, side * (roadHalfWidth - 0.3), 0.036),
        at(b, side * (roadHalfWidth - 0.3), 0.036),
        at(b, side * (roadHalfWidth - 0.55), 0.036),
      ], up);
    }
    // Kerbs where the road bends, red and white every 4 m.
    final bend = math.max(a.curvature.abs(), b.curvature.abs());
    if (bend > 0.009) {
      final kerb = (i ~/ 2).isEven ? red : white;
      for (final side in const [-1.0, 1.0]) {
        kerb.face([
          at(a, side * roadHalfWidth, 0.045),
          at(a, side * (roadHalfWidth + kerbWidth), 0.045),
          at(b, side * (roadHalfWidth + kerbWidth), 0.045),
          at(b, side * roadHalfWidth, 0.045),
        ], up);
      }
    }
  }
  // The start line: two rows of chequers across the road at the first point.
  final start = points.first;
  final blackSquares = _MeshBuilder(), whiteSquares = _MeshBuilder();
  const squares = 14;
  const size = roadHalfWidth * 2 / squares;
  for (var row = 0; row < 2; row++) {
    for (var col = 0; col < squares; col++) {
      final l0 = -roadHalfWidth + col * size, l1 = l0 + size;
      final f0 = row * size - size, f1 = f0 + size;
      // Along the road from the start point, forward by f, right by l.
      (double, double, double) q(double l, double f) {
        final (x, z) = start.offset(l);
        return (x + start.dx * f, 0.05, -(z + start.dz * f));
      }

      ((row + col).isEven ? blackSquares : whiteSquares).face([q(l0, f0), q(l1, f0), q(l1, f1), q(l0, f1)], up);
    }
  }
  // The grid: a white bracket in front of each slot.
  for (var slot = 0; slot < gridSize; slot++) {
    final g = gridPlace(points, slot);
    final rx = g.dz, rz = -g.dx; // the right
    (double, double, double) q(double l, double f) => (g.x + rx * l + g.dx * f, 0.05, -(g.z + rz * l + g.dz * f));
    // Across, in front of the car's nose (2.4 m ahead of its middle), and
    // two short arms back along its sides.
    lines.face([q(-1.3, 2.6), q(1.3, 2.6), q(1.3, 2.35), q(-1.3, 2.35)], up);
    for (final side in const [-1.0, 1.0]) {
      lines.face([q(side * 1.3, 2.6), q(side * 1.05, 2.6), q(side * 1.05, 1.4), q(side * 1.3, 1.4)], up);
    }
  }
  _write('track/road', [
    (asphalt.mesh, _matte(0.2, 0.21, 0.23, roughness: 0.92)),
    (lines.mesh, _matte(0.93, 0.93, 0.9)),
    (red.mesh, _matte(0.86, 0.2, 0.17)),
    (white.mesh, _matte(0.93, 0.93, 0.9)),
    (blackSquares.mesh, _matte(0.06, 0.06, 0.07)),
    (whiteSquares.mesh, _matte(0.95, 0.95, 0.95)),
  ]);
}

/// Grass 1.2 km square round the circuit, mown in stripes.
void _ground() {
  const half = 600.0, stripe = 20.0;
  // Centred on the circuit's middle (engine -140, -55).
  const cx = -140.0, cz = 55.0;
  final light = _MeshBuilder(), dark = _MeshBuilder();
  const up = (0.0, 1.0, 0.0);
  var i = 0;
  for (var x = -half; x < half; x += stripe, i++) {
    (i.isEven ? light : dark).face([
      (cx + x, 0.0, cz - half),
      (cx + x + stripe, 0.0, cz - half),
      (cx + x + stripe, 0.0, cz + half),
      (cx + x, 0.0, cz + half),
    ], up);
  }
  _write('track/ground', [
    (light.mesh, _matte(0.35, 0.56, 0.26, roughness: 0.95)),
    (dark.mesh, _matte(0.31, 0.51, 0.23, roughness: 0.95)),
  ]);
}

/// A wall 1 m each way centred on its origin, stretched by its entity:
/// concrete with a coral band along the top.
void _barrier() {
  _write('track/barrier', [
    (_box(1, 0.72, 1, at: (0, -0.14, 0)), _matte(0.66, 0.66, 0.68)),
    (_box(1.002, 0.28, 1.0, at: (0, 0.36, 0)), _matte(0.96, 0.42, 0.40)),
  ]);
}

void _scenery() {
  final bark = _matte(0.4, 0.27, 0.16);
  // A pine 7 m tall and a round tree 6 m tall.
  _write('track/pine', [
    (_cylinder(0.25, 1.6, 8, at: (0, 0.8, 0)), bark),
    (_cone(2.2, 3.4, 9, at: (0, 1.3, 0)), _matte(0.16, 0.4, 0.24)),
    (_cone(1.6, 2.8, 9, at: (0, 3.4, 0)), _matte(0.18, 0.44, 0.26)),
  ]);
  _write('track/tree', [
    (_cylinder(0.28, 2.6, 8, at: (0, 1.3, 0)), bark),
    (_sphere(2.2, 10, 6, at: (0, 3.8, 0)), _matte(0.3, 0.55, 0.22)),
    (_sphere(1.4, 8, 5, at: (1.1, 4.5, 0.6)), _matte(0.34, 0.6, 0.24)),
  ]);
  // A stack of three tyres.
  _write('track/tyres', [
    for (var i = 0; i < 3; i++) (_cylinder(0.42, 0.26, 14, at: (0, 0.13 + i * 0.27, 0)), _matte(0.08, 0.08, 0.09)),
    (_cylinder(0.2, 0.83, 10, at: (0, 0.41, 0)), _matte(0.94, 0.94, 0.94)),
  ]);
  // A grandstand 30 m long (along Z), its seats facing -X, its back at +X.
  final seats = _matte(0.96, 0.42, 0.40), seatsAlt = _matte(0.9, 0.9, 0.92), steel = _shiny(0.55, 0.57, 0.6);
  _write('track/grandstand', [
    for (var row = 0; row < 7; row++)
      (_box(1.2, 0.5, 30, at: (row * 1.2, 0.5 + row * 0.55, 0)), row.isEven ? seats : seatsAlt),
    (_box(9.2, 0.2, 31, at: (3.6, 7.2, 0)), steel),
    (_box(0.3, 7.2, 31, at: (8.0, 3.6, 0)), _matte(0.3, 0.32, 0.36)),
    for (final z in const [-15.0, -5.0, 5.0, 15.0]) (_box(0.2, 7.2, 0.2, at: (0.0, 3.6, z)), steel),
  ]);
  // The start gantry across the road at the line: two posts, a beam, five
  // lamps.
  _write('track/gantry', [
    for (final x in const [-9.5, 9.5]) (_box(0.5, 6.4, 0.5, at: (x, 3.2, 0)), _matte(0.12, 0.12, 0.15)),
    (_box(19.5, 1.1, 0.7, at: (0, 6.2, 0)), _matte(0.12, 0.12, 0.15)),
    (_box(8.0, 0.6, 0.06, at: (0, 6.2, 0.36)), _matte(0.96, 0.42, 0.40)),
    for (var i = 0; i < 5; i++) (_cylinder(0.24, 0.12, 12, at: (-2.6 + i * 1.3, 5.5, 0.3), alongZ: true), _glow(0.95, 0.15, 0.12)),
  ]);
  // A board on two legs beside the track, 8 m wide.
  _write('track/board', [
    (_box(8, 2.2, 0.2, at: (0, 2.0, 0)), _matte(0.05, 0.05, 0.09)),
    (_box(7.6, 0.5, 0.22, at: (0, 2.2, 0)), _matte(0.96, 0.42, 0.40)),
    for (final x in const [-3.4, 3.4]) (_box(0.18, 1.0, 0.18, at: (x, 0.5, 0)), _matte(0.3, 0.32, 0.36)),
  ]);
}

// ── Writing ───────────────────────────────────────────────────────────────

typedef _Mesh = ({List<double> positions, List<double> normals, List<int> indices});

void _write(String name, List<(_Mesh, Map<String, dynamic>)> parts) {
  final w = GlbWriter();
  final primitives = <Map<String, dynamic>>[];
  var triangles = 0;
  for (var i = 0; i < parts.length; i++) {
    final (mesh, pbr) = parts[i];
    if (mesh.indices.isEmpty) continue;
    final emissive = pbr['emissive'];
    final material = Map.of(pbr)..remove('emissive');
    final big = mesh.positions.length ~/ 3 > 65535;
    primitives.add({
      'attributes': {
        'POSITION': w.addFloats(mesh.positions, 'VEC3', withBounds: true),
        'NORMAL': w.addFloats(mesh.normals, 'VEC3'),
      },
      'indices': w.addInts(mesh.indices, 'SCALAR', big ? 5125 : 5123, indices: true),
      'material': w.addMaterial({
        'name': '${name.split('/').last}_$i',
        'pbrMetallicRoughness': material,
        'emissiveFactor': ?emissive,
      }),
    });
    triangles += mesh.indices.length ~/ 3;
  }
  final m = w.addMesh(primitives, name: name.split('/').last);
  w.setScene([w.addNode({'name': name.split('/').last, 'mesh': m})]);
  final file = File('assets/models/$name.glb')..parent.createSync(recursive: true);
  file.writeAsBytesSync(w.toGlb());
  stdout.writeln('${file.path}: $triangles triangles');
}

/// Flat-shaded faces, each wound to face its normal.
final class _MeshBuilder {
  final List<double> positions = [], normals = [];
  final List<int> indices = [];

  _Mesh get mesh => (positions: positions, normals: normals, indices: indices);

  /// A convex polygon facing [n].
  void face(List<(double, double, double)> polygon, (double, double, double) n) {
    final base = positions.length ~/ 3;
    for (final p in polygon) {
      positions.addAll([p.$1, p.$2, p.$3]);
      normals.addAll([n.$1, n.$2, n.$3]);
    }
    final a = polygon[0];
    for (var i = 1; i + 1 < polygon.length; i++) {
      final b = polygon[i], c = polygon[i + 1];
      // Which way the triangle faces as listed; turned round if not [n].
      final ux = b.$1 - a.$1, uy = b.$2 - a.$2, uz = b.$3 - a.$3;
      final vx = c.$1 - a.$1, vy = c.$2 - a.$2, vz = c.$3 - a.$3;
      final cx = uy * vz - uz * vy, cy = uz * vx - ux * vz, cz = ux * vy - uy * vx;
      final facing = cx * n.$1 + cy * n.$2 + cz * n.$3;
      indices.addAll(facing >= 0 ? [base, base + i, base + i + 1] : [base, base + i + 1, base + i]);
    }
  }
}

/// [profile] — a convex outline in (z, y) — made solid from x [x0] to [x1].
_Mesh _extrudeX(List<(double, double)> profile, double x0, double x1) {
  final m = _MeshBuilder();
  m
    ..face([for (final (z, y) in profile) (x1, y, z)], (1, 0, 0))
    ..face([for (final (z, y) in profile) (x0, y, z)], (-1, 0, 0));
  var cz = 0.0, cy = 0.0;
  for (final (z, y) in profile) {
    cz += z / profile.length;
    cy += y / profile.length;
  }
  for (var i = 0; i < profile.length; i++) {
    final (az, ay) = profile[i];
    final (bz, by) = profile[(i + 1) % profile.length];
    // The edge's normal, away from the middle.
    var nz = by - ay, ny = -(bz - az);
    final len = math.sqrt(nz * nz + ny * ny);
    nz /= len;
    ny /= len;
    if (((az + bz) / 2 - cz) * nz + ((ay + by) / 2 - cy) * ny < 0) {
      nz = -nz;
      ny = -ny;
    }
    m.face([(x0, ay, az), (x1, ay, az), (x1, by, bz), (x0, by, bz)], (0, ny, nz));
  }
  return m.mesh;
}

/// A box [x] by [y] by [z] about [at].
_Mesh _box(double x, double y, double z, {(double, double, double) at = (0, 0, 0)}) {
  final m = _MeshBuilder();
  final (ox, oy, oz) = at;
  final hx = x / 2, hy = y / 2, hz = z / 2;
  m
    ..face([(ox + hx, oy - hy, oz - hz), (ox + hx, oy + hy, oz - hz), (ox + hx, oy + hy, oz + hz), (ox + hx, oy - hy, oz + hz)], (1, 0, 0))
    ..face([(ox - hx, oy - hy, oz - hz), (ox - hx, oy + hy, oz - hz), (ox - hx, oy + hy, oz + hz), (ox - hx, oy - hy, oz + hz)], (-1, 0, 0))
    ..face([(ox - hx, oy + hy, oz - hz), (ox + hx, oy + hy, oz - hz), (ox + hx, oy + hy, oz + hz), (ox - hx, oy + hy, oz + hz)], (0, 1, 0))
    ..face([(ox - hx, oy - hy, oz - hz), (ox + hx, oy - hy, oz - hz), (ox + hx, oy - hy, oz + hz), (ox - hx, oy - hy, oz + hz)], (0, -1, 0))
    ..face([(ox - hx, oy - hy, oz + hz), (ox + hx, oy - hy, oz + hz), (ox + hx, oy + hy, oz + hz), (ox - hx, oy + hy, oz + hz)], (0, 0, 1))
    ..face([(ox - hx, oy - hy, oz - hz), (ox + hx, oy - hy, oz - hz), (ox + hx, oy + hy, oz - hz), (ox - hx, oy + hy, oz - hz)], (0, 0, -1));
  return m.mesh;
}

/// A sphere of [radius] about [at], smooth.
_Mesh _sphere(double radius, int segments, int rings, {(double, double, double) at = (0, 0, 0)}) {
  final positions = <double>[], normals = <double>[], indices = <int>[];
  for (var r = 0; r <= rings; r++) {
    final theta = math.pi * r / rings;
    for (var s = 0; s <= segments; s++) {
      final phi = 2 * math.pi * s / segments;
      final n = [math.sin(theta) * math.sin(phi), math.cos(theta), math.sin(theta) * math.cos(phi)];
      positions.addAll([n[0] * radius + at.$1, n[1] * radius + at.$2, n[2] * radius + at.$3]);
      normals.addAll(n);
    }
  }
  final row = segments + 1;
  for (var r = 0; r < rings; r++) {
    for (var s = 0; s < segments; s++) {
      final a = r * row + s, b = a + row;
      indices.addAll([a, b, a + 1, a + 1, b, b + 1]);
    }
  }
  return (positions: positions, normals: normals, indices: indices);
}

/// A cone of [radius] and [height] standing on [at], flat-shaded.
_Mesh _cone(double radius, double height, int segments, {(double, double, double) at = (0, 0, 0)}) {
  final m = _MeshBuilder();
  final (ox, oy, oz) = at;
  final slope = radius / height;
  for (var s = 0; s < segments; s++) {
    final a0 = 2 * math.pi * s / segments, a1 = 2 * math.pi * (s + 1) / segments, am = (a0 + a1) / 2;
    final nl = math.sqrt(1 + slope * slope);
    m.face([
      (ox + math.sin(a0) * radius, oy, oz + math.cos(a0) * radius),
      (ox + math.sin(a1) * radius, oy, oz + math.cos(a1) * radius),
      (ox, oy + height, oz),
    ], (math.sin(am) / nl, slope / nl, math.cos(am) / nl));
  }
  m.face([
    for (var s = 0; s < segments; s++)
      (ox + math.sin(2 * math.pi * s / segments) * radius, oy, oz + math.cos(2 * math.pi * s / segments) * radius),
  ], (0, -1, 0));
  return m.mesh;
}

/// A capped cylinder of [radius] and [height] about [at], along Y — or X,
/// or Z.
_Mesh _cylinder(
  double radius,
  double height,
  int segments, {
  (double, double, double) at = (0, 0, 0),
  bool alongX = false,
  bool alongZ = false,
}) {
  final positions = <double>[], normals = <double>[], indices = <int>[];
  void put(double x, double y, double z, double nx, double ny, double nz) {
    // Along Y as made; turned to lie along X or Z.
    final (px, py, pz, qx, qy, qz) = alongX
        ? (y, -x, z, ny, -nx, nz)
        : alongZ
        ? (x, z, y, nx, nz, ny)
        : (x, y, z, nx, ny, nz);
    positions.addAll([px + at.$1, py + at.$2, pz + at.$3]);
    normals.addAll([qx, qy, qz]);
  }

  final lo = -height / 2, hi = height / 2;
  for (var s = 0; s <= segments; s++) {
    final phi = 2 * math.pi * s / segments;
    final nx = math.sin(phi), nz = math.cos(phi);
    put(nx * radius, lo, nz * radius, nx, 0, nz);
    put(nx * radius, hi, nz * radius, nx, 0, nz);
  }
  for (var s = 0; s < segments; s++) {
    final a = s * 2;
    indices.addAll([a, a + 2, a + 1, a + 1, a + 2, a + 3]);
  }
  for (final (y, ny) in [(hi, 1.0), (lo, -1.0)]) {
    final centre = positions.length ~/ 3;
    put(0, y, 0, 0, ny, 0);
    for (var s = 0; s <= segments; s++) {
      final phi = 2 * math.pi * s / segments;
      put(math.sin(phi) * radius, y, math.cos(phi) * radius, 0, ny, 0);
    }
    for (var s = 0; s < segments; s++) {
      final a = centre + 1 + s;
      indices.addAll(ny > 0 ? [centre, a, a + 1] : [centre, a + 1, a]);
    }
  }
  // Turning Y to Z (a swap of two axes) mirrors: wind the other way.
  if (alongZ) {
    for (var i = 0; i < indices.length; i += 3) {
      final t = indices[i + 1];
      indices[i + 1] = indices[i + 2];
      indices[i + 2] = t;
    }
  }
  return (positions: positions, normals: normals, indices: indices);
}

/// A colour picked as it looks on screen (sRGB), as glTF's factors take it:
/// linear. Written straight in, every colour would show paler than picked.
double _linear(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

List<double> _factor(double r, double g, double b) => [_linear(r), _linear(g), _linear(b)];

Map<String, dynamic> _matte(double r, double g, double b, {double roughness = 0.85}) => {
  'baseColorFactor': [..._factor(r, g, b), 1.0],
  'metallicFactor': 0.0,
  'roughnessFactor': roughness,
};

Map<String, dynamic> _shiny(double r, double g, double b, {double roughness = 0.35, double metal = 0.7}) => {
  'baseColorFactor': [..._factor(r, g, b), 1.0],
  'metallicFactor': metal,
  'roughnessFactor': roughness,
};

Map<String, dynamic> _glow(double r, double g, double b) => {
  'baseColorFactor': [..._factor(r, g, b), 1.0],
  'metallicFactor': 0.0,
  'roughnessFactor': 0.4,
  'emissive': [for (final c in _factor(r, g, b)) c * 0.9],
};
