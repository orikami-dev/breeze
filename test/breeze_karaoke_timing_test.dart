// Breeze 2.4 « mot à mot »: word times read from enhanced LRC and LRCLIB's
// Lyricsfile, the guess for lines without them, and the light's progress.
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lyrics/lyricsfile.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/lyrics/word_timing.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

String _word(LyricLine line, LyricWord word) =>
    line.text.substring(word.offset, word.offset + word.length);

void main() {
  group('enhanced LRC (A2 word tags)', () {
    test('words, their times and a clean text', () {
      final lyrics = parseLrc(
        '[00:12.00]<00:12.00>Hello <00:12.50>dear <00:13.20>world<00:14.00>\n'
        '[00:15.00]A plain line',
      )!;
      expect(lyrics.wordSynced, isTrue);
      final line = lyrics.lines[0];
      expect(line.text, 'Hello dear world');
      expect(line.time, _ms(12000));
      expect(
        [for (final w in line.words!) _word(line, w)],
        ['Hello', 'dear', 'world'],
      );
      expect(
        [for (final w in line.words!) w.start],
        [_ms(12000), _ms(12500), _ms(13200)],
      );
      // Each tag ends the word before it; the last tag ends the line.
      expect(
        [for (final w in line.words!) w.end],
        [_ms(12500), _ms(13200), _ms(14000)],
      );
      expect(lyrics.lines[1].words, isNull);
      expect(lyrics.lines[1].text, 'A plain line');
    });

    test('spaces around tags, text before the first tag, millisecond tags', () {
      final line = parseLrc('[00:01.00] Oh <00:01.500> yeah  <00:02.250>baby')!
          .lines
          .single;
      expect(line.text, 'Oh yeah baby');
      expect(
        [for (final w in line.words!) _word(line, w)],
        ['Oh', 'yeah', 'baby'],
      );
      expect(line.words!.first.start, _ms(1000));
      expect(line.words![1].start, _ms(1500));
      expect(line.words![2].start, _ms(2250));
      expect(line.words![2].end, isNull);
    });

    test('languages without spaces keep their text', () {
      final line = parseLrc(
        '[00:05.00]<00:05.00>君<00:05.40>の<00:05.80>名<00:06.20>',
      )!.lines.single;
      expect(line.text, '君の名');
      expect(line.words, hasLength(3));
    });

    test('the offset tag moves the words with the line', () {
      final line = parseLrc(
        '[offset:500]\n[00:10.00]<00:10.00>One <00:11.00>two',
      )!.lines.single;
      expect(line.time, _ms(9500));
      expect(line.words!.first.start, _ms(9500));
      expect(line.words!.last.start, _ms(10500));
    });

    test('a line repeated at several times drops its word times', () {
      final lyrics = parseLrc('[00:10.00][01:10.00]<00:10.00>La <00:10.50>la')!;
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines.every((l) => l.text == 'La la'), isTrue);
      expect(lyrics.lines.every((l) => l.words == null), isTrue);
    });

    test('broken tags never throw and stay text or are skipped', () {
      for (final lrc in [
        '[00:10.00]<00:10.00><00:10.50><00:11.00>',
        '[00:10.00]<99:99.999>x<00:00.00>y',
        '[00:10.00]a < b > c <3',
        '[00:10.00]<00:1',
        '[00:10.00]<00:12.00>',
      ]) {
        final lyrics = parseLrc(lrc);
        expect(lyrics, isNotNull, reason: lrc);
        // Whatever was read, the spans are usable.
        expect(() => lyricWordSpans(lyrics!, 0), returnsNormally, reason: lrc);
      }
      expect(
        parseLrc('[00:10.00]a < b > c <3')!.lines.single.text,
        'a < b > c <3',
      );
    });

    test('toLrc writes word times that parseLrc reads back', () {
      final source = TimedLyrics([
        LyricLine(
          _ms(12000),
          'Hello dear world',
          words: [
            LyricWord(offset: 0, length: 5, start: _ms(12000), end: _ms(12400)),
            LyricWord(offset: 6, length: 4, start: _ms(12500), end: _ms(13200)),
            LyricWord(
              offset: 11,
              length: 5,
              start: _ms(13215),
              end: _ms(14007),
            ),
          ],
        ),
        LyricLine(_ms(15000), 'A plain line'),
        LyricLine(_ms(18000), ''),
      ], synced: true);
      final lrc = toLrc(source);
      expect(lrc.split('\n')[1], '[00:15.00]A plain line');
      final back = parseLrc(lrc)!;
      expect(back.lines, hasLength(3));
      final line = back.lines.first;
      expect(line.text, 'Hello dear world');
      expect(
        [for (final w in line.words!) w.start],
        [_ms(12000), _ms(12500), _ms(13215)],
      );
      expect(
        [for (final w in line.words!) w.end],
        [_ms(12400), _ms(13200), _ms(14007)],
      );
      expect(back.lines[1].words, isNull);
      expect(back.lines[2].text, '');
    });
  });

  group('Lyricsfile (LRCLIB)', () {
    const file = '''
version: '1.0'
metadata:
  title: Still Alive
  artist: Aperture Science
  duration_ms: 176457
lines:
  - text: This was a triumph.
    words:
      - text: "This "
        start_ms: 290
      - text: "was "
        start_ms: 536
      - text: "a "
        start_ms: 784
      - text: triumph.
        start_ms: 923
        end_ms: 2100
    start_ms: 290
    end_ms: 3840
  - text: 'A line without words'
    start_ms: 3840
plain: |
  This was a triumph.
''';

    test('lines, ends and word times', () {
      final lyrics = parseLyricsfile(file)!;
      expect(lyrics.synced, isTrue);
      expect(lyrics.wordSynced, isTrue);
      final line = lyrics.lines.first;
      expect(line.text, 'This was a triumph.');
      expect(line.time, _ms(290));
      expect(line.end, _ms(3840));
      expect(
        [for (final w in line.words!) _word(line, w)],
        ['This', 'was', 'a', 'triumph.'],
      );
      expect(line.words!.last.start, _ms(923));
      expect(line.words!.last.end, _ms(2100));
      expect(lyrics.lines[1].words, isNull);
    });

    test('an LRCLIB record with hasWordSync becomes enhanced LRC', () {
      final lrc = lrclibRecordLrc({
        'hasWordSync': true,
        'syncedLyrics': '[00:00.29] This was a triumph.',
        'lyricsfile': file,
      })!;
      expect(lrc, contains('<00:00.536>was'));
      final back = parseLrc(lrc)!;
      expect(back.wordSynced, isTrue);
      expect(back.lines.first.text, 'This was a triumph.');
    });

    test('without word times, or with a bad file, the plain LRC is used', () {
      expect(
        lrclibRecordLrc({
          'hasWordSync': false,
          'syncedLyrics': '[00:01.00]Line',
          'lyricsfile': file,
        }),
        '[00:01.00]Line',
      );
      expect(
        lrclibRecordLrc({
          'hasWordSync': true,
          'syncedLyrics': '[00:01.00]Line',
          'lyricsfile': ': : not yaml [',
        }),
        '[00:01.00]Line',
      );
      expect(lrclibRecordLrc({'hasWordSync': true, 'lyricsfile': 42}), isNull);
      expect(lrclibRecordLrc({'syncedLyrics': '  '}), isNull);
    });

    test('bad data is refused or skipped, never thrown', () {
      expect(parseLyricsfile(''), isNull);
      expect(parseLyricsfile('just a string'), isNull);
      expect(parseLyricsfile('- a\n- list'), isNull);
      expect(parseLyricsfile('lines: 12'), isNull);
      expect(parseLyricsfile('lines: []'), isNull);
      expect(parseLyricsfile('a: [unclosed'), isNull);
      expect(parseLyricsfile('x' * (lyricsfileMaxLength + 1)), isNull);
      expect(
        parseLyricsfile(
          'metadata:\n  instrumental: true\nlines:\n  - text: a\n    start_ms: 1',
        ),
        isNull,
      );
      // Lines with a bad time or text are skipped; words that do not spell
      // the line, or have a bad time, are dropped (the line stays).
      final lyrics = parseLyricsfile('''
lines:
  - text: Kept
    start_ms: 1000
    words:
      - text: Other
        start_ms: 1000
  - text: Negative
    start_ms: -5
  - text: 12
    start_ms: 2000
  - start_ms: 3000
  - text: Too late
    start_ms: 999999999999
  - text: Also kept
    start_ms: 4000
    end_ms: 10
    words:
      - text: Also
        start_ms: "soon"
  - nonsense
''')!;
      expect([for (final l in lyrics.lines) l.text], ['Kept', 'Also kept']);
      expect(lyrics.lines.every((l) => l.words == null), isTrue);
      expect(lyrics.lines.last.end, isNull);
    });
  });

  group('estimated word times', () {
    test('longer words get more time, in order, without gaps', () {
      final spans = estimateWordSpans('I love extraordinary days', 1000, 5000);
      expect(spans, hasLength(4));
      expect(spans.first.startMs, 1000);
      expect(spans.last.endMs, 5000);
      for (var i = 1; i < spans.length; i++) {
        expect(spans[i].startMs, spans[i - 1].endMs);
      }
      int length(int i) => spans[i].endMs - spans[i].startMs;
      expect(length(2), greaterThan(length(1)));
      expect(length(2), greaterThan(length(0) * 2));
      // The words are where the text has them.
      expect(spans[2].offset, 'I love '.length);
      expect(spans[2].length, 'extraordinary'.length);
    });

    test('a comma or a full stop makes a short hold before the next word', () {
      final plain = estimateWordSpans('one two three', 0, 3000);
      final comma = estimateWordSpans('one, two three', 0, 3000);
      expect(plain[1].startMs, plain[0].endMs);
      expect(comma[1].startMs, greaterThan(comma[0].endMs));
      final stop = estimateWordSpans('one. two three', 0, 3000);
      expect(
        stop[1].startMs - stop[0].endMs,
        greaterThan(comma[1].startMs - comma[0].endMs),
      );
    });

    test('syllables count, not only letters; other scripts too', () {
      expect(wordWeight('banana'), greaterThan(wordWeight('strength')));
      expect(wordWeight('été'), greaterThan(wordWeight('thé')));
      expect(wordWeight('君の名は'), greaterThan(wordWeight('君')));
      expect(wordWeight('...'), 1);
      expect(wordWeight('1984'), greaterThanOrEqualTo(1));
    });

    test('a line before a long gap is not stretched over it', () {
      const text = 'Short line here';
      // Followed closely: sung up to the next line, less a breath.
      final close = estimateLineEndMs(text, 10000, 12000);
      expect(close, inInclusiveRange(11700, 12000));
      // Followed by a solo of 30 s: a slow pace for its words, no more.
      final solo = estimateLineEndMs(text, 10000, 40000);
      expect(solo, lessThan(14000));
      expect(solo, greaterThan(10900));
      // The last line of the song.
      expect(estimateLineEndMs(text, 10000, null), solo);
      // Never before its start, whatever the times.
      expect(estimateLineEndMs(text, 10000, 9000), greaterThan(10000));
    });

    test('empty lines and odd spans never throw', () {
      expect(estimateWordSpans('', 0, 1000), isEmpty);
      expect(estimateWordSpans('   ', 0, 1000), isEmpty);
      final backwards = estimateWordSpans('a b', 2000, 1000);
      expect(
        backwards.every((s) => s.startMs == 2000 && s.endMs == 2000),
        isTrue,
      );
      expect(pauseDotSpans(0, 3000).map((s) => s.endMs), [1000, 2000, 3000]);
    });
  });

  group('lyricWordSpans', () {
    final lyrics = TimedLyrics([
      LyricLine(_ms(1000), 'First line of it'),
      LyricLine(_ms(3000), ''),
      LyricLine(
        _ms(20000),
        'Real words',
        words: [
          LyricWord(offset: 0, length: 4, start: _ms(20100), end: _ms(20500)),
          LyricWord(offset: 5, length: 5, start: _ms(20900)),
        ],
      ),
      LyricLine(_ms(60000), 'The end'),
    ], synced: true);

    test('a line without word times is spread up to the next one', () {
      final spans = lyricWordSpans(lyrics, 0);
      expect(spans, hasLength(4));
      expect(spans.first.startMs, 1000);
      expect(spans.last.endMs, inInclusiveRange(2700, 3000));
    });

    test('a pause lights its three dots until the next line', () {
      final spans = lyricWordSpans(lyrics, 1);
      expect(spans, hasLength(3));
      expect(spans.first.startMs, 3000);
      expect(spans.last.endMs, 20000);
      expect(lyricPauseText.length, greaterThanOrEqualTo(5));
    });

    test('real word times are used as they are; an open last word gets a '
        'word\'s time, not the silence after', () {
      final spans = lyricWordSpans(lyrics, 2);
      expect(spans, hasLength(2));
      expect(spans[0].startMs, 20100);
      expect(spans[0].endMs, 20500);
      expect(spans[1].startMs, 20900);
      expect(spans[1].endMs, lessThan(23000));
      expect(spans[1].endMs, greaterThan(20900));
    });

    test('plain lyrics, and indexes out of range, have no word times', () {
      expect(lyricWordSpans(lyrics, -1), isEmpty);
      expect(lyricWordSpans(lyrics, 9), isEmpty);
      final plain = spreadPlainLyrics('One\nTwo', const Duration(minutes: 3));
      expect(lyricWordSpans(plain, 0), isEmpty);
    });

    test('word times that jump around the line fall back to the guess', () {
      final odd = TimedLyrics([
        LyricLine(
          _ms(0),
          'ab cd',
          words: [
            LyricWord(offset: 3, length: 2, start: _ms(0)),
            LyricWord(offset: 0, length: 2, start: _ms(500)),
          ],
        ),
        LyricLine(_ms(2000), 'next'),
      ], synced: true);
      final spans = lyricWordSpans(odd, 0);
      expect(spans.map((s) => s.offset), [0, 3]);
    });
  });

  group('progress of the light', () {
    const spans = [
      WordSpan(offset: 0, length: 3, startMs: 1000, endMs: 2000),
      WordSpan(offset: 4, length: 3, startMs: 2000, endMs: 2500),
      WordSpan(offset: 8, length: 3, startMs: 3000, endMs: 4000),
    ];

    test('words sung plus the fraction of the one being sung', () {
      expect(wordProgressAt(spans, 0), 0);
      expect(wordProgressAt(spans, 1000), 0);
      expect(wordProgressAt(spans, 1500), closeTo(0.5, 1e-9));
      expect(wordProgressAt(spans, 2000), closeTo(1, 1e-9));
      expect(wordProgressAt(spans, 2250), closeTo(1.5, 1e-9));
      // Between two words it waits at the end of the first.
      expect(wordProgressAt(spans, 2700), 2);
      expect(wordProgressAt(spans, 3500), closeTo(2.5, 1e-9));
      expect(wordProgressAt(spans, 4000), 3);
      expect(wordProgressAt(spans, 99999), 3);
      expect(wordProgressAt(const [], 500), 0);
    });

    test('it never goes backwards as time goes on', () {
      var last = 0.0;
      for (var ms = 0; ms <= 4500; ms += 7) {
        final now = wordProgressAt(spans, ms);
        expect(now, greaterThanOrEqualTo(last));
        last = now;
      }
    });

    test('the playhead follows real time at the playback speed', () {
      final head = SmoothPlayhead();
      expect(head.advance(1000, frameMs: 16), 1000);
      // 60 frames of 16 ms at 1.5×, the player reporting what it should.
      var reported = 1000.0;
      var value = 1000;
      for (var i = 0; i < 60; i++) {
        reported += 16 * 1.5;
        value = head.advance(reported.round(), frameMs: 16, rate: 1.5);
      }
      expect(value, closeTo(1000 + 60 * 16 * 1.5, 3));
    });

    test('a wobbling report gives an even, forward-only position', () {
      final head = SmoothPlayhead()..advance(5000, frameMs: 16);
      var last = 5000;
      var truth = 5000.0;
      for (var i = 0; i < 200; i++) {
        truth += 16;
        // The player's own guess shivers by ±25 ms.
        final wobble = (i % 5 - 2) * 12;
        final value = head.advance(truth.round() + wobble, frameMs: 16);
        expect(value, greaterThanOrEqualTo(last));
        // An even pace: never more than twice a frame's worth.
        expect(value - last, lessThanOrEqualTo(33));
        last = value;
      }
      expect(last, closeTo(truth, 40));
    });

    test('a player that waits (the same report twice) holds the light', () {
      final head = SmoothPlayhead()..advance(5000, frameMs: 16);
      var value = 5000;
      for (var i = 0; i < 100; i++) {
        value = head.advance(5000, frameMs: 16);
      }
      expect(value, 5000);
      // It goes on when the player does.
      expect(head.advance(5016, frameMs: 16), greaterThan(5000));
    });

    test('a seek is taken at once, both ways; paused: the report as is', () {
      final head = SmoothPlayhead()..advance(5000, frameMs: 16);
      expect(head.advance(65000, frameMs: 16), 65000);
      expect(head.advance(2000, frameMs: 16), 2000);
      expect(head.advance(2100, frameMs: 16, playing: false), 2100);
      expect(head.advance(1900, frameMs: 16, playing: false), 1900);
      head.reset();
      expect(head.valueMs, isNull);
      // A bad speed is read as 1×.
      expect(head.advance(100, frameMs: 16, rate: double.nan), 100);
      expect(head.advance(116, frameMs: 16, rate: 0), 116);
    });
  });
}
