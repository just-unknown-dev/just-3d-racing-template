// The game headless: it boots without a GPU on real Jolt physics, the five
// cars on the grid and on their wheels; its controls have what the kit
// reads; the gas on the touch controls drives the player's car off the
// line; the computer drives all five cars three laps round the circuit to
// the flag (the track is drivable: nobody stuck, nobody lost); a time trial
// is the player's car alone against the ghost of its best lap, kept between
// runs; and it boots on the fake physics too.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_3d_racing_template/game/racing_game.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_physics_engine/testing.dart';
import 'package:just_racing_kit/just_racing_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<RacingGame> boot({RaceMode mode = RaceMode.race, Physics3DEngine? physics, GhostStore? ghosts}) async {
    final game = await RacingGame.start(mode: mode, physics: physics, ghosts: ghosts ?? GhostStore(), run: false);
    addTearDown(game.dispose);
    return game;
  }

  /// Fixed steps, each followed by a rendered frame (the cameras, the
  /// sounds); time scaled as the game loop scales it (a pause stops it).
  void step(RacingGame game, {int frames = 60}) {
    for (var i = 0; i < frames; i++) {
      final dt = 1 / 60 * game.engine.time.timeScale;
      game.engine.input.update(1 / 60);
      game.engine.world
        ..update(dt)
        ..frame(dt, 1);
    }
  }

  List<Entity> cars(RacingGame game) => game.engine.world.query(const [RaceCar3DComponent]).toList();

  test('it boots without a GPU, on Jolt, five cars on the grid and on their wheels', () async {
    final game = await boot();
    expect(game.unsupportedReason, isNotNull, reason: 'no Flutter GPU in a plain test');
    expect(game.engine.physics3D!.engine, isA<JoltPhysicsEngine>());
    expect(cars(game), hasLength(5));
    expect(game.player!.name, 'Car 0');
    final mine = game.playerRace!;
    expect(mine.driver, RaceDriverKind.human);
    expect(mine.displayName, 'You');
    for (final e in cars(game)) {
      if (!identical(e, game.player)) expect(e.getComponent<RaceCar3DComponent>()!.driver, RaceDriverKind.ai);
    }
    step(game);
    expect(game.state.phase, RacePhase.countdown);
    expect(game.state.laps, 3);
    expect(game.state.trackName, 'Coral Bay');
    expect(game.state.standings, hasLength(5));
    for (final e in cars(game)) {
      final vehicle = e.getComponent<WheeledVehicle3DComponent>()!;
      expect(vehicle.state.wheels.where((w) => w.hasContact), hasLength(4), reason: '${e.name} on its wheels');
      final y = e.getComponent<TransformComponent>()!.position.y;
      expect(y, inInclusiveRange(-1.2, 0), reason: '${e.name} on the road, not under it');
    }
    // The chase camera on the player's car.
    expect(identical(game.camera.target, game.player), isTrue);
  });

  test('the controls have every action the kit and the view read', () async {
    final asset = InputActionAsset.parse(await rootBundle.loadString(RacingGame.inputAsset));
    for (final name in ['accelerate', 'brake', 'steer', 'handbrake', 'respawn', 'lookBack', 'camera']) {
      expect(asset.findAction('driver/$name'), isNotNull, reason: name);
    }
    expect(asset.findAction('ui/pause'), isNotNull);
  });

  test('the gas on the touch controls drives the car off the line', () async {
    final game = await boot();
    final screen = game.engine.input.onScreen..setButton('gas', true);
    // The countdown, then two seconds of racing.
    step(game, frames: 60 * 5 + 30);
    screen.setButton('gas', false);
    expect(game.state.phase, RacePhase.racing);
    final me = game.playerRace!;
    expect(me.speed, greaterThan(12), reason: 'flat out off the line');
    // From the grid, behind the line, over it.
    expect(me.lap, 1);
    expect(me.trackDistance, greaterThan(3));
    expect(me.wrongWay, isFalse);
  });

  test('the computer drives all five cars three laps to the flag', () async {
    final game = await boot();
    // The player's car too.
    game.playerRace!.driver = RaceDriverKind.ai;
    final respawns = <String, int>{};
    var over = false;
    final events = game.engine.world.events
      ..on<RaceRespawnEvent>((e) => respawns.update(e.car.name ?? '?', (n) => n + 1, ifAbsent: () => 1))
      ..on<RaceOverEvent>((_) => over = true);
    expect(events, isNotNull);
    // Three laps of 1.24 km take about two minutes; give it four.
    for (var s = 0; s < 240 && !over; s++) {
      step(game);
    }
    expect(over, isTrue, reason: 'every car took the flag');
    final finishers = [for (final e in cars(game)) e.getComponent<RaceCar3DComponent>()!];
    for (final c in finishers) {
      expect(c.finished, isTrue, reason: c.displayName);
      expect(c.lapTimes, hasLength(3), reason: c.displayName);
      // A lap of 1.24 km at a racing pace: 30 to 75 s.
      for (final t in c.lapTimes) {
        expect(t, inInclusiveRange(30, 75), reason: '${c.displayName} lap');
      }
    }
    expect({for (final c in finishers) c.place}, {1, 2, 3, 4, 5});
    // The track is drivable: nobody needed putting back more than twice.
    for (final MapEntry(:key, :value) in respawns.entries) {
      expect(value, lessThanOrEqualTo(2), reason: '$key put back $value times');
    }
    // ignore: avoid_print
    print('Race: ${[for (final c in finishers..sort((a, b) => a.place - b.place)) '${c.place}. ${c.displayName} ${c.finishTime.toStringAsFixed(1)} s (best ${c.bestLap.toStringAsFixed(1)})'].join(', ')}; respawns $respawns');
  });

  test("a time trial is the player's car alone, against its best lap kept between runs", () async {
    final ghosts = GhostStore();
    final game = await boot(mode: RaceMode.timeTrial, ghosts: ghosts);
    expect(cars(game), hasLength(1));
    step(game, frames: 2);
    expect(game.state.laps, greaterThan(3), reason: 'lap after lap');
    expect(identical(game.recorder.ghostCar, game.player), isTrue);
    expect(game.bestLap, isNull, reason: 'no lap kept yet');
    // A lap kept from before: shown as the ghost from the start.
    final tape = PoseTape(cars: 1, rate: 20);
    final lap = GhostLap(carId: 'car_coral', time: 52.5, tape: tape);
    expect(tape, isNotNull);
    await ghosts.save('circuit', lap);
    await game.startRace(RaceMode.timeTrial);
    expect(game.bestLap?.time, 52.5);
    expect(game.engine.world.findEntityByName('Ghost'), isNotNull);
    expect(game.recorder.ghost, isNotNull);
    // Back to a race: the whole field, and no ghost.
    await game.startRace(RaceMode.race);
    expect(cars(game), hasLength(5));
    expect(game.recorder.ghostCar, isNull);
    expect(game.engine.world.findEntityByName('Ghost'), isNull);
  });

  test('pausing stops the race clock, resuming starts it', () async {
    final game = await boot();
    step(game, frames: 60 * 4);
    game.pause();
    final clock = game.state.clock;
    step(game, frames: 60);
    expect(game.state.clock, clock);
    expect(game.isPaused, isTrue);
    game.resume();
    step(game, frames: 60);
    expect(game.state.clock, greaterThan(clock + 0.9));
  });

  test('it boots on the fake physics as well', () async {
    final game = await boot(physics: FakePhysics3DEngine());
    step(game, frames: 30);
    expect(game.player, isNotNull);
    expect(cars(game), hasLength(5));
  });

  test('the sounds the game plays are all there', () async {
    for (final name in [
      'engine', 'skid', 'offroad', 'countdown_beep', 'countdown_go', 'lap', 'final_lap', 'finish', 'position_up',
      'wrong_way', 'respawn', 'boost', 'bump', 'crash', 'pause', 'ui_select', 'music',
    ]) {
      final data = await rootBundle.load('assets/audio/$name.wav');
      expect(String.fromCharCodes(Uint8List.view(data.buffer, data.offsetInBytes, 4)), 'RIFF', reason: name);
    }
  });
}
