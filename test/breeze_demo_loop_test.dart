// Breeze 3.0.3 (léger): the demo loops of « Avant / après » are rendered on
// the phone (lib/ongaku/sound/demo_loop.dart) instead of shipping 1.1 MB of
// Opus files.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/sound/demo_loop.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';

void main() {
  test('every theme has its own loop', () {
    expect(
      demoLoopThemes.toSet(),
      OngakuPalette.values.map((p) => p.name).toSet(),
    );
  });

  test('same samples as scripts/make_demo_sample.py (noise apart)', () {
    // Samples of `kin` printed by the Python script with its white noise
    // replaced by zeros (the noise generators differ).
    final pcm = renderDemoLoop('kin', noise: false);
    expect(pcm.length, 1523318);
    const reference = {
      1000: 829,
      44100: -2301,
      100001: 4619,
      250000: -3769,
      500002: 5734,
      777777: -2029,
      1000000: -1037,
      1234567: -5564,
      1400000: 2131,
      1500001: -18,
    };
    reference.forEach((i, v) => expect(pcm[i], closeTo(v, 1), reason: '$i'));
  });

  test('a loop is stereo, 44.1 kHz, peaks at -1 dBFS, fades in and out', () {
    final pcm = renderDemoLoop('ongaku');
    // 8 bars of 4 beats at 96 BPM, plus one second of tail, two channels.
    expect(pcm.length, (44100 * (60 / 96) * 4 * 8).toInt() * 2 + 44100 * 2);
    var peak = 0;
    for (final s in pcm) {
      if (s.abs() > peak) peak = s.abs();
    }
    expect(peak, inInclusiveRange(29190, 29205)); // 32767 * 10^(-1/20)
    expect(pcm.first, 0);
    expect(pcm.last, 0);
    expect(renderDemoLoop('ongaku'), pcm, reason: 'same loop every time');
  });

  test('WAV header', () {
    final wav = demoLoopWav(Int16List.fromList([1, -1, 2, -2]));
    final data = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 16)), 'WAVEfmt ');
    expect(data.getUint16(22, Endian.little), 2);
    expect(data.getUint32(24, Endian.little), 44100);
    expect(data.getUint32(40, Endian.little), 8);
    expect(wav.length, 52);
    expect(data.getInt16(46, Endian.little), -1);
  });

  test('the file is made once and kept', () async {
    final dir = await Directory.systemTemp.createTemp('breeze_demo');
    addTearDown(() => dir.delete(recursive: true));
    final file = await demoLoopFile('kin', directory: dir);
    expect(file.lengthSync(), 44 + 1523318 * 2);
    final made = file.lastModifiedSync();
    final again = await demoLoopFile('kin', directory: dir);
    expect(again.path, file.path);
    expect(again.lastModifiedSync(), made);
    // An unknown theme falls back to Breeze's loop, which replaces the
    // previous one: one loop at a time in the cache.
    final other = await demoLoopFile('nope', directory: dir);
    expect(other.path, contains('ongaku'));
    expect(dir.listSync().map((f) => f.uri.pathSegments.last), [
      other.uri.pathSegments.last,
    ]);
  });
}
