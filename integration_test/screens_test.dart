// The game in a real window, drawing with Flutter GPU and running on Jolt:
//   flutter test integration_test -d windows
// The grid in the countdown (build/race_countdown.png); the race from the
// chase camera (build/race_chase.png), the far one (build/race_far.png) and
// the hood (build/race_hood.png); the pause menu (build/race_pause.png); the
// results after a one-lap race (build/race_results.png); and a time trial
// (build/race_trial.png). The player's car is driven by the computer.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_3d_racing_template/game/racing_game.dart';
import 'package:just_3d_racing_template/main.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';
import 'package:just_racing_kit/just_racing_kit.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the circuit, the cars, the HUD, the menus and the results are drawn', (tester) async {
    final game = (await tester.runAsync(() => RacingGame.start(ghosts: GhostStore())))!;
    final service = game.engine.graphics3D!;
    expect(service.isSupported, isTrue, reason: service.unsupportedReason);
    Future<void> loadModels() => tester.runAsync(() async {
      for (final e in game.engine.world.query([ModelComponent])) {
        await service.models.load(e.getComponent<ModelComponent>()!.model);
      }
    });
    await loadModels();
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: RacingApp(game: game)));

    Future<void> wait(int frames) async {
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> shot(String name) async {
      await tester.runAsync(() async => service.sceneRenderer.lastFrame);
      await tester.pump(const Duration(milliseconds: 16));
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      final png = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        File('build/$name.png').writeAsBytesSync(png.buffer.asUint8List());
      }
      final px = (await tester.runAsync(() => readPixels(image)))!;
      // ignore: avoid_print
      print('SHOT $name ${image.width}x${image.height} centre ${px.atFraction(0.5, 0.5)} '
          'sky ${px.atFraction(0.5, 0.08)} ${service.renderer.stats}');
    }

    void computerDrives() => game.playerRace!
      ..driver = RaceDriverKind.ai
      ..skill = 1;

    void press(String button) => game.engine.input.onScreen.setButton(button, true);
    void release(String button) => game.engine.input.onScreen.setButton(button, false);

    computerDrives();
    await wait(80);
    expect(game.state.phase, RacePhase.countdown);
    await shot('race_countdown');
    expect(service.renderer.stats.instances, greaterThan(50));

    // Into the race, then the first corners.
    await wait(60 * 9);
    expect(game.state.phase, RacePhase.racing);
    await shot('race_chase');

    press('cam');
    await wait(2);
    release('cam');
    await wait(40);
    await shot('race_far');
    press('cam');
    await wait(2);
    release('cam');
    await wait(40);
    await shot('race_hood');
    press('cam');
    await wait(2);
    release('cam');

    press('pause');
    await wait(2);
    release('pause');
    await wait(20);
    expect(game.isPaused, isTrue);
    await shot('race_pause');
    press('pause');
    await wait(2);
    release('pause');
    await wait(5);
    expect(game.isPaused, isFalse);

    // A one-lap race, to the results.
    await tester.runAsync(() => game.startRace(RaceMode.race));
    await loadModels();
    computerDrives();
    await wait(2);
    game.state.laps = 1;
    var over = false;
    game.engine.world.events.on<RaceOverEvent>((_) => over = true);
    for (var i = 0; i < 60 * 80 && !over; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(over, isTrue);
    await wait(60 * 3);
    await shot('race_results');

    // A time trial: the player's car alone.
    await tester.runAsync(() => game.startRace(RaceMode.timeTrial));
    await loadModels();
    computerDrives();
    await wait(60 * 7);
    expect(game.engine.world.query(const [RaceCar3DComponent]), hasLength(1));
    await shot('race_trial');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(game.dispose);
  });
}
