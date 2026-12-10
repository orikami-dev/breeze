// Breeze 2.4: the lyrics view lights the line being sung word by word, on
// one small leaf; the ⋯ menu holds « Mot à mot »; a long press opens the
// lyrics card's line picker.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/lyrics/karaoke_text.dart';
import 'package:musify/ongaku/lyrics/lyrics_card.dart';
import 'package:musify/ongaku/lyrics/lyrics_card_sheet.dart';
import 'package:musify/ongaku/lyrics/lyrics_settings.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/widgets/synced_lyrics_view.dart';

class _Clock implements LyricsClock {
  final _changes = StreamController<void>.broadcast(sync: true);

  @override
  Duration position = Duration.zero;
  @override
  bool playing = false;
  @override
  double speed = 1;
  final seeks = <Duration>[];

  @override
  Stream<void> get changes => _changes.stream;

  @override
  void seek(Duration to) {
    seeks.add(to);
    position = to;
    _changes.add(null);
  }

  void tell() => _changes.add(null);
}

Duration _ms(int ms) => Duration(milliseconds: ms);

final _delegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// [frames] frames of 16 ms with the player moving on at its speed, as
/// the real one does between two reports.
Future<void> _play(WidgetTester tester, _Clock clock, int frames) async {
  for (var i = 0; i < frames; i++) {
    clock.position += Duration(microseconds: (16000 * clock.speed).round());
    await tester.pump(const Duration(milliseconds: 16));
  }
}

final _lyrics = TimedLyrics([
  LyricLine(_ms(1000), 'First line of the song'),
  LyricLine(_ms(5000), 'Second line, a longer one to sing along'),
  LyricLine(_ms(9000), ''),
  LyricLine(
    _ms(20000),
    'Real word times',
    words: [
      LyricWord(offset: 0, length: 4, start: _ms(20000), end: _ms(21000)),
      LyricWord(offset: 5, length: 4, start: _ms(21000), end: _ms(22000)),
      LyricWord(offset: 10, length: 5, start: _ms(22000), end: _ms(23000)),
    ],
  ),
  LyricLine(_ms(30000), 'Fifth line'),
  LyricLine(_ms(34000), 'Sixth line'),
  LyricLine(_ms(38000), 'Seventh line'),
  LyricLine(_ms(42000), 'The end'),
], synced: true);

const _item = MediaItem(id: 'song', title: 'A song', artist: 'Someone');

Widget _app(
  _Clock clock, {
  TimedLyrics? lyrics,
  bool active = true,
  bool reduce = false,
  Size size = const Size(400, 800),
}) {
  return MaterialApp(
    locale: const Locale('fr'),
    localizationsDelegates: _delegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Inter'),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: child!,
    ),
    home: Scaffold(
      backgroundColor: const Color(0xFF30203A),
      body: OndeaLyricsLines(
        songId: 'song',
        item: _item,
        lyrics: lyrics ?? _lyrics,
        fontSize: 28,
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 0),
        active: active,
        clock: clock,
      ),
    ),
  );
}

KaraokeTextState _karaoke(WidgetTester tester) =>
    tester.state<KaraokeTextState>(find.byType(KaraokeText));

OndeaLyricsLinesState _lines(WidgetTester tester) =>
    tester.state<OndeaLyricsLinesState>(find.byType(OndeaLyricsLines));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_karaoke_view');
    Hive.init(directory.path);
    // In memory: a write from a test's fake clock never reaches the disk.
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() => setLyricsWordByWord(true));

  testWidgets('the line being sung shows its word fill for the position', (
    tester,
  ) async {
    final clock = _Clock()..position = _ms(21500);
    await tester.pumpWidget(_app(clock));
    await _settle(tester);

    // One leaf, on the line being sung; the other lines are plain text.
    expect(find.byType(KaraokeText), findsOneWidget);
    final karaoke = tester.widget<KaraokeText>(find.byType(KaraokeText));
    expect(karaoke.text, 'Real word times');
    expect(find.text('Fifth line'), findsOneWidget);
    // Paused at 21.5 s: one word sung, half of the second.
    expect(_karaoke(tester).progress, closeTo(1.5, 0.01));
    expect(_lines(tester).ticking, isFalse);

    // A seek while paused moves the light at once.
    clock.seek(_ms(22750));
    await tester.pump();
    expect(_karaoke(tester).progress, closeTo(2.75, 0.01));

    // A line without word times: spread over its words.
    clock.seek(_ms(3000));
    await _settle(tester);
    expect(
      tester.widget<KaraokeText>(find.byType(KaraokeText)).text,
      'First line of the song',
    );
    final progress = _karaoke(tester).progress;
    expect(progress, greaterThan(1));
    expect(progress, lessThan(5));

    // A pause: its three dots.
    clock.seek(_ms(14000));
    await _settle(tester);
    final dots = tester.widget<KaraokeText>(find.byType(KaraokeText));
    expect(dots.text, lyricPauseText);
    expect(dots.spans, hasLength(3));
    expect(_karaoke(tester).progress, closeTo(1.36, 0.1));
  });

  testWidgets('while playing: the light moves each frame at the playback '
      'speed, the leaf repaints, and no widget is rebuilt', (tester) async {
    final clock = _Clock()
      ..position = _ms(20000)
      ..playing = true;
    await tester.pumpWidget(_app(clock));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_lines(tester).ticking, isTrue);
    // Let the line's entrance (scale, colour, scroll) finish, then back
    // to the start of the line.
    await _play(tester, clock, 80);
    clock.seek(_ms(20000));
    await _play(tester, clock, 1);

    final rebuilt = <String>[];
    debugOnRebuildDirtyWidget = (element, builtOnce) =>
        rebuilt.add(element.widget.runtimeType.toString());
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final paintsBefore = _karaoke(tester).paints;
    final before = _lines(tester).playheadMs;
    await _play(tester, clock, 30);
    debugOnRebuildDirtyWidget = null;
    final moved = _lines(tester).playheadMs - before;
    expect(moved, closeTo(480, 40));
    expect(_karaoke(tester).progress, closeTo(0.5, 0.06));
    expect(_karaoke(tester).paints - paintsBefore, greaterThanOrEqualTo(25));
    expect(rebuilt, isEmpty, reason: 'rebuilt: $rebuilt');

    // Twice the speed: twice the way in the same time.
    clock
      ..speed = 2
      ..seek(_ms(20000));
    await _play(tester, clock, 1);
    final start = _lines(tester).playheadMs;
    await _play(tester, clock, 20);
    expect(_lines(tester).playheadMs - start, closeTo(640, 50));

    // Paused: nothing ticks any more.
    clock
      ..playing = false
      ..tell();
    await tester.pump();
    expect(_lines(tester).ticking, isFalse);
    final paused = _karaoke(tester).paints;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_karaoke(tester).paints, paused);
  });

  testWidgets('hidden (not active): nothing ticks; shown again: it follows', (
    tester,
  ) async {
    final clock = _Clock()
      ..position = _ms(20500)
      ..playing = true;
    await tester.pumpWidget(_app(clock, active: false));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_lines(tester).ticking, isFalse);

    await tester.pumpWidget(_app(clock));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_lines(tester).ticking, isTrue);
    expect(find.byType(KaraokeText), findsOneWidget);

    await tester.pumpWidget(_app(clock, active: false));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_lines(tester).ticking, isFalse);
    clock.playing = false;
  });

  testWidgets('the karaoke line is laid out exactly like the plain one', (
    tester,
  ) async {
    final clock = _Clock()..position = _ms(6000);
    await tester.pumpWidget(_app(clock));
    await _settle(tester);
    final karaoke = tester.getRect(find.byType(KaraokeText));

    setLyricsWordByWord(false);
    await _settle(tester);
    expect(find.byType(KaraokeText), findsNothing);
    final plain = tester.getRect(
      find.text('Second line, a longer one to sing along'),
    );
    expect(karaoke.size, plain.size);
    expect(karaoke.topLeft, plain.topLeft);
  });

  testWidgets('« Mot à mot » off, reduced motion or lyrics without times: '
      'the whole line lights up, as before', (tester) async {
    final clock = _Clock()..position = _ms(21500);
    setLyricsWordByWord(false);
    await tester.pumpWidget(_app(clock));
    await _settle(tester);
    expect(find.byType(KaraokeText), findsNothing);
    expect(find.text('Real word times'), findsOneWidget);

    setLyricsWordByWord(true);
    await tester.pumpWidget(_app(clock, reduce: true));
    await _settle(tester);
    expect(find.byType(KaraokeText), findsNothing);

    await tester.pumpWidget(
      _app(
        clock,
        lyrics: spreadPlainLyrics(
          'One line\nTwo lines\nThree lines',
          const Duration(seconds: 40),
        ),
      ),
    );
    await _settle(tester);
    expect(find.byType(KaraokeText), findsNothing);
    expect(find.text('Two lines'), findsOneWidget);
  });

  testWidgets('a tap on a line still seeks to it', (tester) async {
    final clock = _Clock()..position = _ms(1500);
    await tester.pumpWidget(_app(clock));
    await _settle(tester);
    await tester.tap(find.text('Fifth line'));
    await _settle(tester);
    expect(clock.seeks, [_ms(30000)]);
    expect(
      tester.widget<KaraokeText>(find.byType(KaraokeText)).text,
      'Fifth line',
    );
  });

  testWidgets('⋯ holds « Mot à mot » (on by default, kept) and the share '
      'entry', (tester) async {
    final clock = _Clock()..position = _ms(21500);
    await tester.pumpWidget(_app(clock));
    await _settle(tester);
    expect(lyricsWordByWord.value, isTrue);

    await tester.tap(find.byKey(const ValueKey('breeze-lyrics-options')));
    await _settle(tester);
    expect(find.text('Mot à mot'), findsOneWidget);
    expect(find.text('Partager des paroles'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.tap(find.text('Mot à mot'));
    await _settle(tester);
    expect(lyricsWordByWord.value, isFalse);
    expect(Hive.box('settings').get(lyricsWordByWordKey), isFalse);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(find.byType(KaraokeText), findsNothing);

    await tester.tap(find.text('Mot à mot'));
    await _settle(tester);
    expect(lyricsWordByWord.value, isTrue);
    expect(find.byType(KaraokeText), findsOneWidget);

    // « Partager des paroles » opens the picker on the line being sung.
    await tester.tap(find.text('Partager des paroles'));
    await _settle(tester);
    expect(find.byType(LyricsCardPicker), findsOneWidget);
    expect(find.text('1 ligne'), findsOneWidget);
  });

  testWidgets('a long press on a line opens the picker with that line', (
    tester,
  ) async {
    final clock = _Clock()..position = _ms(1500);
    await tester.pumpWidget(_app(clock));
    await _settle(tester);
    await tester.longPress(find.text('Fifth line'));
    await _settle(tester);
    expect(find.byType(LyricsCardPicker), findsOneWidget);
    expect(find.text('1 ligne'), findsOneWidget);
    // Nothing was sought.
    expect(clock.seeks, isEmpty);
  });

  group('line picker', () {
    Future<List<LyricsCardChoice>> open(
      WidgetTester tester, {
      int initial = -1,
    }) async {
      final shared = <LyricsCardChoice>[];
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: _delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: LyricsCardPicker(
                lyrics: _lyrics,
                initialLine: initial,
                onShare: shared.add,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return shared;
    }

    Finder row(int i) => find.byKey(ValueKey('breeze-lyrics-card-line-$i'));
    Finder share() => find.byKey(const ValueKey('breeze-lyrics-card-share'));

    testWidgets('nothing picked: the hint, and « Partager » waits', (
      tester,
    ) async {
      final shared = await open(tester);
      expect(find.text('Choisissez 1 à 5 lignes'), findsOneWidget);
      // The pause is not offered: 7 lines with words.
      expect(row(6), findsOneWidget);
      expect(row(7), findsNothing);
      await tester.tap(share());
      await tester.pump();
      expect(shared, isEmpty);
    });

    testWidgets('lines in a row are picked, five at most, then shared in '
        'the chosen shape', (tester) async {
      final shared = await open(tester, initial: 1);
      expect(find.text('1 ligne'), findsOneWidget);
      await tester.tap(row(2));
      await tester.pump();
      expect(find.text('2 lignes'), findsOneWidget);
      // Two further: the lines between come too.
      await tester.tap(row(4));
      await tester.pump();
      expect(find.text('4 lignes'), findsOneWidget);
      await tester.tap(row(0));
      await tester.pump();
      expect(find.text('5 lignes'), findsOneWidget);
      // A sixth does not fit: the selection starts again there.
      await tester.tap(row(5));
      await tester.pump();
      expect(find.text('1 ligne'), findsOneWidget);
      await tester.tap(row(6));
      await tester.pump();

      await tester.tap(find.text('Story'));
      await tester.pump();
      await tester.tap(share());
      await tester.pump();
      expect(shared, hasLength(1));
      expect(shared.single.lines, ['Seventh line', 'The end']);
      expect(shared.single.format, LyricsCardFormat.story);
    });

    testWidgets('the initial line is the next one with words after a pause', (
      tester,
    ) async {
      final shared = await open(tester, initial: 2);
      await tester.tap(share());
      await tester.pump();
      expect(shared.single.lines, ['Real word times']);
      expect(shared.single.format, LyricsCardFormat.square);
    });

    testWidgets('large text (200 %) on a narrow screen: no overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: _delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(14),
              child: LyricsCardPicker(
                lyrics: _lyrics,
                initialLine: 1,
                onShare: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
