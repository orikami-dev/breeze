/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

// Breeze 3.0.3 (léger): the demo loops of « Avant / après » are synthesised
// on the phone instead of shipping as 1.1 MB of Opus files. Same music as
// scripts/make_demo_sample.py (a line-by-line port: same notes, envelopes,
// filters, mix and -1 dBFS peak; only the white noise of the hats and snares
// comes from another generator), and lossless instead of 64 kb/s.

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

const int demoLoopRate = 44100;
const int _bars = 8;

/// Bump when the music changes, so a WAV kept from an older version is
/// rendered again.
const int _demoLoopVersion = 1;

class _Style {
  const _Style({
    required this.bpm,
    required this.chords,
    required this.bass,
    required this.beats,
    required this.kicks,
    required this.snares,
    required this.lead,
    required this.melody,
    required this.swing,
    required this.cutoff,
  });

  final double bpm;
  final List<List<int>> chords;
  final List<int> bass;
  final List<double> beats;
  final List<double> kicks;
  final List<double> snares;
  final String lead;

  /// Two phrases of (beat, note, length) alternating every bar.
  final List<List<(double, int, double)>> melody;
  final double swing;
  final double cutoff;
}

/// The loops of scripts/make_demo_sample.py, one per theme (palette name).
const Map<String, _Style> _styles = {
  // Ongaku: the original pop loop, bell melody.
  'ongaku': _Style(
    bpm: 96,
    chords: [
      [57, 60, 64],
      [53, 57, 60],
      [48, 52, 55],
      [55, 59, 62],
    ],
    bass: [33, 29, 36, 31],
    beats: [0, 1.5, 2, 3],
    kicks: [0, 2],
    snares: [1, 3],
    lead: 'bell',
    melody: [
      [(0, 76, 1), (1, 72, 1), (2, 74, 1), (3, 71, 1)],
      [(0, 72, 1), (1, 74, 1), (2, 76, 1), (3, 79, 1)],
    ],
    swing: 0,
    cutoff: 1800,
  ),
  // Washi: warm lo-fi, electric piano, swung hats.
  'washi': _Style(
    bpm: 82,
    chords: [
      [50, 53, 57, 60],
      [43, 47, 50, 53],
      [48, 52, 55, 59],
      [45, 48, 52, 55],
    ],
    bass: [38, 31, 36, 33],
    beats: [0, 2.5],
    kicks: [0, 2.5],
    snares: [1, 3],
    lead: 'epiano',
    melody: [
      [(0.5, 69, 1), (1.5, 72, 0.5), (2, 74, 1.5)],
      [(0, 72, 0.5), (0.5, 71, 1), (2, 67, 2)],
    ],
    swing: 0.12,
    cutoff: 1200,
  ),
  // Sumi: ink-dark synthwave, plucked arpeggio.
  'sumi': _Style(
    bpm: 100,
    chords: [
      [48, 51, 55],
      [44, 48, 51],
      [51, 55, 58],
      [46, 50, 53],
    ],
    bass: [36, 32, 39, 34],
    beats: [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5],
    kicks: [0, 1, 2, 3],
    snares: [1, 3],
    lead: 'arp',
    melody: [],
    swing: 0,
    cutoff: 1500,
  ),
  // Ai: indigo, Japanese pentatonic plucks like a koto.
  'ai': _Style(
    bpm: 88,
    chords: [
      [50, 54, 57],
      [47, 50, 54],
      [43, 47, 50],
      [45, 49, 52],
    ],
    bass: [38, 35, 31, 33],
    beats: [0, 2],
    kicks: [0, 2.5],
    snares: [2],
    lead: 'koto',
    melody: [
      [(0, 74, 0.5), (0.5, 76, 0.5), (1, 78, 1), (2.5, 81, 0.5), (3, 78, 1)],
      [(0, 76, 1), (1, 74, 0.5), (1.5, 71, 0.5), (2, 69, 2)],
    ],
    swing: 0,
    cutoff: 2000,
  ),
  // Matcha: green and calm, bossa groove with a marimba.
  'matcha': _Style(
    bpm: 110,
    chords: [
      [48, 52, 55, 59],
      [45, 48, 52, 55],
      [50, 53, 57, 60],
      [43, 47, 50, 53],
    ],
    bass: [36, 33, 38, 31],
    beats: [0, 1.5, 2, 3.5],
    kicks: [0, 1.5, 2, 3.5],
    snares: [],
    lead: 'marimba',
    melody: [
      [(0, 76, 0.5), (0.5, 74, 0.5), (1, 72, 1), (2.5, 71, 0.5), (3, 72, 1)],
      [(0, 69, 1), (1.5, 72, 0.5), (2, 76, 1), (3, 74, 1)],
    ],
    swing: 0,
    cutoff: 1600,
  ),
  // Sakura: bright city pop, bells and a busy bass.
  'sakura': _Style(
    bpm: 112,
    chords: [
      [53, 57, 60, 64],
      [52, 55, 59, 62],
      [50, 53, 57, 60],
      [48, 52, 55, 59],
    ],
    bass: [41, 40, 38, 36],
    beats: [0, 0.75, 1.5, 2, 2.75, 3.5],
    kicks: [0, 1.5, 2],
    snares: [1, 3],
    lead: 'bell',
    melody: [
      [(0, 81, 0.5), (0.5, 79, 0.5), (1, 77, 1), (2, 76, 0.5), (2.5, 77, 1.5)],
      [(0, 79, 1), (1, 76, 0.5), (1.5, 74, 0.5), (2, 72, 2)],
    ],
    swing: 0,
    cutoff: 2400,
  ),
  // Kin: gold, disco funk with brass stabs on the off-beats.
  'kin': _Style(
    bpm: 118,
    chords: [
      [52, 55, 59, 62],
      [57, 61, 64, 67],
      [52, 55, 59, 62],
      [54, 57, 60, 64],
    ],
    bass: [40, 45, 40, 42],
    beats: [0, 0.5, 1.5, 2, 2.5, 3.5],
    kicks: [0, 1, 2, 3],
    snares: [1, 3],
    lead: 'brass',
    melody: [
      [(0.5, 76, 0.25), (1.5, 76, 0.25), (2.5, 79, 0.5), (3.5, 76, 0.5)],
      [(0.5, 74, 0.25), (1.5, 76, 0.25), (2.5, 71, 0.5), (3.5, 74, 0.5)],
    ],
    swing: 0,
    cutoff: 2200,
  ),
};

/// Themes that have a demo loop.
Iterable<String> get demoLoopThemes => _styles.keys;

const double _twoPi = 2 * math.pi;

double _note(int n) => 440 * math.pow(2, (n - 69) / 12).toDouble();

double _t(int i) => i / demoLoopRate;

Float64List _env(int n, double attack, double decay) {
  final out = Float64List(n);
  final a0 = math.max(attack, 1e-4);
  for (var i = 0; i < n; i++) {
    final t = _t(i);
    out[i] = math.min(1, t / a0) * math.exp(-t / decay);
  }
  return out;
}

Float64List _lowpass(Float64List x, double cutoff) {
  final alpha = 1 - math.exp(-2 * math.pi * cutoff / demoLoopRate);
  final y = Float64List(x.length);
  var s = 0.0;
  for (var i = 0; i < x.length; i++) {
    s += alpha * (x[i] - s);
    y[i] = s;
  }
  return y;
}

Float64List _saw(double freq, int n, [double detune = 0]) {
  final f = freq * (1 + detune);
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    out[i] = 2 * ((_t(i) * f) % 1) - 1;
  }
  return out;
}

Float64List _mul(Float64List a, Float64List b) {
  for (var i = 0; i < a.length; i++) {
    a[i] *= b[i];
  }
  return a;
}

Float64List _leadTone(String kind, double freq, double seconds) {
  final n = (seconds * demoLoopRate).toInt();
  final tone = Float64List(n);
  switch (kind) {
    case 'epiano':
      for (var i = 0; i < n; i++) {
        final t = _t(i);
        tone[i] =
            (math.sin(_twoPi * freq * t) +
                0.3 * math.sin(_twoPi * freq * 2 * t) * math.exp(-t * 6)) *
            (1 + 0.15 * math.sin(_twoPi * 5 * t));
      }
      return _mul(tone, _env(n, 0.004, 0.9));
    case 'koto':
      for (var i = 0; i < n; i++) {
        final t = _t(i);
        var v = 0.0;
        for (var k = 1; k <= 4; k++) {
          v += math.sin(_twoPi * freq * k * t) * math.exp(-t * (3 + 2 * k)) / k;
        }
        tone[i] = v;
      }
      return _mul(tone, _env(n, 0.001, 0.8));
    case 'marimba':
      for (var i = 0; i < n; i++) {
        final t = _t(i);
        tone[i] =
            math.sin(_twoPi * freq * t) +
            0.25 * math.sin(_twoPi * freq * 4 * t) * math.exp(-t * 20);
      }
      return _mul(tone, _env(n, 0.001, 0.35));
    case 'brass':
      final a = _saw(freq, n, 0.003);
      final b = _saw(freq, n, -0.003);
      for (var i = 0; i < n; i++) {
        a[i] += b[i];
      }
      final out = _lowpass(a, 2500);
      final e = _env(n, 0.02, 0.4);
      for (var i = 0; i < n; i++) {
        out[i] = out[i] * 0.5 * e[i];
      }
      return out;
    default: // bell
      for (var i = 0; i < n; i++) {
        final t = _t(i);
        tone[i] =
            math.sin(_twoPi * freq * t) +
            0.4 * math.sin(_twoPi * freq * 2.76 * t) * math.exp(-t * 4) +
            0.2 * math.sin(_twoPi * freq * 5.4 * t) * math.exp(-t * 8);
      }
      return _mul(tone, _env(n, 0.002, 0.6));
  }
}

/// Renders the loop of [theme] as 16-bit stereo PCM, interleaved, at
/// [demoLoopRate]. [noise] false leaves out the white noise (hats, snares),
/// for comparing with the Python script.
Int16List renderDemoLoop(String theme, {bool noise = true}) {
  final style = _styles[theme] ?? _styles['ongaku']!;
  final rng = math.Random(7);
  final beat = 60 / style.bpm;
  final length = (demoLoopRate * beat * 4 * _bars).toInt() + demoLoopRate;
  final left = Float64List(length);
  final right = Float64List(length);

  void add(
    Float64List signal,
    double startBeat, {
    double pan = 0,
    double gain = 1,
  }) {
    final frac = startBeat % 1;
    if (style.swing != 0 && (frac - 0.5).abs() < 1e-6) {
      startBeat += style.swing;
    }
    final i = (startBeat * beat * demoLoopRate).toInt();
    final n = math.min(signal.length, length - i);
    if (n <= 0) return;
    final gl = math.sqrt((1 - pan) / 2);
    final gr = math.sqrt((1 + pan) / 2);
    for (var k = 0; k < n; k++) {
      final v = signal[k] * gain;
      left[i + k] += v * gl;
      right[i + k] += v * gr;
    }
  }

  Float64List whiteNoise(int n) {
    final out = Float64List(n);
    if (!noise) return out;
    for (var i = 0; i < n; i++) {
      out[i] = rng.nextDouble() * 2 - 1;
    }
    return out;
  }

  for (var bar = 0; bar < _bars; bar++) {
    final chord = style.chords[bar % 4];
    final beat0 = (bar * 4).toDouble();

    // Pad: detuned saws through a soft low-pass, swelling over the bar.
    var n = (4 * beat * demoLoopRate).toInt();
    final sum = Float64List(n);
    for (final m in chord) {
      for (final d in const [-0.004, 0.004]) {
        final s = _saw(_note(m), n, d);
        for (var i = 0; i < n; i++) {
          sum[i] += s[i];
        }
      }
    }
    for (var i = 0; i < n; i++) {
      sum[i] /= 2 * chord.length;
    }
    final pad = _mul(_lowpass(sum, style.cutoff), _env(n, 0.35, 3));
    add(pad, beat0, pan: -0.3, gain: 0.22);
    add(pad, beat0, pan: 0.3, gain: 0.22);

    // Bass: round saw.
    for (final b in style.beats) {
      n = (0.9 * beat * demoLoopRate).toInt();
      final tone = _mul(
        _lowpass(_saw(_note(style.bass[bar % 4]), n), 300),
        _env(n, 0.005, 0.35),
      );
      add(tone, beat0 + b, gain: 0.55);
    }

    for (final b in style.kicks) {
      n = (0.4 * demoLoopRate).toInt();
      final kick = Float64List(n);
      var phase = 0.0;
      for (var i = 0; i < n; i++) {
        final t = _t(i);
        phase += 45 + 110 * math.exp(-t * 35);
        kick[i] = math.sin(_twoPi * phase / demoLoopRate) * math.exp(-t * 9);
      }
      add(kick, beat0 + b, gain: 0.9);
    }
    for (final b in style.snares) {
      n = (0.25 * demoLoopRate).toInt();
      final white = whiteNoise(n);
      final low = _lowpass(white, 1500);
      final snare = Float64List(n);
      for (var i = 0; i < n; i++) {
        final t = _t(i);
        final body = math.sin(_twoPi * 190 * t) * math.exp(-t * 30);
        final hiss = (white[i] - low[i]) * math.exp(-t * 18);
        snare[i] = body * 0.5 + hiss * 0.6;
      }
      add(snare, beat0 + b, gain: 0.5);
    }
    if (style.snares.isEmpty) {
      // Rim clicks instead (bossa).
      for (final b in const [0.75, 2.25, 3.0]) {
        n = (0.05 * demoLoopRate).toInt();
        final click = Float64List(n);
        for (var i = 0; i < n; i++) {
          final t = _t(i);
          click[i] = math.sin(_twoPi * 1700 * t) * math.exp(-t * 90);
        }
        add(click, beat0 + b, pan: 0.3, gain: 0.35);
      }
    }

    // Hats on every eighth, alternating sides, from bar 2.
    if (bar >= 1) {
      for (var k = 0; k < 8; k++) {
        n = (0.08 * demoLoopRate).toInt();
        final white = whiteNoise(n);
        final low = _lowpass(white, 7000);
        final hat = Float64List(n);
        for (var i = 0; i < n; i++) {
          hat[i] = (white[i] - low[i]) * math.exp(-_t(i) * 60);
        }
        add(
          hat,
          beat0 + k / 2,
          pan: k.isOdd ? 0.5 : -0.5,
          gain: k.isOdd ? 0.32 : 0.22,
        );
      }
    }

    // Lead from bar 3 (the arpeggio from bar 2).
    if (style.lead == 'arp' && bar >= 1) {
      final notes = [for (final m in chord) m + 12, chord[0] + 24];
      for (var k = 0; k < 16; k++) {
        final m = notes[k % notes.length];
        n = (0.3 * demoLoopRate).toInt();
        final tone = _mul(
          _lowpass(_saw(_note(m), n), 3000),
          _env(n, 0.002, 0.12),
        );
        add(tone, beat0 + k / 4, pan: k.isOdd ? 0.4 : -0.4, gain: 0.16);
      }
    } else if (bar >= 2 && style.melody.isNotEmpty) {
      for (final (b, m, dur) in style.melody[bar % 2]) {
        final tone = _leadTone(style.lead, _note(m), dur * beat + 0.8);
        add(tone, beat0 + b, pan: 0.2, gain: 0.18);
      }
    }
  }

  // Gentle fade in and out, normalised to -1 dBFS.
  final fade = (0.05 * demoLoopRate).toInt();
  final tail = (1.2 * demoLoopRate).toInt();
  var peak = 0.0;
  for (var i = 0; i < length; i++) {
    var ramp = 1.0;
    if (i < fade) ramp = i / (fade - 1);
    final fromEnd = i - (length - tail);
    if (fromEnd >= 0) ramp = 1 - fromEnd / (tail - 1);
    left[i] *= ramp;
    right[i] *= ramp;
    peak = math.max(peak, math.max(left[i].abs(), right[i].abs()));
  }
  final scale = peak == 0 ? 0.0 : math.pow(10, -1 / 20) / peak;
  final pcm = Int16List(length * 2);
  for (var i = 0; i < length; i++) {
    pcm[2 * i] = (left[i] * scale * 32767).truncate();
    pcm[2 * i + 1] = (right[i] * scale * 32767).truncate();
  }
  return pcm;
}

/// A 16-bit stereo WAV file of [pcm] (interleaved).
Uint8List demoLoopWav(Int16List pcm) {
  final dataBytes = pcm.lengthInBytes;
  final header = ByteData(44)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, 36 + dataBytes, Endian.little)
    ..setUint32(8, 0x57415645) // WAVE
    ..setUint32(12, 0x666d7420) // fmt
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, 2, Endian.little)
    ..setUint32(24, demoLoopRate, Endian.little)
    ..setUint32(28, demoLoopRate * 4, Endian.little)
    ..setUint16(32, 4, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461) // data
    ..setUint32(40, dataBytes, Endian.little);
  final out = BytesBuilder(copy: false)
    ..add(header.buffer.asUint8List())
    ..add(
      Endian.host == Endian.little
          ? pcm.buffer.asUint8List(pcm.offsetInBytes, dataBytes)
          : _littleEndian(pcm),
    );
  return out.takeBytes();
}

Uint8List _littleEndian(Int16List pcm) {
  final data = ByteData(pcm.lengthInBytes);
  for (var i = 0; i < pcm.length; i++) {
    data.setInt16(2 * i, pcm[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

/// The WAV file of the loop of [theme], rendered once (in the background)
/// into the app's cache folder; [directory] for tests.
Future<File> demoLoopFile(String theme, {Directory? directory}) async {
  final name = _styles.containsKey(theme) ? theme : 'ongaku';
  final dir = directory ?? await getTemporaryDirectory();
  final file = File('${dir.path}/breeze_demo_${name}_v$_demoLoopVersion.wav');
  if (file.existsSync() && file.lengthSync() > 44) return file;
  final bytes = await Isolate.run(() => demoLoopWav(renderDemoLoop(name)));
  final part = File('${file.path}.part');
  await part.writeAsBytes(bytes, flush: true);
  await part.rename(file.path);
  // One loop at a time on the phone (3 to 4 MB each): the theme's loop
  // replaces the one of another theme or of an older version.
  try {
    for (final old in dir.listSync()) {
      final oldName = old.uri.pathSegments.last;
      if (old is File &&
          oldName.startsWith('breeze_demo_') &&
          old.path != file.path) {
        old.deleteSync();
      }
    }
  } catch (_) {}
  return file;
}
