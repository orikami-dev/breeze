// Breeze 2.4 « karaoke »: captures of the lyrics view in the middle of a
// line (phone and open Fold, dark and light) and of the lyrics card in
// both shapes, without a device. Same pattern as
// test/ongaku_screenshots_test.dart; skipped in a normal `flutter test`.
//
//   flutter test test/breeze_karaoke_screenshots_test.dart \
//     --plain-name 'Breeze 2.4, karaoke' \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/shots
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/lyrics/lyrics_card.dart';
import 'package:musify/ongaku/lyrics/lyrics_card_sheet.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/screens/ongaku_shell.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/io_service.dart' show applicationDirPath;
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:musify/utilities/mediaitem.dart';

const _enabled = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/karaoke-shots',
);

const _lrc =
    '[00:00.50]Walking through the neon rain\n'
    // A line with real word times (enhanced LRC).
    '[00:04.00]<00:04.00>Paper <00:04.70>cranes <00:05.40>above '
    '<00:06.30>the <00:06.60>train<00:07.60>\n'
    '[00:08.00]Every fold a secret name\n'
    '[00:12.00]Light is falling, I remain\n'
    '[00:16.00]Hold the sky and let it go\n'
    '[00:20.00]Colours drifting soft and slow\n'
    '[00:24.00]Sakura night, sakura night\n'
    '[00:28.00]Fold the dark into the light\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late List<Map<String, dynamic>> songs;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('karaoke_shots');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    await _loadFonts();
    languageSetting = const Locale('fr');
    _mockJustAudio();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => directory.path,
        );
    applicationDirPath = directory.path;
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    songs = await _seed(directory.path);
    await Directory(_outDir).create(recursive: true);
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> lyricsShot(
    WidgetTester tester, {
    required String name,
    required Size size,
    required EdgeInsets padding,
    required ThemeMode mode,
    required Duration at,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.view.padding = FakeViewPadding(
      top: padding.top * 3,
      bottom: padding.bottom * 3,
    );
    addTearDown(tester.view.reset);
    themes.themeMode = mode;
    themes.brightness = mode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;

    await tester.runAsync(() async {
      await audioHandler.addPlaylistToQueue(songs, replace: true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      audioHandler.mediaItem.add(mapToMediaItem(songs.first));

      await tester.pumpWidget(_App(mode: mode));
      NavigationManager.router.go('/home');
      await _settle(tester);
      final context = tester.element(find.byType(OngakuShell));
      // ignore: unawaited_futures
      openOngakuNowPlaying(context);
      await _settle(tester, frames: 20);
      await tester.tap(find.byIcon(Icons.format_quote_rounded).first);
      await _settle(tester, frames: 20);
      // The middle of a line.
      await audioHandler.seek(at);
      await _settle(tester, frames: 25);
      await _capture(tester, name);

      Navigator.of(context, rootNavigator: true).pop();
      await _settle(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, frames: 3);
    });
  }

  // Run alone with --plain-name 'Breeze 2.4, karaoke'.
  for (final (device, size, padding) in const [
    ('phone', Size(390, 844), EdgeInsets.only(top: 44, bottom: 24)),
    ('fold', Size(673, 841), EdgeInsets.only(top: 32, bottom: 20)),
  ]) {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets('Breeze 2.4, karaoke: lyrics, $device ${mode.name}', (
        tester,
      ) async {
        // A line with real word times, then one spread over its words.
        await lyricsShot(
          tester,
          name: 'lyrics-$device-${mode.name}',
          size: size,
          padding: padding,
          mode: mode,
          at: const Duration(milliseconds: 5900),
        );
        await lyricsShot(
          tester,
          name: 'lyrics-$device-${mode.name}-estimated',
          size: size,
          padding: padding,
          mode: mode,
          at: const Duration(milliseconds: 13800),
        );
      }, skip: !_enabled);
    }
  }

  testWidgets('Breeze 2.4, karaoke: line picker', (tester) async {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      themes.themeMode = mode;
      themes.brightness = mode == ThemeMode.dark
          ? Brightness.dark
          : Brightness.light;
      await tester.runAsync(() async {
        await tester.pumpWidget(_App(mode: mode));
        NavigationManager.router.go('/home');
        await _settle(tester);
        final context = tester.element(find.byType(OngakuShell));
        // ignore: unawaited_futures
        showOndeaGlassSheet<void>(
          context,
          scrollable: false,
          builder: (sheet) => LyricsCardPicker(
            lyrics: parseLrc(_lrc)!,
            initialLine: 1,
            onShare: (_) {},
          ),
        );
        await _settle(tester, frames: 15);
        await tester.tap(
          find.byKey(const ValueKey('breeze-lyrics-card-line-2')),
        );
        await _settle(tester);
        await _capture(tester, 'picker-phone-${mode.name}');
        Navigator.of(context, rootNavigator: true).pop();
        await _settle(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        await _settle(tester, frames: 3);
      });
    }
  }, skip: !_enabled);

  testWidgets('Breeze 2.4, karaoke: lyrics card', (tester) async {
    await tester.runAsync(() async {
      Future<ui.Image> decode(Uint8List bytes) async {
        final codec = await ui.instantiateImageCodec(bytes);
        return (await codec.getNextFrame()).image;
      }

      final artworkBytes = await File(songs.first['artworkPath'] as String)
          .readAsBytes();
      final artwork = await decode(artworkBytes);
      final logo = await decode(
        (await rootBundle.load('assets/icons/ic_launcher.png')).buffer
            .asUint8List(),
      );
      final palette =
          await paletteForArtwork(
            Uri.file(songs.first['artworkPath'] as String),
          ) ??
          ArtworkPalette.fallback;
      for (final format in LyricsCardFormat.values) {
        final png = await renderLyricsCard(
          LyricsCardData(
            title: 'Sakura Night',
            artist: 'Hikari Ensemble',
            lines: const [
              'Paper cranes above the train',
              'Every fold a secret name',
              'Light is falling, I remain',
            ],
            colors: palette.colors,
            footer: 'En écoute sur Breeze',
            format: format,
            artwork: artwork,
            logo: logo,
          ),
        );
        await File('$_outDir/card-${format.name}.png').writeAsBytes(png);
      }
      // One long selection, to see the text shrink.
      final long = await renderLyricsCard(
        LyricsCardData(
          title: 'Un titre plutôt long pour voir comment il passe à la ligne',
          artist: 'Hikari Ensemble & Nami',
          lines: const [
            'On s’était dit rendez-vous dans dix ans',
            'Même jour, même heure, mêmes pommes',
            'On verra quand on aura trente ans',
            'Sur les marches de la place des grands hommes',
            'Le jour est venu et moi aussi',
          ],
          colors: palette.colors,
          footer: 'En écoute sur Breeze',
          artwork: artwork,
          logo: logo,
        ),
      );
      await File('$_outDir/card-square-5-lines.png').writeAsBytes(long);
      artwork.dispose();
      logo.dispose();
    });
  }, skip: !_enabled);
}

class _App extends StatelessWidget {
  const _App({required this.mode});

  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp.router(
        themeMode: mode,
        theme: theme,
        darkTheme: theme,
        scrollBehavior: const OngakuScrollBehavior(),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: languageSetting,
        routerConfig: NavigationManager.router,
      ),
    );
  }
}

Future<void> _settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
}

/// Answers just_audio's platform calls so queueing works without a device.
void _mockJustAudio() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        messenger
          ..setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (c) async => c.method == 'load'
                ? {'duration': 200 * 1000 * 1000}
                : <String, dynamic>{},
          )
          ..setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.events.$id'),
            _ReadyEvents(),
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

class _ReadyEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    events.success({
      'processingState': 2, // ready
      'updateTime': DateTime.now().millisecondsSinceEpoch,
      'updatePosition': 0,
      'bufferedPosition': 30 * 1000 * 1000,
      'duration': 200 * 1000 * 1000,
      'currentIndex': 0,
      'icyMetadata': null,
      'androidAudioSessionId': null,
    });
  }

  @override
  void onCancel(Object? arguments) {}
}

/// Loads every font of the app (Inter, icons) so the captures use them.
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

/// Two local songs with a drawn artwork and an .lrc next to the file.
Future<List<Map<String, dynamic>>> _seed(String dir) async {
  const titles = [
    ('Sakura Night', 'Hikari Ensemble', [0xFFE91E63, 0xFF3F51B5]),
    ('Paper Cranes', 'Nami', [0xFF00BCD4, 0xFF1A237E]),
  ];
  final songs = <Map<String, dynamic>>[];
  for (var i = 0; i < titles.length; i++) {
    final (title, artist, colors) = titles[i];
    final art = '$dir/art$i.png';
    await File(art).writeAsBytes(await _artwork(colors[0], colors[1]));
    final audio = '$dir/song$i.mp3';
    await File(audio).writeAsString('');
    await File('$dir/song$i.lrc').writeAsString(_lrc);
    songs.add({
      'id': 'local_seed$i',
      'ytid': 'local_seed$i',
      'title': title,
      'artist': artist,
      'album': 'Origami',
      'audioPath': audio,
      'artworkPath': art,
      'highResImage': '',
      'lowResImage': '',
      'isLive': false,
      'isLocal': true,
      'dateAdded': 1700000000000 + i,
      'duration': 200 + i * 17,
    });
  }
  localSongs.value = songs;
  return songs;
}

Future<Uint8List> _artwork(int from, int to) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(400, 400);
  canvas
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(400, 400), [
          Color(from),
          Color(to),
        ]),
    )
    ..drawCircle(
      const Offset(260, 150),
      90,
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    )
    ..drawCircle(
      const Offset(120, 290),
      60,
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
  final image = await recorder.endRecording().toImage(400, 400);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
