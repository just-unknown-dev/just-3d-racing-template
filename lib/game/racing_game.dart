import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_racing_kit/just_racing_kit.dart';
import 'package:just_storage/just_storage.dart';

import 'game_audio.dart';
import 'store_extensions.g.dart';

/// How the circuit is raced.
enum RaceMode {
  /// Against the computer's cars, three laps from the grid.
  race,

  /// Alone, lap after lap, against the ghost of the best lap so far.
  timeTrial,
}

/// The game: its engine, set up for 3D, and the race on the circuit.
final class RacingGame {
  RacingGame._(this.engine, this._ghosts);

  /// The track the game races on.
  static const String circuit = 'assets/scenes/circuit.scene.json';

  /// The game's controls.
  static const String inputAsset = 'assets/input/game.input.json';

  /// What the game teaches its engine: every component a track or a car
  /// can hold (the engine's own are always there).
  ///
  /// [storeExtensions] is what the installed Asset Store items teach the
  /// engine (lib/game/store_extensions.g.dart, generated from
  /// just_store.lock.json): out of the box the racing kit. A scene that uses
  /// a component with no definition refuses to load, naming it — so a game
  /// that adds its own components adds an extension for them here.
  static const extensions = <ContextExtension>[...storeExtensions];

  /// What the engine knows ([extensions]) and runs: 3D graphics ([device]
  /// stands in for the GPU in tests), 3D physics on Jolt ([physics] stands
  /// in for it in tests; Jolt is built because pubspec.yaml asks) — and of
  /// the engine's own systems, the ones this game uses.
  static EngineConfig config({Physics3DEngine? physics, GpuDevice? device}) => EngineConfig(
    extensions: extensions,
    services: [Graphics3D(device: device), Physics3D(engine: physics)],
    createPhysics: Physics2DEngine.pureDart,
    defaultSystems: const {DefaultSystem.input, DefaultSystem.audio, DefaultSystem.rendering, DefaultSystem.animation},
  );

  /// Builds the engine, loads the controls, and races [level] in [mode]
  /// (unless [level] is null: the editor opens scenes itself); starts it
  /// unless [run] is false (a test steps it, the editor starts it once
  /// attached). [physics] and [device] stand in for Jolt and the GPU in
  /// tests; [ghosts] keeps the best laps (by default in the app's own
  /// storage, or in memory where there is none).
  static Future<RacingGame> start({
    String? level = circuit,
    RaceMode mode = RaceMode.race,
    Physics3DEngine? physics,
    GpuDevice? device,
    AssetBundle? bundle,
    GhostStore? ghosts,
    bool run = true,
  }) async {
    final engine = Engine(config: config(physics: physics, device: device));
    await engine.initialize();
    final assets = bundle ?? rootBundle;
    engine.input.loadAsset(InputActionAsset.parse(await assets.loadString(inputAsset)));
    try {
      await engine.input.attachGamepads();
    } on Object catch (e) {
      debugPrint('No gamepads: $e');
    }
    final game = RacingGame._(engine, ghosts ?? await GhostStore.standard());
    game.registerSystems();
    if (run) engine.start();
    if (level != null) await game.startRace(mode, level: level);
    return game;
  }

  /// The running engine.
  final Engine engine;

  final GhostStore _ghosts;

  /// The chase camera, filming the player's car into the engine's main
  /// camera.
  late final RaceCamera camera = RaceCamera(engine.camera.mainCamera);

  /// The game's sounds.
  late final GameAudioSystem audio = GameAudioSystem(this);

  /// How the race now running is raced.
  RaceMode mode = RaceMode.race;

  /// The track now raced, a scene's asset path.
  String? level;

  /// The player's car, if there is one.
  Entity? get player => _player != null && _player!.isAlive ? _player : null;
  Entity? _player;

  /// Counts races: the view starts afresh when it changes.
  final ValueNotifier<int> raceNumber = ValueNotifier(0);

  /// Why 3D isn't drawn here, or null when it is.
  String? get unsupportedReason => engine.graphics3D?.unsupportedReason;

  /// The race.
  RaceSystem get race => engine.world.getSystem<RaceSystem>()!;

  /// The race's state: phase, clock, laps, standings.
  RaceState get state => race.state;

  /// The recorder: the ghost.
  RaceRecorderSystem get recorder => engine.world.getSystem<RaceRecorderSystem>()!;

  /// The player's race: lap, place, times.
  RaceCar3DComponent? get playerRace => player?.getComponent<RaceCar3DComponent>();

  /// The best lap kept for the track, if any (time trial).
  GhostLap? get bestLap => recorder.best;

  /// The game's systems, made for [engine]: the racing kit's — the drivers,
  /// the race, the camera, the recorder — and the game's sounds. A system
  /// the game adds goes here.
  List<System> systems() => [
    ...RacingKit.systems(sources: _sources, damage: false, seed: 3),
    audio,
  ];

  /// Adds [systems] to the engine's standard ones.
  void registerSystems() {
    systems().forEach(engine.world.addSystem);
    engine.world.getSystem<RaceCameraSystem>()!.cameras.add(camera);
    // Past the flag the computer drives the player's car round.
    engine.world.events.on<RaceFinishEvent>((e) {
      if (identical(e.car, player)) e.car.getComponent<RaceCar3DComponent>()?.driver = RaceDriverKind.ai;
    });
  }

  /// Adds those of [systems] whose kind the world does not have yet. The
  /// editor calls this after a hot reload, so a system just added to the
  /// game runs without a restart.
  void addMissingSystems() {
    final running = {for (final s in engine.world.systems) s.runtimeType};
    for (final system in systems()) {
      if (!running.contains(system.runtimeType)) engine.world.addSystem(system);
    }
  }

  /// Where the player's driving comes from: every keyboard key set, pad and
  /// the on-screen controls.
  List<(InputActions, String)> _sources(int player) => [(engine.input.actions, 'driver')];

  // ── Races ─────────────────────────────────────────────────────────────

  /// Loads [level] (the track raced last, or the circuit) afresh and races
  /// it in [mode]: the countdown starts at once.
  Future<void> startRace(RaceMode mode, {String? level}) async {
    final path = level ?? this.level ?? circuit;
    _clear();
    await SceneLoader.loadAsset(engine.world, path);
    this.level = path;
    await _setUp(mode);
  }

  /// The race again, from the grid.
  Future<void> restart() => startRace(mode);

  void _clear() {
    resume();
    audio.stopAll();
    engine.world.destroyAllEntities();
    _player = null;
    camera
      ..target = null
      ..cut();
    recorder
      ..ghostCar = null
      ..ghost = null
      ..best = null
      ..onBest = null
      ..recordRace = false;
    race.restart();
  }

  /// The race on the world as it is now: the first human car the player's
  /// (the first car when none is), the others the computer's — or, in a
  /// time trial, the player's alone, against its ghost.
  Future<void> _setUp(RaceMode mode) async {
    this.mode = mode;
    final w = engine.world;
    final cars = List.of(w.query(const [RaceCar3DComponent]));
    Entity? mine;
    for (final e in cars) {
      final c = e.getComponent<RaceCar3DComponent>()!;
      if (c.driver == RaceDriverKind.human && (mine == null || c.player < mine.getComponent<RaceCar3DComponent>()!.player)) {
        mine = e;
      }
    }
    mine ??= cars.isEmpty ? null : cars.first;
    _player = mine;
    if (mine != null) {
      mine.getComponent<RaceCar3DComponent>()!
        ..driver = RaceDriverKind.human
        ..player = 0;
    }
    if (mode == RaceMode.timeTrial) {
      for (final e in cars) {
        if (!identical(e, mine)) w.destroyEntity(e);
      }
      // Lap after lap, never finished.
      for (final t in w.query(const [RaceTrack3DComponent])) {
        t.getComponent<RaceTrack3DComponent>()!.laps = 99;
      }
      if (mine != null) await _setUpGhost(mine);
    }
    camera
      ..target = mine
      ..mode = camera.mode == RaceCameraMode.tv || camera.mode == RaceCameraMode.orbit ? RaceCameraMode.chase : camera.mode
      ..cut();
    race
      ..restart()
      ..autoStart = true;
    raceNumber.value++;
  }

  /// The ghost: [car]'s best lap on this track so far, shown see-through,
  /// and every faster lap saved in its place.
  Future<void> _setUpGhost(Entity car) async {
    final track = _trackId;
    recorder
      ..ghostCar = car
      ..recordRace = false
      ..onBest = (lap) {
        unawaited(_ghosts.save(track, lap));
        _buildGhost(lap);
      };
    final saved = await _ghosts.load(track);
    if (saved != null && identical(recorder.ghostCar, car)) {
      recorder.best = saved;
      _buildGhost(saved);
    }
  }

  String get _trackId {
    final name = (level ?? circuit).split('/').last;
    return name.endsWith('.scene.json') ? name.substring(0, name.length - '.scene.json'.length) : name;
  }

  void _buildGhost(GhostLap lap) {
    final w = engine.world;
    final old = recorder.ghost;
    if (old != null) {
      for (final e in [old.body, ...old.wheels]) {
        if (e != null && e.isAlive) w.destroyEntity(e);
      }
    }
    const ghost = {'*': 'assets/materials/ghost.material.json'};
    Entity part(String name, String model) => w.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 100, 0)),
      ModelComponent(model: model, materials: ghost, castShadows: false, visible: false),
    ], name: name);
    final body = part('Ghost', 'assets/models/cars/${lap.carId}.glb');
    final wheels = [for (var i = 0; i < 4; i++) part('Ghost Wheel $i', 'assets/models/cars/wheel.glb')];
    recorder.ghost = CarRig(body, wheels);
  }

  // ── The editor's Play ─────────────────────────────────────────────────

  /// Plays the scene open in the editor as the game races it: its human car
  /// driven from the keyboard, pads and touch, and followed; the others the
  /// computer's.
  Future<void> playScene() async {
    level = null;
    await _setUp(RaceMode.race);
  }

  /// Back from [playScene]: nothing driven or followed.
  void stopScene() {
    resume();
    audio.stopAll();
    _player = null;
    camera
      ..target = null
      ..cut();
    recorder
      ..ghostCar = null
      ..ghost = null
      ..onBest = null;
    race.restart();
  }

  // ── While racing ──────────────────────────────────────────────────────

  /// Cycles the camera: chase, far, hood.
  void cycleCamera() {
    camera
      ..mode = switch (camera.mode) {
        RaceCameraMode.chase => RaceCameraMode.far,
        RaceCameraMode.far => RaceCameraMode.hood,
        _ => RaceCameraMode.chase,
      }
      ..cut();
  }

  /// Whether the race is paused.
  bool get isPaused => audio.paused;

  /// Pauses: time stands still (input still runs, so a pad can unpause)
  /// and the engines go quiet.
  void pause() {
    engine.time.timeScale = 0;
    audio.paused = true;
  }

  /// Resumes.
  void resume() {
    engine.time.timeScale = 1;
    audio.paused = false;
  }

  /// Stops the game and lets everything go.
  Future<void> dispose() => engine.dispose();
}

/// Where the best laps' ghosts are kept, a ghost a track: in the app's own
/// storage, or in memory where there is none (tests, the web without it).
final class GhostStore {
  /// A store writing to [storage]; in memory when it is null.
  GhostStore([this._storage]);

  /// The app's standard storage, or memory where it can't be had.
  static Future<GhostStore> standard() async {
    try {
      return GhostStore(await JustStorage.standard());
    } on Object catch (e) {
      debugPrint('Ghosts kept in memory only: $e');
      return GhostStore();
    }
  }

  final JustKeyValueStorage? _storage;
  final Map<String, String> _memory = {};

  static String _key(String track) => 'just_3d_racing_template.ghost.$track';

  /// [track]'s best lap, or null.
  Future<GhostLap?> load(String track) async {
    String? text = _memory[track];
    try {
      text ??= await _storage?.read(_key(track));
    } on Object catch (e) {
      debugPrint('The ghost could not be read: $e');
    }
    return text == null ? null : GhostLap.decode(text);
  }

  /// Keeps [lap] as [track]'s best.
  Future<void> save(String track, GhostLap lap) async {
    final text = lap.encode();
    _memory[track] = text;
    try {
      await _storage?.write(_key(track), text);
    } on Object catch (e) {
      debugPrint('The ghost could not be saved: $e');
    }
  }
}
