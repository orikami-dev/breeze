// Breeze 2.4 « fold »: the player of open foldables and tablets. The
// arrangement chosen for each screen (pure functions), the remembered
// choices, and the real player at 700x800, 880x700 and 1280x800: lyrics and
// queue visible together, the lyrics and queue buttons show and hide their
// card, the choice is remembered, nothing overflows (also with text at
// 130 %). Phones and 600 dp tablets keep their layout.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/lecteur/fold_layout.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/widgets/synced_lyrics_view.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/io_service.dart' show applicationDirPath;
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('arrangement', () {
    FoldArrangement of(double w, double h, {double text = 1}) =>
        foldPlayerGeometry(
          Size(w, h),
          padding: const EdgeInsets.only(top: 24, bottom: 16),
          textScale: text,
        ).arrangement;

    test('600 dp tablets and split screens keep the 2.1 panel', () {
      expect(of(600, 960), FoldArrangement.single);
      expect(of(640, 800), FoldArrangement.single);
    });

    test('open Fold, portrait and landscape: lyrics above the queue', () {
      expect(of(673, 841), FoldArrangement.stacked);
      expect(of(700, 840), FoldArrangement.stacked);
      expect(of(720, 800), FoldArrangement.stacked);
      expect(of(880, 700), FoldArrangement.stacked);
      expect(of(1024, 768), FoldArrangement.stacked);
    });

    test('too short for two cards: tabs (short windows, large text)', () {
      expect(of(880, 560), FoldArrangement.tabs);
      expect(of(880, 700, text: 1.3), FoldArrangement.tabs);
      expect(of(700, 840, text: 2), FoldArrangement.tabs);
    });

    test('landscape tablets: three columns', () {
      expect(of(1280, 800), FoldArrangement.columns);
      expect(of(1180, 820), FoldArrangement.columns);
      expect(of(1280, 800, text: 2), FoldArrangement.columns);
    });

    test('the panel stays on the right, full height, beside the cards', () {
      for (final size in const [
        Size(700, 840),
        Size(880, 700),
        Size(1280, 800),
      ]) {
        final g = foldPlayerGeometry(size);
        expect(g.panel.right, size.width);
        expect(g.panel.top, 0);
        expect(g.fullHeight, isTrue);
        expect(g.companion.right, lessThan(g.panel.left));
        expect(g.companion.left, greaterThanOrEqualTo(0));
        expect(g.panel.width, inInclusiveRange(340, 500));
      }
    });

    test('stacked: both cards share the column, the split moves it', () {
      final g = foldPlayerGeometry(const Size(700, 840));
      final both = foldCardRects(g, lyrics: true, queue: true);
      expect(both.showLyrics && both.showQueue, isTrue);
      expect(both.lyrics.bottom, lessThan(both.queue.top));
      expect(both.lyrics.overlaps(both.queue), isFalse);
      expect(both.divider, isNotNull);
      final moved = foldCardRects(g, lyrics: true, queue: true, split: 0.7);
      expect(moved.lyrics.height, greaterThan(both.lyrics.height));
      // Alone, a card takes the whole column.
      final lyricsOnly = foldCardRects(g, lyrics: true, queue: false);
      expect(lyricsOnly.lyrics, g.companion);
      expect(lyricsOnly.showQueue, isFalse);
      expect(lyricsOnly.divider, isNull);
    });

    test('columns: queue | lyrics | player, no overlap', () {
      final g = foldPlayerGeometry(const Size(1280, 800));
      final c = foldCardRects(g, lyrics: true, queue: true);
      expect(c.queue.right, lessThan(c.lyrics.left));
      expect(c.lyrics.right, lessThan(g.panel.left));
      expect(c.queue.width, greaterThanOrEqualTo(300));
      expect(c.lyrics.width, greaterThanOrEqualTo(300));
    });

    test('tabs: one place, the tab chooses the card', () {
      final g = foldPlayerGeometry(const Size(880, 560));
      final lyrics = foldCardRects(g, lyrics: true, queue: true);
      expect(lyrics.tabs, isNotNull);
      expect(lyrics.showLyrics, isTrue);
      expect(lyrics.showQueue, isFalse);
      final queue = foldCardRects(
        g,
        lyrics: true,
        queue: true,
        tab: FoldTab.queue,
      );
      expect(queue.showLyrics, isFalse);
      expect(queue.showQueue, isTrue);
      // One card shown: no tabs.
      expect(foldCardRects(g, lyrics: false, queue: true).tabs, isNull);
    });

    test('remembered choices: read back, odd values fall back', () {
      const prefs = FoldPlayerPrefs(
        lyrics: false,
        split: 0.4,
        tab: FoldTab.queue,
      );
      final back = FoldPlayerPrefs.fromMap(prefs.toMap());
      expect(back.lyrics, isFalse);
      expect(back.queue, isTrue);
      expect(back.split, 0.4);
      expect(back.tab, FoldTab.queue);
      final odd = FoldPlayerPrefs.fromMap({'split': 9, 'tab': 3, 'lyrics': 1});
      expect(odd.split, foldSplitMax);
      expect(odd.tab, FoldTab.lyrics);
      expect(odd.lyrics, isTrue);
      expect(FoldPlayerPrefs.fromMap('x').queue, isTrue);
      expect(foldClampSplit(double.nan), foldSplitDefault);
    });
  });

  group('the player', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('breeze_fold');
      applicationDirPath = directory.path;
      Hive.init(directory.path);
      for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
        await Hive.openBox(name);
      }
      await _loadFonts();
      languageSetting = const Locale('fr');
      _mockPlatform(directory.path);
      audioHandler = MusifyAudioHandler();
    });

    tearDownAll(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    /// Opens the player on a [size] screen with text at [text]; returns
    /// the errors (overflows) seen.
    Future<List<String>> open(
      WidgetTester tester,
      Size size, {
      double text = 1,
      Future<void> Function()? then,
    }) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 72, bottom: 48);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final problems = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) =>
          problems.add(d.exceptionAsString().split('\n').first);
      try {
        await tester.runAsync(() async {
          final songs = [for (var i = 0; i < 6; i++) _song(i)];
          await audioHandler.addPlaylistToQueue(songs, replace: true);
          await Future<void>.delayed(const Duration(milliseconds: 200));
          audioHandler.mediaItem.add(mapToMediaItem(songs.first));
          await tester.pumpWidget(const _App());
          await _pump(tester, frames: 3);
          unawaited(openOngakuNowPlaying(tester.element(find.byType(_Home))));
          await _pump(tester, frames: 15);
          if (then != null) await then();
          Navigator.of(
            tester.element(find.byType(_Home)),
            rootNavigator: true,
          ).popUntil((r) => r.isFirst);
          await _pump(tester, frames: 6);
          await tester.pumpWidget(const SizedBox.shrink());
          await _pump(tester, frames: 2);
        });
      } finally {
        FlutterError.onError = previous;
      }
      return problems;
    }

    bool shown(WidgetTester tester, String slot) => !tester
        .widget<IgnorePointer>(
          find
              .descendant(
                of: find.byKey(ValueKey(slot)),
                matching: find.byType(IgnorePointer),
              )
              .first,
        )
        .ignoring;

    Future<void> tapIcon(WidgetTester tester, IconData icon) async {
      await tester.tap(find.byIcon(icon).hitTestable().first);
      await _pump(tester);
    }

    for (final (name, size) in const [
      ('open Fold portrait 700x800', Size(700, 800)),
      ('open Fold landscape 880x700', Size(880, 700)),
      ('tablet 1280x800', Size(1280, 800)),
    ]) {
      testWidgets('$name: lyrics and queue together, buttons toggle, '
          'remembered', (tester) async {
        await tester.runAsync(
          () => Hive.box('settings').delete('breezeFoldPlayer'),
        );
        final problems = await open(
          tester,
          size,
          then: () async {
            expect(find.byType(SyncedLyricsView), findsOneWidget);
            expect(find.byType(OndeaQueueView), findsOneWidget);
            expect(shown(tester, 'fold-lyrics'), isTrue);
            expect(shown(tester, 'fold-queue'), isTrue);
            final lyrics = tester.getRect(
              find.byKey(const ValueKey('fold-lyrics')),
            );
            final queue = tester.getRect(
              find.byKey(const ValueKey('fold-queue')),
            );
            expect(lyrics.overlaps(queue), isFalse);
            expect(lyrics.width, greaterThan(280));
            expect(queue.height, greaterThan(200));

            // The lyrics button hides the lyrics; the queue takes the room.
            await tapIcon(tester, Icons.format_quote_rounded);
            expect(shown(tester, 'fold-lyrics'), isFalse);
            expect(shown(tester, 'fold-queue'), isTrue);
            final alone = tester.getRect(
              find.byKey(const ValueKey('fold-queue')),
            );
            expect(
              alone.height * alone.width,
              greaterThan(queue.height * queue.width),
            );
            // The queue button hides the queue too, then brings it back.
            await tapIcon(tester, Icons.format_list_bulleted_rounded);
            expect(shown(tester, 'fold-queue'), isFalse);
            await tapIcon(tester, Icons.format_list_bulleted_rounded);
            expect(shown(tester, 'fold-queue'), isTrue);
          },
        );
        expect(problems, isEmpty, reason: problems.join('\n'));
        final stored = FoldPlayerPrefs.fromMap(
          Hive.box('settings').get('breezeFoldPlayer'),
        );
        expect(stored.lyrics, isFalse);
        expect(stored.queue, isTrue);

        // Opened again: the lyrics stay hidden.
        final again = await open(
          tester,
          size,
          then: () async {
            expect(shown(tester, 'fold-lyrics'), isFalse);
            expect(shown(tester, 'fold-queue'), isTrue);
            await tapIcon(tester, Icons.format_quote_rounded);
            expect(shown(tester, 'fold-lyrics'), isTrue);
          },
        );
        expect(again, isEmpty, reason: again.join('\n'));
      });

      testWidgets('$name, text at 130 %: no overflow', (tester) async {
        await tester.runAsync(
          () => Hive.box('settings').delete('breezeFoldPlayer'),
        );
        final problems = await open(
          tester,
          size,
          text: 1.3,
          then: () async {
            expect(find.byType(OndeaQueueView), findsOneWidget);
            // Short with large text: tabs choose the card.
            final tab = find.text('File d’attente');
            if (tab.hitTestable().evaluate().isNotEmpty) {
              await tester.tap(tab.hitTestable().first);
              await _pump(tester);
              expect(shown(tester, 'fold-queue'), isTrue);
              expect(shown(tester, 'fold-lyrics'), isFalse);
            }
          },
        );
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }

    testWidgets('a 600 dp tablet keeps the 2.1 panel (no cards)', (
      tester,
    ) async {
      final problems = await open(
        tester,
        const Size(600, 960),
        then: () async {
          expect(find.byKey(const ValueKey('fold-lyrics')), findsNothing);
        },
      );
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });
}

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android),
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('fr'),
    home: const _Home(),
  );
}

class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Accueil')));
}

Map<String, dynamic> _song(int i) => {
  'ytid': 'fld${i.toString().padLeft(8, '0')}',
  'title': ['Sakura Night', 'Paper Cranes', 'Washi Dreams'][i % 3],
  'artist': ['Hikari Ensemble', 'Nami', 'Kazu'][i % 3],
  'image': '',
  'lowResImage': '',
  'highResImage': '',
  'isLive': false,
  'duration': 200 + i,
};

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

/// Real-time frames: the player starts real timers.
Future<void> _pump(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    )
    ..setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id'] as String;
          messenger
            ..setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (c) async => <String, dynamic>{},
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.events.$id'),
              _NoEvents(),
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.data.$id'),
              _NoEvents(),
            );
        }
        return <String, dynamic>{};
      },
    );
}

class _NoEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}
