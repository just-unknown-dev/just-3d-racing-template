import 'dart:async';
import 'dart:math' as math;

import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_racing_kit/just_racing_kit.dart';

import 'racing_game.dart';

/// A looping sound the game keeps playing and steers: its volume and pitch
/// each frame, and where it is for a 3D one.
final class _Loop {
  _Loop(this.path, {this.positional = false});

  final String path;
  final bool positional;
  String? id;
  bool starting = false;

  // Stopped while it was still starting: its id, when it comes, is let go.
  bool dead = false;
  double volume = 0, pitch = 1;
  double _sentVolume = -1, _sentPitch = -1;
}

/// The game's sounds (every one made by tool/make_sounds.dart): each car's
/// engine, its note following its revs (the others' heard from where they
/// are); the player's tyres squealing and the grass under them; a sound for
/// every race event. The music is the scene's own (its Music entity).
class GameAudioSystem extends System implements PerFrame {
  /// The sounds of [game].
  GameAudioSystem(this.game) {
    priority = SystemPriorities.audio;
  }

  /// The game.
  final RacingGame game;

  /// Whether the game is paused: the loops go quiet.
  bool paused = false;

  @override
  List<Type> get requiredComponents => const [TransformComponent, RaceCar3DComponent];

  Engine get _engine => game.engine;

  final Map<Entity, _Loop> _engines = Map.identity();
  final List<_Loop> _tyres = [];
  final List<EventSubscription> _subs = [];

  static String _path(String name) => 'assets/audio/$name.wav';

  @override
  void onAddedToWorld() {
    void on<T extends GameEvent>(void Function(T e) f) => _subs.add(world.events.on<T>(f));
    on<RaceCountdownEvent>((_) => play('countdown_beep', 0.8));
    on<RaceStartEvent>((_) => play('countdown_go', 0.9));
    on<RaceLapEvent>((e) {
      if (_isPlayer(e.car)) play(e.finalLap ? 'final_lap' : 'lap', 0.8);
    });
    on<RaceFinishEvent>((e) {
      if (_isPlayer(e.car)) play('finish', 0.9);
    });
    on<RacePlaceEvent>((e) {
      if (_isPlayer(e.car) && e.to < e.from) play('position_up', 0.5);
    });
    on<RaceWrongWayEvent>((e) {
      if (_isPlayer(e.car) && e.wrongWay) play('wrong_way', 0.7);
    });
    on<RaceRespawnEvent>((e) {
      if (_isPlayer(e.car)) play('respawn', 0.7);
    });
    on<CarBoostEvent>((e) {
      if (_isPlayer(e.car)) play('boost', 0.7);
    });
    on<CarImpactEvent>((e) {
      final near = _isPlayer(e.car) ? 1.0 : _closeness(e.point);
      if (near <= 0) return;
      play(e.strength > 6 ? 'crash' : 'bump', near * (0.35 + math.min(0.6, e.strength / 15)));
    });
  }

  @override
  void onRemovedFromWorld() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    stopAll();
  }

  bool _isPlayer(Entity car) => identical(car, game.player);

  /// 1 beside the camera, 0 from 120 m.
  double _closeness(Vector3 p) => (1 - game.camera.eye.distanceTo(p) / 120).clamp(0.0, 1.0);

  /// A one-shot at [volume].
  void play(String name, double volume) {
    if (volume <= 0.01) return;
    unawaited(_engine.sfx.play(_path(name), volume: volume.clamp(0.0, 1.0)));
  }

  @override
  void update(double deltaTime) {}

  @override
  void frame(double deltaTime, double alpha) {
    forEach((e) {
      final car = e.getComponent<RaceCar3DComponent>()!;
      final vehicle = e.getComponent<WheeledVehicle3DComponent>();
      if (vehicle == null) return;
      final mine = _isPlayer(e);
      final loop = _engines[e] ??= _Loop(_path('engine'), positional: !mine);
      // The note follows the revs, a little higher on the throttle.
      final revs = ((vehicle.rpm - 1000) / 6000).clamp(0.0, 1.0);
      final target = 0.62 + revs * 1.35 + car.throttle.abs() * 0.06;
      loop.pitch += (target - loop.pitch) * (1 - math.exp(-deltaTime * 10));
      loop.volume = paused ? 0 : (mine ? 0.4 + 0.3 * car.throttle.abs() : 0.5 * (0.6 + 0.4 * car.throttle.abs()));
      _drive(loop, e);
      if (mine) {
        if (_tyres.isEmpty) _tyres.addAll([_Loop(_path('skid')), _Loop(_path('offroad'))]);
        var slip = 0.0;
        for (final w in vehicle.state.wheels) {
          if (w.hasContact) slip = math.max(slip, w.lateralSlip.abs());
        }
        final sliding = car.speed > 5 && !car.offRoad ? ((slip - 0.18) * 2.2).clamp(0.0, 1.0) : 0.0;
        _tyres[0]
          ..volume = paused ? 0 : sliding * 0.5
          ..pitch = 0.9 + sliding * 0.2;
        _tyres[1]
          ..volume = paused || !car.offRoad ? 0 : (car.speed / 25).clamp(0.0, 0.7)
          ..pitch = 0.8 + (car.speed / 60).clamp(0.0, 0.6);
        for (final t in _tyres) {
          _drive(t, e);
        }
      }
    });
    _engines.removeWhere((e, loop) {
      if (e.isAlive) return false;
      _stop(loop);
      return true;
    });
  }

  void _drive(_Loop loop, Entity e) {
    final sfx = _engine.sfx;
    final id = loop.id;
    if (id == null) {
      // Started once it is heard; quiet ones wait.
      if (loop.starting || loop.dead || loop.volume <= 0.01) return;
      loop.starting = true;
      final p = e.getComponent<TransformComponent>()!.position;
      unawaited(
        sfx
            .play(
              loop.path,
              loop: true,
              volume: loop.volume,
              pitch: loop.pitch,
              position3D: loop.positional ? Audio3DPosition(p.x, p.y, p.z) : null,
              settings3D: const Audio3DSettings(minDistance: 6, maxDistance: 140),
            )
            .then((id) {
              loop
                ..id = id
                ..starting = false
                .._sentVolume = loop.volume
                .._sentPitch = loop.pitch;
              if (loop.dead || !e.isAlive) {
                if (id != null) unawaited(_engine.sfx.stop(id));
                loop.id = null;
              }
            }),
      );
      return;
    }
    if ((loop.volume - loop._sentVolume).abs() > 0.02) {
      loop._sentVolume = loop.volume;
      unawaited(sfx.setVolume(id, loop.volume));
    }
    if ((loop.pitch - loop._sentPitch).abs() > 0.015) {
      loop._sentPitch = loop.pitch;
      unawaited(sfx.setPitch(id, loop.pitch));
    }
    if (loop.positional) {
      final p = e.getComponent<TransformComponent>()!.position;
      _engine.audio.updateSfxPosition(id, Audio3DPosition(p.x, p.y, p.z));
    }
  }

  void _stop(_Loop loop) {
    loop.dead = true;
    final id = loop.id;
    loop.id = null;
    if (id != null) unawaited(_engine.sfx.stop(id));
  }

  /// Stops every loop: a new race, the editor's Stop.
  void stopAll() {
    _engines.values.forEach(_stop);
    _tyres.forEach(_stop);
    _engines.clear();
    _tyres.clear();
  }
}
