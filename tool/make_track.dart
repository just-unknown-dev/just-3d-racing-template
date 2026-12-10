// Writes the circuit and its cars: assets/prefabs/cars/car_*.prefab.json
// (a car each livery: its model, collider, body, wheeled vehicle and race
// car, and its four wheels), assets/scenes/circuit.scene.json and
// assets/scenes/scenes.json. Components are saved through the engine's own
// definitions, so the files are exactly what the game and the editor read.
// Run tool/make_models.dart first, then this (it needs Flutter, hence the
// test runner):
//
//   flutter test tool/make_track.dart
//
// Once the track has been reshaped in the editor, writing it again starts
// it over.
//
// Engine axes: metres, +Y down — "up" is negative y. The ground's top is at
// y = 0. A car faces -Z at yaw 0; the start line is at the origin, the grid
// behind it, the cars running along -Z.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_racing_kit/just_racing_kit.dart';

import 'circuit.dart';

/// The cars, in grid order: livery, name, and how well the computer drives
/// it (the first is the player's).
const _cars = [
  ('coral', 'You', 0.9),
  ('teal', 'Teal', 0.92),
  ('gold', 'Gold', 0.86),
  ('violet', 'Violet', 0.8),
  ('snow', 'Snow', 0.74),
];

/// Where a car model's wheels and body are (tool/make_models.dart), in the
/// engine's axes.
final _shape = CarShape(
  bodyMin: Vector3(-0.9, -1.32, -2.22),
  bodyMax: Vector3(0.9, -0.26, 2.18),
  frontLeftWheel: Vector3(0.82, -0.34, -1.35),
  rearLeftWheel: Vector3(0.82, -0.34, 1.3),
  frontRadius: 0.34,
  rearRadius: 0.34,
  wheelWidth: 0.26,
);

final List<(String, String?, List<Component>)> _entities = [];

void _add(String name, List<Component> components, {String? parent}) => _entities.add((name, parent, components));

/// The yaw that faces -Z along (dx, dz).
double _yaw(double dx, double dz) => TrackLine.yawOf(dx, dz);

TransformComponent _at(double x, double y, double z, {double yaw = 0, Vector3? scale}) {
  final t = TransformComponent(position: Vector3(x, y, z), scale: scale);
  if (yaw != 0) t.setEuler(0, yaw, 0);
  return t;
}

/// A rotation turning +Z to [direction].
Quaternion _facing(Vector3 direction) {
  final d = Vector3.copy(direction)..normalize();
  final forward = Vector3(0, 0, 1);
  final axis = forward.cross(d);
  final angle = math.acos(forward.dot(d).clamp(-1.0, 1.0));
  return axis.length < 1e-9 ? Quaternion.identity() : Quaternion.axisAngle(axis..normalize(), angle);
}

void _world() {
  _add('Sun', [
    TransformComponent(position: Vector3(0, -60, 0))..setRotation(_facing(Vector3(-0.45, 1, 0.55))),
    Light3DComponent(kind: Light3DKind.directional, intensity: 2.6, color: const Color(0xFFFFEBCF)),
  ]);
  _add('Sky', [
    EnvironmentComponent(
      zenith: const Color(0xFF5E9BE8),
      horizon: const Color(0xFFDDE8F2),
      ground: const Color(0xFF6E8A55),
      ambientSky: const Color(0xFF4C5989),
      ambientGround: const Color(0xFF4E5A3E),
      fog: true,
      fogColor: const Color(0xFFD5E2EE),
      fogDensity: 0.002,
      fogStart: 240,
      exposure: 0.85,
      reflections: true,
      reflectionStrength: 0.2,
    ),
  ]);
  _add('Music', [AudioStreamComponent(path: 'assets/audio/music.wav', volume: 0.18)]);
  // Grass under it all; its top at y = 0, round the circuit's middle.
  _add('Ground', [
    TransformComponent(),
    ModelComponent(model: 'assets/models/track/ground.glb'),
    Collider3DComponent(size: Vector3(1200, 1, 1200), offset: Vector3(-140, 0.5, -55)),
    // Static, with friction 1: Jolt takes a tyre's grip with the surface's
    // (their geometric mean), and the cars and the computer's driving are
    // tuned for a full-grip road — the default 0.5 leaves them 70 % of it,
    // and they spin. The grass holds a car back by the race's off-road
    // drag, not by slipping.
    RigidBody3DComponent(bodyType: Body3DType.static, friction: 1),
  ]);
  _add('Road', [TransformComponent(), ModelComponent(model: 'assets/models/track/road.glb', castShadows: false)]);
}

void _track(List<CircuitPoint> points) {
  _add('Track', [
    TransformComponent(),
    RaceTrack3DComponent(laps: 3, trackName: 'Coral Bay', halfWidth: roadHalfWidth + kerbWidth * 0.5, offRoadDrag: 1.0),
  ]);
  // The racing line: a point every 12 m, the first on the start line.
  _add('Racing Line', [TransformComponent()], parent: 'Track');
  var order = 0;
  for (var i = 0; i < points.length; i += 6) {
    final p = points[i];
    _add('Line $order', [TransformComponent(position: Vector3(p.x, 0, p.z)), RaceWaypoint3DComponent(order: order)],
        parent: 'Racing Line');
    order++;
  }
  _add('Grid', [TransformComponent()], parent: 'Track');
  for (var slot = 0; slot < gridSize; slot++) {
    final g = gridPlace(points, slot);
    _add('Grid $slot', [_at(g.x, 0, g.z, yaw: _yaw(g.dx, g.dz)), RaceGridSlot3DComponent(slot: slot)], parent: 'Grid');
  }
}

/// A wall each side [barrierOffset] from the middle: boxes along the road,
/// as long as it runs straight (at most 30 m), drawn and solid.
void _barriers(List<CircuitPoint> points) {
  _add('Barriers', [TransformComponent()]);
  final n = points.length;
  var count = 0;
  for (final side in const [-1.0, 1.0]) {
    var i = 0;
    while (i < n) {
      final start = points[i];
      var j = i + 1;
      // Grow the wall while the road keeps its heading (3°) and it stays
      // under 30 m.
      while (j < n) {
        final p = points[j % n];
        final turn = math.acos((start.dx * p.dx + start.dz * p.dz).clamp(-1.0, 1.0));
        final (ax, az) = start.offset(side * barrierOffset);
        final (bx, bz) = p.offset(side * barrierOffset);
        final len = math.sqrt((bx - ax) * (bx - ax) + (bz - az) * (bz - az));
        if (turn > 3 * math.pi / 180 || len > 30) break;
        j++;
      }
      if (j == i + 1) j = i + 2;
      final end = points[j % n];
      final (ax, az) = start.offset(side * barrierOffset);
      final (bx, bz) = end.offset(side * barrierOffset);
      final dx = bx - ax, dz = bz - az;
      final len = math.sqrt(dx * dx + dz * dz);
      if (len > 0.05) {
        _add('Wall ${count++}', [
          _at((ax + bx) / 2, -0.5, (az + bz) / 2, yaw: _yaw(dx / len, dz / len), scale: Vector3(0.6, 1, len + 0.35)),
          ModelComponent(model: 'assets/models/track/barrier.glb'),
          Collider3DComponent(size: Vector3(1, 1, 1)),
        ], parent: 'Barriers');
      }
      i = j;
    }
  }
}

void _scenery(List<CircuitPoint> points) {
  // Tyre stacks outside the barriers of the tightest corners.
  _add('Tyres', [TransformComponent()]);
  var tyres = 0;
  for (var i = 0; i < points.length; i += 2) {
    final p = points[i];
    if (p.curvature.abs() < 1 / 45) continue;
    // The outside of a right-hander is on the left.
    final (x, z) = p.offset(-p.curvature.sign * (barrierOffset + 0.9));
    _add('Tyres ${tyres++}', [_at(x, 0, z), ModelComponent(model: 'assets/models/track/tyres.glb')], parent: 'Tyres');
  }

  // The grandstands along the start straight, on its left (+X), facing it.
  _add('Grandstand North', [_at(26, 0, -21), ModelComponent(model: 'assets/models/track/grandstand.glb')]);
  _add('Grandstand South', [_at(26, 0, 13), ModelComponent(model: 'assets/models/track/grandstand.glb')]);
  final start = points.first;
  _add('Start Gantry', [
    _at(start.x, 0, start.z, yaw: _yaw(start.dx, start.dz)),
    ModelComponent(model: 'assets/models/track/gantry.glb'),
  ]);

  // Boards facing the road, outside the corners' exits.
  _add('Boards', [TransformComponent()]);
  final length = lapLength(points);
  var boards = 0;
  for (final at in const [0.16, 0.3, 0.45, 0.62, 0.78, 0.9]) {
    final p = points[(at * length / 2).round() % points.length];
    final side = p.curvature >= 0 ? -1.0 : 1.0;
    final (x, z) = p.offset(side * (barrierOffset + 3));
    _add('Board ${boards++}', [
      _at(x, 0, z, yaw: _yaw(p.dx, p.dz) + math.pi / 2),
      ModelComponent(model: 'assets/models/track/board.glb'),
    ], parent: 'Boards');
  }

  // Trees wherever there is room: not within 22 m of the road's middle,
  // not on the grandstands, on the grass.
  _add('Trees', [TransformComponent()]);
  final random = math.Random(7);
  var trees = 0;
  for (var attempt = 0; attempt < 3000 && trees < 170; attempt++) {
    final x = -140 + (random.nextDouble() * 2 - 1) * 420;
    final z = -55 + (random.nextDouble() * 2 - 1) * 380;
    if (x > 18 && x < 40 && z > -40 && z < 32) continue;
    var near = double.infinity;
    for (final p in points) {
      final d = (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z);
      if (d < near) near = d;
    }
    if (math.sqrt(near) < barrierOffset + 8) continue;
    final s = 0.8 + random.nextDouble() * 0.5;
    _add('Tree ${trees++}', [
      _at(x, 0, z, yaw: random.nextDouble() * math.pi * 2, scale: Vector3(s, s, s)),
      ModelComponent(model: random.nextBool() ? 'assets/models/track/pine.glb' : 'assets/models/track/tree.glb'),
    ], parent: 'Trees');
  }
}

/// The cars on the grid, as instances of their prefabs; the first the
/// player's.
void _lineUp(List<CircuitPoint> points, EngineContext context) {
  for (var slot = 0; slot < _cars.length; slot++) {
    final (livery, name, skill) = _cars[slot];
    final g = gridPlace(points, slot);
    final race = RaceCar3DComponent(
      driver: slot == 0 ? RaceDriverKind.human : RaceDriverKind.ai,
      displayName: name,
      skill: skill,
      grid: slot,
    );
    final fields = (context.definitions.encode(race)!['fields'] as Map).cast<String, Object?>();
    _instances.add({
      'name': 'Car $slot',
      'parentName': null,
      'prefab': PrefabInstance(
        path: 'assets/prefabs/cars/car_$livery.prefab.json',
        overrides: [
          PrefabOverride(target: 'car', component: 'TransformComponent', field: 'position', value: {'x': g.x, 'y': -0.3, 'z': g.z}),
          PrefabOverride(
            target: 'car',
            component: 'TransformComponent',
            field: 'rotation',
            value: {'x': 0.0, 'y': _yaw(g.dx, g.dz), 'z': 0.0},
          ),
          for (final key in const ['driver', 'displayName', 'skill', 'grid']) PrefabOverride(target: 'car', component: 'RaceCar3DComponent', field: key, value: fields[key]),
        ],
      ).toJson(),
    });
  }
}

final List<Map<String, dynamic>> _instances = [];

/// How the cars drive: the kit's racing car, its rear holding on better
/// than its front, so a car pushed too hard runs a little wide rather than
/// spinning — kind to players on a keyboard or a touch screen, and to the
/// computer's drivers on full throttle out of a corner.
final CarHandling handling = CarHandling.of(CarClass.race).copyWith(rearGrip: 1.6);

/// A car's prefab: the body (model, collider, rigid body, wheeled vehicle,
/// race car) and its four wheels.
PrefabFile _carPrefab(String livery, String name, EngineContext context) {
  final h = handling;
  Map<String, dynamic> enc(Component c) => context.definitions.encode(c)!;
  final wheels = [
    ('wheel_fl', 'Wheel FL', Vector3(0.82, -0.34, -1.35)),
    ('wheel_fr', 'Wheel FR', Vector3(-0.82, -0.34, -1.35)),
    ('wheel_rl', 'Wheel RL', Vector3(0.82, -0.34, 1.3)),
    ('wheel_rr', 'Wheel RR', Vector3(-0.82, -0.34, 1.3)),
  ];
  return PrefabFile(
    name: name,
    entities: [
      PrefabEntity(
        id: 'car',
        name: name,
        components: [
          enc(TransformComponent()),
          enc(ModelComponent(model: 'assets/models/cars/car_$livery.glb')),
          for (final c in CarSetup.physics(_shape, h)) enc(c),
          enc(CarSetup.race(h, carId: 'car_$livery', displayName: name)),
        ],
      ),
      for (var i = 0; i < wheels.length; i++)
        PrefabEntity(
          id: wheels[i].$1,
          name: wheels[i].$2,
          parent: 'car',
          components: [
            enc(TransformComponent(position: wheels[i].$3)),
            enc(VehicleWheel3DComponent(wheel: i)),
            enc(ModelComponent(model: 'assets/models/cars/wheel.glb')),
          ],
        ),
    ],
  );
}

void main() {
  test('writes the cars, the circuit and the play order', () async {
    final context = EngineContext()
      ..install(Graphics3D())
      ..install(Physics3D())
      ..install(RacingKit.extension);
    final points = sampleCircuit();

    Directory('assets/prefabs/cars').createSync(recursive: true);
    for (final (livery, _, _) in _cars) {
      final name = '${livery[0].toUpperCase()}${livery.substring(1)}';
      File('assets/prefabs/cars/car_$livery.prefab.json').writeAsStringSync(_carPrefab(livery, name, context).encode());
    }

    _world();
    _track(points);
    _barriers(points);
    _scenery(points);
    _lineUp(points, context);
    final scene = {
      'version': SceneFormat.current,
      'name': 'circuit',
      'mode': '3d',
      'entities': [
        for (final (name, parent, components) in _entities)
          {
            'name': name,
            'parentName': parent,
            'components': [for (final c in components) context.definitions.encode(c)!],
          },
        ..._instances,
      ],
    };
    const encoder = JsonEncoder.withIndent('  ');
    Directory('assets/scenes').createSync(recursive: true);
    File('assets/scenes/circuit.scene.json').writeAsStringSync('${encoder.convert(scene)}\n');
    File('assets/scenes/scenes.json').writeAsStringSync('${encoder.convert({'scenes': ['circuit']})}\n');
    // ignore: avoid_print
    print('lap ${lapLength(points).toStringAsFixed(0)} m, ${_entities.length + _instances.length} entities');
  });
}
