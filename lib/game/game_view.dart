import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_game_engine/just_game_engine.dart' show Entity, EventSubscription, GameWidget, InputSubscription;
import 'package:just_game_engine/widgets.dart' show OnScreenControls;
import 'package:just_racing_kit/just_racing_kit.dart';

import 'racing_game.dart';

const _coral = Color(0xFFF5746F);
const _ink = Color(0xFF07070F);
const _mono = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// A time as m:ss.mmm.
String formatTime(double seconds) {
  if (seconds <= 0) return '-:--.---';
  final ms = (seconds * 1000).round();
  final m = ms ~/ 60000, s = (ms ~/ 1000) % 60, rest = ms % 1000;
  return '$m:${s.toString().padLeft(2, '0')}.${rest.toString().padLeft(3, '0')}';
}

/// 1st, 2nd, 3rd, 4th…
String ordinal(int n) => switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  },
};

/// The game on screen: the 3D view and the HUD over it — the place and the
/// lap, the times, the speed, the countdown, a warning when going the wrong
/// way, the standings — the results at the finish, and the pause menu (Esc,
/// P, Start, or ❚❚ on a touch screen): resume, restart, the other mode, the
/// camera.
class GameView extends StatefulWidget {
  /// Shows [game].
  const GameView({super.key, required this.game});

  /// The running game.
  final RacingGame game;

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final List<EventSubscription> _events = [];
  final List<InputSubscription> _inputs = [];
  bool _paused = false, _results = false;
  double _goTime = 0, _hintTime = 8, _lapToast = 0;
  String _toast = '';
  bool _toastBest = false;
  Duration _last = Duration.zero;
  Timer? _resultsTimer;

  RacingGame get game => widget.game;

  @override
  void initState() {
    super.initState();
    // The HUD follows the race every frame.
    _ticker = createTicker((elapsed) {
      final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _last = elapsed;
      if (!mounted) return;
      setState(() {
        if (!_paused) {
          _goTime = math.max(0, _goTime - dt);
          _hintTime = math.max(0, _hintTime - dt);
          _lapToast = math.max(0, _lapToast - dt);
        }
      });
    })..start();
    final events = game.engine.world.events;
    _events.addAll([
      events.on<RaceStartEvent>((_) => _goTime = 1.2),
      events.on<RaceLapEvent>((e) {
        if (!identical(e.car, game.player)) return;
        _toast = formatTime(e.time);
        _toastBest = e.best;
        _lapToast = 3;
      }),
      events.on<RaceFinishEvent>((e) {
        if (!identical(e.car, game.player)) return;
        _resultsTimer?.cancel();
        _resultsTimer = Timer(const Duration(milliseconds: 1800), () {
          if (mounted) setState(() => _results = true);
        });
      }),
    ]);
    final actions = game.engine.input.actions;
    final pause = actions.tryAction('ui/pause')?.onPerformed((_) => _togglePause());
    final camera = actions.tryAction('driver/camera')?.onPerformed((_) {
      if (!_paused) game.cycleCamera();
    });
    _inputs.addAll([?pause, ?camera]);
    game.raceNumber.addListener(_newRace);
  }

  void _newRace() {
    _resultsTimer?.cancel();
    if (mounted) {
      setState(() {
        _results = false;
        _paused = false;
        _lapToast = 0;
      });
    }
  }

  @override
  void dispose() {
    game.raceNumber.removeListener(_newRace);
    _resultsTimer?.cancel();
    for (final e in _events) {
      e.cancel();
    }
    for (final s in _inputs) {
      s.cancel();
    }
    _ticker.dispose();
    super.dispose();
  }

  void _togglePause() {
    if (_results) return;
    setState(() => _paused = !_paused);
    if (_paused) {
      game.pause();
      game.audio.play('pause', 0.6);
    } else {
      game.resume();
    }
  }

  Future<void> _start(RaceMode mode) async {
    game.audio.play('ui_select', 0.6);
    setState(() {
      _paused = false;
      _results = false;
    });
    await game.startRace(mode);
  }

  @override
  Widget build(BuildContext context) {
    final engine = game.engine;
    final state = game.state;
    final me = game.playerRace;
    final padding = MediaQuery.paddingOf(context);
    final trial = game.mode == RaceMode.timeTrial;
    final countdown = state.phase == RacePhase.countdown;
    return Stack(
      fit: StackFit.expand,
      children: [
        GameWidget(engine: engine),
        if (me != null) ...[
          // Place and lap, top left.
          Positioned(
            left: 18 + padding.left,
            top: 16 + padding.top,
            child: IgnorePointer(child: _PlaceAndLap(state: state, me: me, trial: trial)),
          ),
          // Times, top right, under the engine's FPS counter.
          Positioned(
            right: 18 + padding.right,
            top: 48 + padding.top,
            child: IgnorePointer(child: _Times(state: state, me: me, trial: trial, ghost: game.bestLap?.time)),
          ),
          // Speed, bottom middle (the touch buttons take the corners).
          Positioned(
            left: 0,
            right: 0,
            bottom: 18 + padding.bottom,
            child: IgnorePointer(child: Center(child: _Speed(speed: me.speed, top: me.topSpeed))),
          ),
          if (!trial && state.standings.length > 1)
            Positioned(
              left: 18 + padding.left,
              top: 112 + padding.top,
              child: IgnorePointer(child: _Standings(state: state, player: game.player)),
            ),
          if (me.wrongWay && state.phase == RacePhase.racing)
            const IgnorePointer(child: Align(alignment: Alignment(0, -0.45), child: _Banner(text: 'WRONG WAY', flash: true))),
          if (_lapToast > 0)
            IgnorePointer(
              child: Align(
                alignment: const Alignment(0, -0.62),
                child: Opacity(
                  opacity: _lapToast.clamp(0.0, 1.0),
                  child: _Banner(text: _toastBest ? 'BEST LAP  $_toast' : 'LAP  $_toast', accent: _toastBest),
                ),
              ),
            ),
        ],
        if (countdown || _goTime > 0)
          IgnorePointer(
            child: Center(
              child: _Countdown(text: countdown ? '${state.countdown.ceil().clamp(1, 9)}' : 'GO!', go: !countdown),
            ),
          ),
        // Touch screens: the buttons the controls' asset places.
        OnScreenControls(input: engine.input),
        if (_hintTime > 0 && !_paused && !_results)
          Positioned(
            left: 0,
            right: 0,
            bottom: 74 + padding.bottom,
            child: IgnorePointer(
              child: Center(
                child: Opacity(
                  opacity: _hintTime.clamp(0.0, 1.0),
                  child: const _Hint(
                    text: 'W / ↑ throttle · S / ↓ brake, reverse · A D / ← → steer · Space drift · '
                        'C camera · R back on the road · Esc pause',
                  ),
                ),
              ),
            ),
          ),
        if (_paused)
          _Menu(
            title: 'PAUSED',
            children: [
              _MenuButton(label: 'RESUME', primary: true, onPressed: _togglePause),
              _MenuButton(label: 'RESTART', onPressed: () => unawaited(_start(game.mode))),
              _MenuButton(
                label: trial ? 'RACE THE FIELD' : 'TIME TRIAL',
                onPressed: () => unawaited(_start(trial ? RaceMode.race : RaceMode.timeTrial)),
              ),
              _MenuButton(
                label: 'CAMERA: ${game.camera.mode.name.toUpperCase()}',
                onPressed: () => setState(game.cycleCamera),
              ),
              const SizedBox(height: 12),
              const Text(
                'W/↑ throttle · S/↓ brake, then reverse · A D/← → steer · Space drift (a mini-turbo when it lets go) · '
                'C camera · Q look back · R back on the road · Esc pause\n'
                'Pad: triggers drive, left stick steers, B drifts, Start pauses',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.5),
              ),
            ],
          ),
        if (_results && me != null)
          _Menu(
            title: me.finished ? 'FINISHED ${ordinal(me.place).toUpperCase()}' : 'RESULTS',
            children: [
              _Results(state: state, player: game.player),
              const SizedBox(height: 16),
              _MenuButton(label: 'RACE AGAIN', primary: true, onPressed: () => unawaited(_start(RaceMode.race))),
              _MenuButton(label: 'TIME TRIAL', onPressed: () => unawaited(_start(RaceMode.timeTrial))),
            ],
          ),
      ],
    );
  }
}

class _PlaceAndLap extends StatelessWidget {
  const _PlaceAndLap({required this.state, required this.me, required this.trial});

  final RaceState state;
  final RaceCar3DComponent me;
  final bool trial;

  @override
  Widget build(BuildContext context) {
    final lap = me.lap.clamp(1, trial ? 999 : state.laps);
    return _Panel(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!trial) ...[
            Text(
              ordinal(math.max(1, me.place)),
              style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, height: 1),
            ),
            Text(' / ${state.standings.length}', style: const TextStyle(color: Colors.white54, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(width: 18),
          ],
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(trial ? 'TIME TRIAL' : 'LAP', style: const TextStyle(color: _coral, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 2)),
              Text(
                trial ? 'LAP $lap' : '$lap / ${state.laps}',
                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, height: 1.1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Times extends StatelessWidget {
  const _Times({required this.state, required this.me, required this.trial, required this.ghost});

  final RaceState state;
  final RaceCar3DComponent me;
  final bool trial;
  final double? ghost;

  @override
  Widget build(BuildContext context) {
    final racing = state.phase == RacePhase.racing || state.phase == RacePhase.finished;
    final lapTime = racing && !me.finished ? state.clock - me.lapStart : 0.0;
    Widget row(String label, String value, {bool big = false, Color color = Colors.white}) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        SizedBox(
          width: 52,
          child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        ),
        Text(
          value,
          style: _mono.copyWith(color: color, fontSize: big ? 24 : 16, fontWeight: big ? FontWeight.w800 : FontWeight.w600),
        ),
      ],
    );
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          row('LAP', formatTime(lapTime), big: true),
          if (!trial) row('RACE', formatTime(me.finished ? me.finishTime : (racing ? state.clock : 0))),
          row('LAST', formatTime(me.lastLap)),
          row('BEST', formatTime(me.bestLap > 0 ? me.bestLap : (ghost ?? 0)), color: _coral),
        ],
      ),
    );
  }
}

class _Speed extends StatelessWidget {
  const _Speed({required this.speed, required this.top});

  final double speed, top;

  @override
  Widget build(BuildContext context) {
    final kmh = (speed * 3.6).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('$kmh', style: _mono.copyWith(color: Colors.white, fontSize: 42, fontWeight: FontWeight.w900, height: 1, shadows: const [Shadow(blurRadius: 8)])),
            const Text(' km/h', style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 6)])),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          width: 200,
          height: 6,
          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(3)),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: (speed / math.max(1, top)).clamp(0.0, 1.0),
            heightFactor: 1,
            child: DecoratedBox(decoration: BoxDecoration(color: _coral, borderRadius: BorderRadius.circular(3))),
          ),
        ),
      ],
    );
  }
}

class _Standings extends StatelessWidget {
  const _Standings({required this.state, required this.player});

  final RaceState state;
  final Entity? player;

  @override
  Widget build(BuildContext context) => _Panel(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < state.standings.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5),
            child: Text(
              '${i + 1}  ${state.standings[i].getComponent<RaceCar3DComponent>()?.displayName ?? ''}',
              style: TextStyle(
                color: identical(state.standings[i], player) ? _coral : Colors.white70,
                fontSize: 13,
                fontWeight: identical(state.standings[i], player) ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
      ],
    ),
  );
}

class _Results extends StatelessWidget {
  const _Results({required this.state, required this.player});

  final RaceState state;
  final Entity? player;

  @override
  Widget build(BuildContext context) {
    final leader = state.standings.isEmpty ? null : state.standings.first.getComponent<RaceCar3DComponent>();
    TextStyle style(bool mine, {bool dim = false}) => _mono.copyWith(
      color: mine ? _coral : (dim ? Colors.white54 : Colors.white),
      fontSize: 15,
      fontWeight: mine ? FontWeight.w800 : FontWeight.w600,
    );
    return Table(
      columnWidths: const {0: FixedColumnWidth(44), 1: FlexColumnWidth(), 2: IntrinsicColumnWidth(), 3: IntrinsicColumnWidth()},
      children: [
        TableRow(
          children: [
            for (final h in const ['', 'DRIVER', 'TIME', '   BEST LAP'])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(h, textAlign: h == 'DRIVER' || h.isEmpty ? TextAlign.left : TextAlign.right, style: const TextStyle(color: Colors.white38, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
              ),
          ],
        ),
        for (final e in state.standings)
          () {
            final c = e.getComponent<RaceCar3DComponent>()!;
            final mine = identical(e, player);
            final time = !c.finished
                ? 'running'
                : identical(c, leader)
                ? formatTime(c.finishTime)
                : '+${(c.finishTime - (leader?.finishTime ?? 0)).toStringAsFixed(3)}';
            return TableRow(
              children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(ordinal(c.place), style: style(mine))),
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(c.displayName, style: style(mine))),
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(time, textAlign: TextAlign.right, style: style(mine, dim: !c.finished))),
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(formatTime(c.bestLap), textAlign: TextAlign.right, style: style(mine, dim: true))),
              ],
            );
          }(),
      ],
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({required this.text, required this.go});

  final String text;
  final bool go;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: go ? _coral : Colors.white,
      fontSize: 120,
      fontWeight: FontWeight.w900,
      letterSpacing: 4,
      shadows: const [Shadow(blurRadius: 24, color: Colors.black54)],
    ),
  );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.flash = false, this.accent = false});

  final String text;
  final bool flash, accent;

  @override
  Widget build(BuildContext context) {
    final on = !flash || DateTime.now().millisecondsSinceEpoch % 700 < 450;
    return Opacity(
      opacity: on ? 1 : 0.25,
      child: DecoratedBox(
        decoration: BoxDecoration(color: (flash || accent) ? _coral : _ink.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(6)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Text(
            text,
            style: _mono.copyWith(color: (flash || accent) ? _ink : Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 3),
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: _ink.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(8)),
    child: Padding(padding: padding, child: child),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: _ink.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(18)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: _ink.withValues(alpha: 0.78),
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, textAlign: TextAlign.center, style: const TextStyle(color: _coral, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 4)),
              const SizedBox(height: 18),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.label, required this.onPressed, this.primary = false});

  final String label;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: primary
        ? FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _coral, foregroundColor: _ink, padding: const EdgeInsets.all(16)),
            onPressed: onPressed,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
          )
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white24),
              padding: const EdgeInsets.all(14),
            ),
            onPressed: onPressed,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 2)),
          ),
  );
}

/// Shown instead of the game where 3D can't be drawn: the web for now, a
/// device without Vulkan, Impeller off.
class FallbackScreen extends StatelessWidget {
  /// The screen, saying [reason].
  const FallbackScreen({super.key, required this.reason});

  /// Why there is no 3D.
  final String reason;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF15181D),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.view_in_ar_outlined, size: 48, color: Colors.white54),
            const SizedBox(height: 16),
            const Text(
              "This game needs 3D graphics this device can't show here.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(reason, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 13)),
          ],
        ),
      ),
    ),
  );
}
