import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/lyrics/offline_lyrics.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/services/lyrics/lyrics_models.dart' as musify;
import 'package:musify/services/settings_manager.dart' show offlineMode;

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('ondea_lyrics');
    Hive.init(dir.path);
    for (final box in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(box);
    }
  });

  const lrc = '[00:01.50]First line\n[00:04.00]Second line\n[01:02.25]Last';

  test('synced lyrics are kept as LRC and read back the same', () async {
    final lyrics = parseLrc(lrc)!;
    await keepLyrics('abc', lyrics);
    final back = (await readKeptLyrics('abc', null))!;
    expect(back.synced, isTrue);
    expect(back.lines.map((l) => l.text), [
      'First line',
      'Second line',
      'Last',
    ]);
    expect(back.lines.map((l) => l.time), [
      const Duration(milliseconds: 1500),
      const Duration(seconds: 4),
      const Duration(minutes: 1, seconds: 2, milliseconds: 250),
    ]);
    expect(needsLyrics('abc'), isFalse);
    await forgetLyrics('abc');
    expect(await readKeptLyrics('abc', null), isNull);
    expect(needsLyrics('abc'), isTrue);
  });

  test('plain lyrics are spread again over the real length', () async {
    final plain = spreadPlainLyrics('One\nTwo\nThree', null);
    await keepLyrics('plain1', plain);
    final back = (await readKeptLyrics('plain1', const Duration(minutes: 4)))!;
    expect(back.synced, isFalse);
    expect(back.lines.map((l) => l.text), ['One', 'Two', 'Three']);
    // 6 % of four minutes.
    expect(back.lines.first.time, const Duration(milliseconds: 14400));
  });

  test('a miss is looked up again only after a month', () async {
    await Hive.box('userNoBackup').put('ondeaLyrics_miss', {
      'kind': 'none',
      'at': DateTime(2026, 11, 2).toIso8601String(),
    });
    expect(needsLyrics('miss', now: DateTime(2026, 11, 20)), isFalse);
    expect(needsLyrics('miss', now: DateTime(2026, 12, 7)), isTrue);
    expect(await readKeptLyrics('miss', null), isNull);
  });

  test('without network, kept lyrics show and a miss is not final', () async {
    offlineMode.value = true;
    addTearDown(() => offlineMode.value = false);
    const item = MediaItem(
      id: 'kept1',
      title: 'Song',
      artist: 'Artist',
      extras: {'ytid': 'kept1'},
    );
    // Nothing kept yet: no network call, nothing remembered.
    expect(await fetchTimedLyrics(item), isNull);
    expect(timedLyricsInMemory('kept1'), isNull);

    await keepLyrics('kept1', parseLrc(lrc)!);
    final found = await fetchTimedLyrics(item);
    expect(found?.lines, hasLength(3));
    expect(timedLyricsInMemory('kept1')?.lyrics?.lines, hasLength(3));
  });

  test('lookups at the same time share one', () async {
    offlineMode.value = true;
    addTearDown(() => offlineMode.value = false);
    const item = MediaItem(
      id: 'twice',
      title: 'Song',
      extras: {'ytid': 'twice'},
    );
    final first = fetchTimedLyrics(item);
    final second = fetchTimedLyrics(item);
    expect(identical(first, second), isTrue);
    expect(await first, isNull);
    // Done: the next lookup starts again.
    expect(identical(fetchTimedLyrics(item), first), isFalse);
  });

  test("Musify's synced lyrics keep their times", () {
    final timed = timedFromMusify(
      const musify.Lyrics(
        source: 'test',
        synced: [
          musify.LyricLine(Duration(seconds: 3), 'a'),
          musify.LyricLine(Duration(seconds: 7), 'b'),
        ],
      ),
      const Duration(minutes: 3),
    )!;
    expect(timed.synced, isTrue);
    expect(timed.lines.last.time, const Duration(seconds: 7));
    final plain = timedFromMusify(
      const musify.Lyrics(source: 'test', plain: 'x\ny'),
      const Duration(minutes: 3),
    )!;
    expect(plain.synced, isFalse);
    expect(
      timedFromMusify(const musify.Lyrics(source: 't', plain: ' '), null),
      isNull,
    );
  });

  test('LRC output is what the parser reads', () {
    final lyrics = parseLrc('[02:05.07]x\n[10:00.99]y')!;
    expect(toLrc(lyrics), '[02:05.07]x\n[10:00.99]y');
  });
}
