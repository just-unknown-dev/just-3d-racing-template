// A 3D racing game on just_game_engine: three laps of a circuit against the
// computer's cars, or a time trial against your own ghost — the shipped
// entry point.
//
// Deliberately does NOT import just_game_engine_editor. The editor is a
// developer tool; keeping it out of this file's import graph is what
// guarantees none of it can reach a release build
// (test/release_imports_test.dart checks). To edit the track instead, run
// the other entry point:
//
//     flutter run -t lib/main_editor.dart -d windows
//
// 3D draws with Flutter GPU, switched on in each platform's runner
// (windows/runner/main.cpp, linux/runner/my_application.cc, the Android
// manifest, the iOS and macOS Info.plists). Where it can't run — the web
// for now, a phone without Vulkan — the game shows why instead.
import 'dart:async';

import 'package:flutter/material.dart';

import 'game/game_view.dart';
import 'game/racing_game.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RacingApp());
}

/// The app around the game.
class RacingApp extends StatefulWidget {
  /// The app showing [game] — or, when it is null, starting the game
  /// itself ([RacingGame.start]) and showing it once it runs.
  const RacingApp({super.key, this.game});

  /// A game already running, shown as it is: the caller started it and
  /// disposes it (tests, the editor). Null to start one here.
  final RacingGame? game;

  @override
  State<RacingApp> createState() => _RacingAppState();
}

class _RacingAppState extends State<RacingApp> {
  /// The game this app started, which it disposes; null when it was given
  /// one, or before it is running.
  RacingGame? _started;
  bool _disposed = false;

  RacingGame? get _game => widget.game ?? _started;

  @override
  void initState() {
    super.initState();
    if (widget.game == null) unawaited(_start());
  }

  Future<void> _start() async {
    final game = await RacingGame.start();
    if (_disposed) {
      await game.dispose();
      return;
    }
    setState(() => _started = game);
  }

  @override
  void dispose() {
    _disposed = true;
    final started = _started;
    if (started != null) unawaited(started.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    final reason = game?.unsupportedReason;
    return MaterialApp(
      title: '3D Racing',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFFF5746F), brightness: Brightness.dark),
      home: Scaffold(
        body: game == null
            ? const _Loading()
            : reason == null
            ? GameView(game: game)
            : FallbackScreen(reason: reason),
      ),
    );
  }
}

/// Shown while the game starts: the engine, the controls and the track.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFF15181D),
    child: Center(child: CircularProgressIndicator()),
  );
}
