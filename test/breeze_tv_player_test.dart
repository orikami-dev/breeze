// Breeze 3.1.1 (lot lecteur): the TV player at 960 x 540 dp (a 1080p TV
// at density 2) and 1280 x 720 dp, driven by the remote's keys only.
// - inside the safe area (5 % of each side), no overflow: long titles, no
//   lyrics, a queue of 1 and of 500 titles, large text (130 %);
// - lyrics and queue both at once by default (one above the other at
//   960 dp, side by side at 1280 dp), each shown or hidden by its button,
//   the choice kept;
// - the remote: play/pause first, Up the progress bar (±10 s), Right from
//   the last button into the panels, Up/Down scroll the lyrics then move
//   to the queue, OK plays a row, OK held gives its actions (Monter,
//   Descendre, Retirer de la file), Back leaves a panel then the player,
//   the media keys;
// - cheap to draw: no blur, no shader mask, covers decoded at their size,
//   the lyrics follow the song by colour only.
//
// Captures (1920 x 1080 pixels; lyrics only, queue only, both, none;
// dark and light):
//   flutter test test/breeze_tv_player_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/x
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_capabilities.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/ongaku/tv/tv_player_layout.dart';
import 'package:musify/ongaku/tv/tv_player_panels.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:rxdart/rxdart.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/tv-player-shots',
);

late Directory _dir;
final _covers = <String>[];
final _transport = _Transport();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    _dir = await Directory.systemTemp.createTemp('breeze_tv_player');
    Hive.init(_dir.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    offlineMode.value = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async => null)
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => _dir.path,
      );
    BreezeTvTransport.instance = _transport;
    breezeTvLyricsLoader = (item) async =>
        item.id.startsWith('nolyrics') ? null : _lyrics;
    if (_shots) await _loadFonts();
    for (var i = 0; i < _palette.length; i++) {
      final (from, to) = _palette[i];
      final path = '${_dir.path}/cover-$i.png';
      await File(path).writeAsBytes(await _cover(from, to, i));
      _covers.add(path);
    }
  });

  tearDownAll(() async {
    BreezeTv.debugSet(false);
    BreezeTvTransport.instance = const BreezeTvTransport();
    breezeTvLyricsLoader = fetchTimedLyrics;
    await Hive.close();
    await _dir.delete(recursive: true);
  });

  setUp(() async {
    BreezeTv.debugSet(true);
    await const BreezeTvPanels().save();
    _transport.reset();
  });

  /// Opens the player over a page, the remote on play/pause.
  Future<_Queue> open(
    WidgetTester tester, {
    Size size = const Size(960, 540),
    ThemeMode mode = ThemeMode.dark,
    double text = 1,
    String id = 'song',
    String title = 'Nuit sur la ville',
    int queue = 40,
    int current = 3,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    _transport.items.add(
      MediaItem(
        id: id,
        title: title,
        artist: 'Les Ondes',
        album: 'Lumières',
        artUri: Uri.file(_covers[0]),
        duration: const Duration(minutes: 3, seconds: 42),
        extras: {'ytid': id, 'lowResImage': _covers[0]},
      ),
    );
    final source = _Queue(queue, current: current);
    await tester.pumpWidget(_App(mode: mode, queue: source));
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('open')));
    await _pump(tester);
    expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
    return source;
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await _pump(tester, frames: 4);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await _pump(tester, frames: 5);
  }

  FocusNode? focused() => FocusManager.instance.primaryFocus;

  bool inLyrics() => focused()?.debugLabel == 'Breeze TV lyrics';

  bool inside(Key key) {
    final context = focused()?.context;
    if (context == null) return false;
    if (context.widget.key == key) return true;
    var found = false;
    context.visitAncestorElements((e) {
      found = e.widget.key == key;
      return !found;
    });
    return found;
  }

  Finder lyricsPanel() =>
      find.byKey(const ValueKey('breeze-tv-player-lyrics-panel'));
  Finder queuePanel() =>
      find.byKey(const ValueKey('breeze-tv-player-queue-panel'));

  /// Everything the player draws stays inside the safe area.
  void expectSafe(WidgetTester tester, Size size) {
    final safe = Rect.fromLTRB(
      size.width * 0.05 - 0.5,
      size.height * 0.05 - 0.5,
      size.width * 0.95 + 0.5,
      size.height * 0.95 + 0.5,
    );
    for (final key in [
      'breeze-tv-player-previous',
      'breeze-tv-player-play',
      'breeze-tv-player-queue',
      'breeze-tv-player-progress',
      'breeze-tv-player-title',
      'breeze-tv-player-label',
      'breeze-tv-player-lyrics-panel',
      'breeze-tv-player-queue-panel',
    ]) {
      final finder = find.byKey(ValueKey(key));
      if (finder.evaluate().isEmpty) continue;
      final rect = tester.getRect(finder.first);
      expect(
        safe.contains(rect.topLeft) && safe.contains(rect.bottomRight),
        isTrue,
        reason: '$key at $rect outside $safe',
      );
    }
  }

  group('geometry', () {
    test('960 x 540: safe area of 48 x 27, panels one above the other', () {
      final g = BreezeTvPlayerGeometry.of(const Size(960, 540));
      expect(g.safe, const EdgeInsets.fromLTRB(48, 27, 48, 27));
      expect(g.content, const Size(864, 486));
      expect(g.arrangement, BreezeTvPanelArrangement.stacked);
      expect(g.side, greaterThanOrEqualTo(312));
    });

    test('1280 x 720 and 1920 x 1080: panels side by side', () {
      for (final size in const [Size(1280, 720), Size(1920, 1080)]) {
        final g = BreezeTvPlayerGeometry.of(size);
        expect(g.safe.left, size.width * 0.05);
        expect(g.safe.top, size.height * 0.05);
        expect(g.arrangement, BreezeTvPanelArrangement.columns);
      }
    });

    test('covers are decoded at their size, by steps of 64 px', () {
      expect(BreezeTvArt.decodeWidth(40, 2), 128);
      expect(BreezeTvArt.decodeWidth(232, 2), 512);
      expect(BreezeTvArt.decodeWidth(5000, 2), 1024);
      expect(BreezeTvArt.decodeWidth(double.infinity, 2), 128);
    });
  });

  testWidgets('lyrics and queue both shown by default, inside the safe area, '
      'each hidden and shown by its button, the choice kept', (tester) async {
    await tester.runAsync(() async {
      await open(tester);
      expect(inside(const ValueKey('breeze-tv-player-play')), isTrue);
      expect(lyricsPanel(), findsOneWidget);
      expect(queuePanel(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-panels-stacked')),
        findsOneWidget,
      );
      // Lyrics above the queue, both right of the player column.
      final lyrics = tester.getRect(lyricsPanel());
      final queue = tester.getRect(queuePanel());
      final column = tester.getRect(
        find.byKey(const ValueKey('breeze-tv-player-column')),
      );
      expect(lyrics.bottom, lessThanOrEqualTo(queue.top));
      expect(column.right, lessThan(lyrics.left));
      // The panels take the whole height of the safe area.
      expect(queue.bottom - lyrics.top, closeTo(486, 1));
      expectSafe(tester, const Size(960, 540));
      expect(tester.takeException(), isNull);

      // Right ×3: Paroles; OK hides the lyrics, the remote stays.
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inside(const ValueKey('breeze-tv-player-lyrics')), isTrue);
      expect(find.text('Paroles'), findsWidgets);
      await key(tester, LogicalKeyboardKey.select);
      expect(lyricsPanel(), findsNothing);
      expect(queuePanel(), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-player-lyrics')), isTrue);
      // The queue hidden too: the player alone, artwork in the middle.
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      expect(queuePanel(), findsNothing);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-alone')),
        findsOneWidget,
      );
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      expectSafe(tester, const Size(960, 540));
      // Kept: the next player opens without panels.
      expect(
        BreezeTvPanels.load(),
        const BreezeTvPanels(lyrics: false, queue: false),
      );
      await back(tester);
      expect(find.byType(BreezeTvPlayerPage), findsNothing);
      await tester.tap(find.byKey(const ValueKey('open')));
      await _pump(tester);
      expect(lyricsPanel(), findsNothing);
      expect(queuePanel(), findsNothing);
      // The lyrics back, alone.
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      await key(tester, LogicalKeyboardKey.select);
      expect(lyricsPanel(), findsOneWidget);
      expect(queuePanel(), findsNothing);
      expectSafe(tester, const Size(960, 540));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the remote: play/pause, progress bar ±10 s, into the lyrics, '
      'down to the queue, OK plays a row, Back leaves the panel then the '
      'player', (tester) async {
    await tester.runAsync(() async {
      final queue = await open(tester);
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'play');
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(inside(const ValueKey('breeze-tv-player-progress')), isTrue);
      expect(find.text('← → 10 s'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(_transport.calls.last, 'seek 10');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_transport.calls.last, 'seek -10');
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-player-play')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inside(const ValueKey('breeze-tv-player-previous')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'previous');
      // To the last button, then Right: the lyrics.
      for (var i = 0; i < 5; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inLyrics(), isTrue);
      // Right: the queue below, on the song playing.
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-player-queue-row-0')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-player-queue-row-1')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(queue.calls.last, 'play 4');
      // Up twice: the lyrics again; Left: the buttons.
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(inLyrics(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      // Back from a panel: the buttons; Back from the buttons: closed.
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inLyrics(), isTrue);
      await back(tester);
      expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      await back(tester);
      expect(find.byType(BreezeTvPlayerPage), findsNothing);
      expect(focused(), isNotNull);
    });
  });

  testWidgets('1280 dp: lyrics and queue side by side, Right and Left move '
      'between them', (tester) async {
    await tester.runAsync(() async {
      await open(tester, size: const Size(1280, 720));
      expect(
        find.byKey(const ValueKey('breeze-tv-player-panels-columns')),
        findsOneWidget,
      );
      final lyrics = tester.getRect(lyricsPanel());
      final queue = tester.getRect(queuePanel());
      expect(lyrics.right, lessThanOrEqualTo(queue.left));
      expectSafe(tester, const Size(1280, 720));
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inLyrics(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-player-queue-row-0')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inLyrics(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the media keys work in the player', (tester) async {
    await tester.runAsync(() async {
      await open(tester);
      // In a panel too.
      for (var i = 0; i < 5; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inLyrics(), isTrue);
      _transport.calls.clear();
      for (final k in [
        LogicalKeyboardKey.mediaPlayPause,
        LogicalKeyboardKey.mediaTrackNext,
        LogicalKeyboardKey.mediaTrackPrevious,
        LogicalKeyboardKey.mediaFastForward,
        LogicalKeyboardKey.mediaRewind,
      ]) {
        await key(tester, k);
      }
      expect(_transport.calls, [
        'play',
        'next',
        'previous',
        'seek 10',
        'seek -10',
      ]);
      _transport.isPlaying = true;
      await key(tester, LogicalKeyboardKey.mediaPlayPause);
      expect(_transport.calls.last, 'pause');
    });
  });

  testWidgets('a queue of 500: built lazily, the remote walks it, OK held '
      'gives Monter, Descendre, Retirer de la file', (tester) async {
    await tester.runAsync(() async {
      final queue = await open(tester, queue: 500, current: 10);
      // Rows on screen only.
      expect(find.byType(BreezeTvQueueRow).evaluate().length, lessThan(12));
      // The lyrics hidden, Right from the last button: the queue.
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      await key(tester, LogicalKeyboardKey.select);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-player-queue-row-0')), isTrue);
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await _pump(tester, frames: 4);
      expect(inside(const ValueKey('breeze-tv-player-queue-row-30')), isTrue);
      final row = tester.getRect(
        find.byKey(const ValueKey('breeze-tv-player-queue-row-30')),
      );
      final panel = tester.getRect(queuePanel());
      expect(panel.contains(row.center), isTrue, reason: 'row in view');
      expect(find.byType(BreezeTvQueueRow).evaluate().length, lessThan(16));
      expect(tester.takeException(), isNull);
      // The menu key: the row's actions.
      await key(tester, LogicalKeyboardKey.contextMenu);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      for (final id in ['play', 'moveUp', 'moveDown', 'remove']) {
        expect(
          find.byKey(ValueKey('breeze-tv-action-$id')),
          findsOneWidget,
          reason: id,
        );
      }
      expect(find.text('Monter'), findsOneWidget);
      expect(find.text('Descendre'), findsOneWidget);
      expect(find.text('Retirer de la file'), findsOneWidget);
      // Down to « Monter », OK.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(queue.calls.last, 'move e40 39');
      // Again, down to « Retirer de la file ».
      await key(tester, LogicalKeyboardKey.contextMenu);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.select);
      expect(queue.calls.last, 'remove 40');
    });
  });

  testWidgets('the lyrics follow the song, lit by colour; Up/Down scroll '
      'them while they have the remote', (tester) async {
    await tester.runAsync(() async {
      await open(tester);
      final state = tester.state<BreezeTvLyricsPanelState>(
        find.byType(BreezeTvLyricsPanel),
      );
      expect(state.lyrics, isNotNull);
      expect(state.currentLine, -1);
      _transport.at(const Duration(seconds: 10));
      await _pump(tester, frames: 4);
      expect(state.currentLine, 2);
      final lit = tester.widget<Text>(find.text(_lyrics.lines[2].text));
      expect(lit.style?.fontWeight, FontWeight.w800);
      expect(lit.style?.color?.a, 1);
      final next = tester.widget<Text>(find.text(_lyrics.lines[3].text));
      expect(next.style?.color?.a, lessThan(0.6));
      // Later lines: the list follows.
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.descendant(
              of: lyricsPanel(),
              matching: find.byType(SingleChildScrollView),
            ),
          )
          .controller!;
      _transport.at(const Duration(seconds: 60));
      await _pump(tester, frames: 6);
      expect(state.currentLine, 14);
      final followed = scroll.offset;
      expect(followed, greaterThan(0));
      // With the remote, Up reads back, the song does not pull it away.
      for (var i = 0; i < 5; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inLyrics(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await _pump(tester, frames: 4);
      expect(scroll.offset, lessThan(followed));
      final read = scroll.offset;
      _transport.at(const Duration(seconds: 64));
      await _pump(tester, frames: 4);
      expect(scroll.offset, read);
      // At their end, Down goes on to the queue below.
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-player-queue-row-0')), isTrue);
      // The remote leaves: the lyrics go back to the song.
      await _pump(tester, frames: 4);
      expect(scroll.offset, lessThan(scroll.position.maxScrollExtent));
      final line = tester.getRect(find.text(_lyrics.lines[15].text));
      final panel = tester.getRect(lyricsPanel());
      expect(panel.contains(line.center), isTrue);
    });
  });

  testWidgets('no overflow: long titles, no lyrics, a queue of 1, large '
      'text, 960 and 1280 dp, every panel choice', (tester) async {
    await tester.runAsync(() async {
      for (final size in const [Size(960, 540), Size(1280, 720)]) {
        for (final text in const [1.0, 1.3]) {
          for (final panels in const [
            BreezeTvPanels(),
            BreezeTvPanels(queue: false),
            BreezeTvPanels(lyrics: false),
            BreezeTvPanels(lyrics: false, queue: false),
          ]) {
            await panels.save();
            await open(
              tester,
              size: size,
              text: text,
              id: 'nolyrics-${size.width}-$text',
              title:
                  'Un titre vraiment très long, beaucoup trop long pour '
                  'tenir sur deux lignes, avec un artiste lui aussi',
              queue: 1,
              current: 0,
            );
            final what = '$size $text ${panels.lyrics} ${panels.queue}';
            expect(tester.takeException(), isNull, reason: what);
            expectSafe(tester, size);
            if (panels.lyrics) {
              expect(find.text('Pas de paroles'), findsOneWidget);
            }
            if (panels.queue) {
              expect(find.text('Rien à suivre'), findsOneWidget);
            }
            await tester.pumpWidget(const SizedBox());
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          }
        }
      }
    });
  });

  testWidgets('cheap to draw: no blur, no shader mask, covers decoded small', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await open(tester);
      final player = find.byType(BreezeTvPlayerPage);
      for (final type in [BackdropFilter, ImageFiltered, ShaderMask]) {
        expect(
          find.descendant(of: player, matching: find.byType(type)),
          findsNothing,
          reason: '$type',
        );
      }
      final images = tester.widgetList<Image>(
        find.descendant(of: player, matching: find.byType(Image)),
      );
      expect(images, isNotEmpty);
      for (final image in images) {
        expect(image.image, isA<ResizeImage>());
        expect((image.image as ResizeImage).width, lessThanOrEqualTo(640));
      }
      final backdrop = tester.widget<Image>(
        find.byKey(const ValueKey('breeze-tv-player-backdrop')),
      );
      expect((backdrop.image as ResizeImage).width, 24);
    });
  });

  testWidgets('« Clip » is there with Cirrus only, between the favourite and '
      'the lyrics, and says why nothing opened', (tester) async {
    await tester.runAsync(() async {
      const clip = ValueKey('breeze-tv-player-clip');
      const like = ValueKey('breeze-tv-player-like');
      const lyrics = ValueKey('breeze-tv-player-lyrics');
      addTearDown(BreezeTvCapabilities.debugSet);
      BreezeTvCapabilities.debugSet();
      await open(tester);
      expect(find.byKey(clip), findsNothing);
      for (var i = 0; i < 2; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inside(like), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(lyrics), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inside(like), isTrue);

      // Cirrus installed meanwhile.
      BreezeTvCapabilities.debugSet(clips: true);
      await _pump(tester, frames: 3);
      expect(inside(like), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(clip), isTrue);
      expect(find.text('Clip'), findsOneWidget);
      expectSafe(tester, const Size(960, 540));
      expect(tester.takeException(), isNull);
      // Offline (the tests' setting): not looked for.
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.text("Le clip n'a pas pu s'ouvrir."), findsOneWidget);
      expect(_transport.calls, isEmpty);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(lyrics), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inside(clip), isTrue);
      await _pump(tester, frames: 60);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('captures', () {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets('player ${mode.name}', (tester) async {
        await tester.runAsync(() async {
          final m = mode.name;
          for (final size in const [Size(960, 540), Size(1280, 720)]) {
            final w = size.width.toInt();
            for (final (name, panels) in const [
              ('both', BreezeTvPanels()),
              ('lyrics', BreezeTvPanels(queue: false)),
              ('queue', BreezeTvPanels(lyrics: false)),
              ('none', BreezeTvPanels(lyrics: false, queue: false)),
            ]) {
              await panels.save();
              await open(tester, size: size, mode: mode);
              _transport.at(const Duration(seconds: 22));
              await _pump(tester, frames: 6);
              await _capture(tester, 'tv-player-$w-$name-$m');
              await tester.pumpWidget(const SizedBox());
            }
          }
          // Breeze 3.3: with Cirrus, the remote on « Clip ».
          BreezeTvCapabilities.debugSet(clips: true);
          for (final (name, panels) in const [
            ('both', BreezeTvPanels()),
            ('none', BreezeTvPanels(lyrics: false, queue: false)),
          ]) {
            await panels.save();
            await open(tester, mode: mode);
            _transport.at(const Duration(seconds: 22));
            for (var i = 0; i < 3; i++) {
              await key(tester, LogicalKeyboardKey.arrowRight);
            }
            await _capture(tester, 'tv-player-960-clip-$name-$m');
            await tester.pumpWidget(const SizedBox());
          }
          BreezeTvCapabilities.debugSet();
          // The remote in the panels, large text.
          await const BreezeTvPanels().save();
          await open(tester, mode: mode, text: 1.3);
          _transport.at(const Duration(seconds: 22));
          for (var i = 0; i < 5; i++) {
            await key(tester, LogicalKeyboardKey.arrowRight);
          }
          await _capture(tester, 'tv-player-960-focus-lyrics-130-$m');
          await key(tester, LogicalKeyboardKey.arrowRight);
          await key(tester, LogicalKeyboardKey.arrowDown);
          await _capture(tester, 'tv-player-960-focus-queue-130-$m');
          await key(tester, LogicalKeyboardKey.contextMenu);
          await _pump(tester);
          await _capture(tester, 'tv-player-960-queue-actions-$m');
          await tester.pumpWidget(const SizedBox());
        });
      });
    }
  }, skip: !_shots);
}

final _lyrics = TimedLyrics([
  for (var i = 0; i < 40; i++)
    LyricLine(
      Duration(seconds: 1 + i * 4),
      i.isEven
          ? 'Ligne ${i + 1} des paroles, sous les lumières de la ville'
          : 'Ligne ${i + 1}, on danse encore',
    ),
], synced: true);

const _palette = [
  (0xFF3949AB, 0xFFE91E63),
  (0xFF00897B, 0xFF1A237E),
  (0xFFFF8F00, 0xFFC62828),
  (0xFF8E24AA, 0xFF00ACC1),
  (0xFF43A047, 0xFF0D47A1),
  (0xFFF06292, 0xFFFFB74D),
];

const _titles = [
  ('Rue des Lilas', 'Clémence Arnaud'),
  ('Marée basse', 'Port-Neuf'),
  ('Les heures bleues', 'Élise Garnier'),
  ('Soleil de minuit', 'Atelier Nord'),
  ('Café des sables', 'Jules Marchal'),
  ('Dernier métro', 'Brume Lente'),
  ('Vent du large', 'Port-Neuf'),
];

/// A square cover: a gradient and two soft discs.
Future<Uint8List> _cover(int from, int to, int seed) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(400, 400);
  canvas
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          seed.isEven ? Offset.zero : const Offset(400, 0),
          seed.isEven ? const Offset(400, 400) : const Offset(0, 400),
          [Color(from), Color(to)],
        ),
    )
    ..drawCircle(
      Offset(120.0 + seed * 30, 150),
      90,
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    )
    ..drawCircle(
      const Offset(280, 290),
      70,
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
  final image = await recorder.endRecording().toImage(400, 400);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// Records what the remote asks; the song, its position and the state
/// come from here.
class _Transport extends BreezeTvTransport {
  final calls = <String>[];
  bool isPlaying = false;
  final _items = BehaviorSubject<MediaItem?>();
  final _positions = BehaviorSubject<PositionData>.seeded(_at(Duration.zero));
  final _playing = BehaviorSubject<bool>.seeded(false);

  static PositionData _at(Duration position) =>
      PositionData(position, position, const Duration(seconds: 222));

  void reset() {
    calls.clear();
    isPlaying = false;
    _positions.add(_at(Duration.zero));
  }

  void at(Duration position) => _positions.add(_at(position));

  @override
  bool get playing => isPlaying;

  @override
  MediaItem? get item => _items.valueOrNull;

  @override
  BehaviorSubject<MediaItem?> get items => _items;

  @override
  Stream<bool> get playingChanges => _playing;

  @override
  Stream<PositionData> get positions => _positions;

  @override
  PositionData get position => _positions.value;

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> seekBy(Duration by) async => calls.add('seek ${by.inSeconds}');

  @override
  Future<void> playSong(Map song, {List<Map>? list, int index = 0}) async =>
      calls.add('song ${song['ytid']}');
}

class _Queue implements OndeaQueueSource {
  _Queue(int count, {this.current = 0})
    : songs = [
        for (var i = 0; i < count; i++)
          {
            'ytid': 'q$i',
            'title': _titles[i % _titles.length].$1,
            'artist': _titles[i % _titles.length].$2,
            'lowResImage': _covers[(i + 1) % _covers.length],
            'queueEntryId': 'e$i',
          },
      ];

  final List<Map> songs;
  final calls = <String>[];
  final int current;

  late final _stream = BehaviorSubject<List<Map>>.seeded(songs);

  @override
  Stream<List<Map>> get queue => _stream;

  @override
  int get currentIndex => current;

  @override
  Stream<void> get currentChanges => const Stream.empty();

  @override
  Future<void> play(int index) async => calls.add('play $index');

  @override
  Future<void> remove(int index) async => calls.add('remove $index');

  @override
  Future<void> move(String entryId, int targetIndex) async =>
      calls.add('move $entryId $targetIndex');

  @override
  Future<void> clearUpNext() async {}

  @override
  Future<void> restore(Map song, int index) async {}

  @override
  ValueListenable<bool> get autoplay => ValueNotifier(false);

  @override
  void setAutoplay(bool on) {}

  @override
  ValueListenable<bool> get offline => ValueNotifier(false);

  @override
  bool isLiked(Map song) => false;

  @override
  Future<void> toggleLike(BuildContext context, Map song) async {}
}

/// A page with one button that opens the player over it.
class _App extends StatelessWidget {
  const _App({required this.queue, this.mode = ThemeMode.dark});

  final OndeaQueueSource queue;
  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    themes.brightness = mode == ThemeMode.light
        ? Brightness.light
        : Brightness.dark;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: languageSetting,
        builder: (context, child) => BreezeTvLayer(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const ValueKey('open'),
                onPressed: () => Navigator.of(context).push(
                  PageRouteBuilder<void>(
                    pageBuilder: (_, _, _) => BreezeTvPlayerPage(queue: queue),
                  ),
                ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _pump(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_shots) return;
  await Directory(_shotsDir).create(recursive: true);
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_shotsDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
}

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  for (final font in manifest as List) {
    final loader = FontLoader(font['family'] as String);
    for (final asset in font['fonts'] as List) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
}
