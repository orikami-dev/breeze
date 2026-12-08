// Ondéa: when a lyric line lights up, and which LRCLIB entry is taken.

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';

void main() {
  final lyrics = parseLrc('''
[00:06.20]One, two, three, come on
[00:09.50]This can't be real
[00:12.00]I can't believe my eyes
''')!;

  test('a line lights just before it is sung', () {
    expect(lyricIndexAt(lyrics, const Duration(milliseconds: 5000)), -1);
    // 180 ms early: 6.02 s shows the first line.
    expect(lyricIndexAt(lyrics, const Duration(milliseconds: 6020)), 0);
    expect(lyricIndexAt(lyrics, const Duration(milliseconds: 6010)), -1);
    expect(lyricIndexAt(lyrics, const Duration(seconds: 10)), 1);
  });

  test("the user's offset moves every line", () {
    expect(
      lyricIndexAt(
        lyrics,
        const Duration(seconds: 9),
        offset: const Duration(milliseconds: 500),
      ),
      1,
    );
  });

  test('LRC offset tag and three-digit fractions', () {
    final shifted = parseLrc('[offset:+500]\n[00:01.250]A\n[00:02.5]B')!;
    expect(shifted.lines[0].time, const Duration(milliseconds: 750));
    expect(shifted.lines[1].time, const Duration(milliseconds: 2000));
  });

  test('titles lose clip words without brackets', () {
    expect(
      cleanLyricsTitle('OUT OF MY MIND VISUALIZER', 'YE'),
      'OUT OF MY MIND',
    );
    expect(
      cleanLyricsTitle('Roulette Russe Clip officiel', 'X'),
      'Roulette Russe',
    );
    expect(cleanLyricsTitle('Song (Official Video)', 'A'), 'Song');
  });

  test('another version of the song is not taken', () {
    expect(lrclibGap({'duration': 182.4}, 180), 2);
    expect(lrclibGap({'duration': 240}, 180), 60);
  });
}
