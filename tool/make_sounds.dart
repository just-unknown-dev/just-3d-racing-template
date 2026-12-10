// Writes the game's sounds into assets/audio/: every one synthesised here
// from sine waves and noise, so the template carries no recording (see
// LICENSES.md).
//
//   dart run tool/make_sounds.dart
//
// 16-bit mono WAV. The loops (engine, skid, grass, music) end where they
// begin, so they repeat without a click; the game changes the engine's
// pitch with the revs.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const _rate = 44100;
final _random = math.Random(5);

void main() {
  Directory('assets/audio').createSync(recursive: true);
  _write('engine', _engine());
  _write('skid', _skid());
  _write('offroad', _offroad());
  _write('countdown_beep', _tone([(0, 0.22, 660)], wave: _square, volume: 0.5));
  _write('countdown_go', _tone([(0, 0.6, 1320)], wave: _square, volume: 0.5));
  _write('lap', _tone([(0, 0.12, 880), (0.12, 0.3, 1320)], wave: _triangle));
  _write('final_lap', _tone([(0, 0.12, 880), (0.12, 0.12, 1108.7), (0.24, 0.36, 1320)], wave: _triangle));
  _write('finish', _tone([
    (0, 0.14, 523.3),
    (0.14, 0.14, 659.3),
    (0.28, 0.14, 784),
    (0.42, 0.7, 1046.5),
  ], wave: _square, volume: 0.42));
  _write('position_up', _tone([(0, 0.06, 988), (0.06, 0.1, 1480)], wave: _triangle, volume: 0.45));
  _write('wrong_way', _tone([(0, 0.25, 196), (0.3, 0.25, 185)], wave: _square, volume: 0.35));
  _write('respawn', _sweep(300, 1200, 0.45));
  _write('boost', _whoosh(0.7));
  _write('bump', _hit(0.18, 0.4));
  _write('crash', _hit(0.5, 0.85));
  _write('ui_move', _tone([(0, 0.05, 1200)], wave: _triangle, volume: 0.3));
  _write('ui_select', _tone([(0, 0.06, 900), (0.06, 0.09, 1350)], wave: _triangle, volume: 0.35));
  _write('pause', _tone([(0, 0.08, 700), (0.08, 0.12, 520)], wave: _triangle, volume: 0.35));
  _write('music', _music(), rate: 22050);
}

typedef _Wave = double Function(double phase);

double _sine(double p) => math.sin(2 * math.pi * p);
double _square(double p) => (p % 1) < 0.5 ? 0.8 : -0.8;
double _triangle(double p) => 4 * ((p % 1) - 0.5).abs() - 1;
double _saw(double p) => 2 * (p % 1) - 1;

/// Notes (start, length, frequency) with a quick attack and an easy release.
Float64List _tone(List<(double, double, double)> notes, {_Wave wave = _sine, double volume = 0.55}) {
  final end = notes.map((n) => n.$1 + n.$2).reduce(math.max) + 0.05;
  final out = Float64List((end * _rate).ceil());
  for (final (start, length, f) in notes) {
    final from = (start * _rate).round(), count = (length * _rate).round();
    for (var i = 0; i < count && from + i < out.length; i++) {
      final t = i / _rate;
      final env = math.min(1.0, t / 0.005) * math.min(1.0, (length - t) / 0.04).clamp(0.0, 1.0);
      out[from + i] += wave(f * t) * env * volume;
    }
  }
  return out;
}

/// The engine at idle-to-mid revs: a 110 Hz note with its harmonics and a
/// rough firing pulse, one second, every partial a whole number of cycles
/// so it loops clean.
Float64List _engine() {
  final out = Float64List(_rate);
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    var s = 0.0;
    s += _saw(110 * t) * 0.35;
    s += _sine(220 * t) * 0.25;
    s += _sine(330 * t) * 0.12;
    s += _square(55 * t) * 0.18;
    // The firing: a pulse four times a cycle of the low note.
    final firing = math.pow(math.max(0.0, _sine(220 * t)), 6).toDouble();
    s += firing * 0.25;
    out[i] = s * 0.55;
  }
  return _lowPass(out, 0.35);
}

/// A tyre's squeal: a wavering high note over hiss.
Float64List _skid() {
  final out = Float64List(_rate);
  final noise = _noise(out.length);
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    final wobble = 1 + 0.03 * _sine(7 * t);
    out[i] = _sine(1100 * t * wobble) * 0.25 + _sine(1650 * t * wobble) * 0.1 + noise[i] * 0.12;
  }
  return _loop(_lowPass(out, 0.6));
}

/// Tyres on grass: a low rumble of filtered noise.
Float64List _offroad() {
  final out = _lowPass(_noise(_rate), 0.05);
  for (var i = 0; i < out.length; i++) {
    out[i] = out[i] * 3.2 + _sine(38 * i / _rate) * 0.12;
  }
  return _loop(out);
}

/// A rising sweep.
Float64List _sweep(double from, double to, double length) {
  final out = Float64List((length * _rate).round());
  var phase = 0.0;
  for (var i = 0; i < out.length; i++) {
    final k = i / out.length;
    phase += (from + (to - from) * k * k) / _rate;
    out[i] = _triangle(phase) * 0.4 * math.sin(math.pi * k);
  }
  return out;
}

/// Air rushing past: noise opening up, then away.
Float64List _whoosh(double length) {
  final noise = _noise((length * _rate).round());
  final out = Float64List(noise.length);
  var lp = 0.0;
  for (var i = 0; i < out.length; i++) {
    final k = i / out.length;
    final open = 0.02 + 0.3 * math.sin(math.pi * k);
    lp += (noise[i] - lp) * open;
    out[i] = lp * 1.4 * math.sin(math.pi * math.min(1.0, k * 1.6));
  }
  return out;
}

/// A knock: a thump and a crackle of [length] seconds.
Float64List _hit(double length, double volume) {
  final out = Float64List((length * _rate).round());
  final noise = _lowPass(_noise(out.length), 0.25);
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    final env = math.exp(-t * 9 / length);
    out[i] = (_sine(70 * t * (1 - t)) * 0.7 + noise[i] * 1.6) * env * volume;
  }
  return out;
}

/// Sixteen seconds at 120 bpm to loop under a race: a bass line, a chord
/// arpeggio and a hi-hat.
Float64List _music() {
  const rate = 22050, beats = 32, beat = 0.5;
  final out = Float64List(rate * 16);
  // A minor, F, C, G — two beats each... four bars each chord pair.
  const roots = [110.0, 87.31, 130.81, 98.0];
  const chords = [
    [220.0, 261.63, 329.63],
    [174.61, 220.0, 261.63],
    [261.63, 329.63, 392.0],
    [196.0, 246.94, 293.66],
  ];
  final noise = _noise(out.length);
  for (var b = 0; b < beats; b++) {
    final chord = (b ~/ 8) % 4;
    final start = (b * beat * rate).round();
    // Bass on every beat, an octave jump on the off-beats.
    for (var half = 0; half < 2; half++) {
      final f = roots[chord] * (half == 1 ? 2 : 1);
      final from = start + (half * beat / 2 * rate).round();
      final count = (beat / 2 * rate * 0.9).round();
      for (var i = 0; i < count && from + i < out.length; i++) {
        final t = i / rate;
        out[from + i] += _saw(f * t) * 0.22 * math.exp(-t * 5);
      }
    }
    // The arpeggio in sixteenths.
    for (var q = 0; q < 4; q++) {
      final notes = chords[chord];
      final f = notes[(b * 4 + q) % 3] * 2;
      final from = start + (q * beat / 4 * rate).round();
      final count = (beat / 4 * rate * 0.8).round();
      for (var i = 0; i < count && from + i < out.length; i++) {
        final t = i / rate;
        out[from + i] += _square(f * t) * 0.07 * math.exp(-t * 14);
      }
    }
    // A hat on the off-beat, a kick on 1 and 3 of each bar.
    final hat = start + (beat / 2 * rate).round();
    for (var i = 0; i < rate * 0.04 && hat + i < out.length; i++) {
      out[hat + i] += noise[hat + i] * 0.12 * math.exp(-i / rate * 90);
    }
    if (b.isEven) {
      for (var i = 0; i < rate * 0.18 && start + i < out.length; i++) {
        final t = i / rate;
        out[start + i] += _sine(60 * t * (1 - t * 2)) * 0.45 * math.exp(-t * 18);
      }
    }
  }
  return out;
}

Float64List _noise(int length) => Float64List.fromList([for (var i = 0; i < length; i++) _random.nextDouble() * 2 - 1]);

/// A one-pole low pass; [k] near 1 passes more.
Float64List _lowPass(Float64List input, double k) {
  final out = Float64List(input.length);
  var y = 0.0;
  // Twice round, so the start already has the end's state: it loops.
  for (var pass = 0; pass < 2; pass++) {
    for (var i = 0; i < input.length; i++) {
      y += (input[i] - y) * k;
      out[i] = y;
    }
  }
  return out;
}

/// Crossfades the last tenth into the start so the sound repeats cleanly.
Float64List _loop(Float64List input) {
  final fade = input.length ~/ 10;
  final out = Float64List(input.length - fade);
  for (var i = 0; i < out.length; i++) {
    out[i] = input[i];
  }
  for (var i = 0; i < fade; i++) {
    final k = i / fade;
    out[i] = input[i] * k + input[out.length + i] * (1 - k);
  }
  return out;
}

void _write(String name, Float64List samples, {int rate = _rate}) {
  var peak = 0.0;
  for (final s in samples) {
    peak = math.max(peak, s.abs());
  }
  final gain = peak > 0.95 ? 0.95 / peak : 1.0;
  final data = ByteData(44 + samples.length * 2);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, (samples[i] * gain * 32767).round().clamp(-32768, 32767), Endian.little);
  }
  final file = File('assets/audio/$name.wav')..writeAsBytesSync(data.buffer.asUint8List());
  stdout.writeln('${file.path}: ${(samples.length / rate).toStringAsFixed(2)} s');
}
