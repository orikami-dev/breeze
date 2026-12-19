// Breeze 3.1 « réseau »: a radio's live video that does not start ends on
// a clear message with « Réessayer », never an endless spinner.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_live_video_error_test.dart \
//     --plain-name 'live video captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/reseau-shots

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/l10n/reseau_strings.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:musify/widgets/spinner.dart';
import 'package:video_player/video_player.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/reseau-shots',
);

final _fr = ReseauStrings.forLanguage('fr');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final videos = <_FakeVideo>[];
  late _FakeVideo Function() nextVideo;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_live_error');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    _mockPlatform(directory.path);
    audioHandler = MusifyAudioHandler();
    if (_shots) {
      await _loadFonts();
      await Directory(_shotsDir).create(recursive: true);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    videos.clear();
    nextVideo = _FakeVideo.new;
    breezeLiveVideoController = (_) {
      final video = nextVideo();
      videos.add(video);
      return video;
    };
    breezeLiveVideoStartLimit = const Duration(seconds: 20);
  });

  tearDown(() {
    breezeLiveVideoController = VideoPlayerController.networkUrl;
    breezeLiveVideoStartLimit = const Duration(seconds: 20);
  });

  Widget app({
    required Future<Uri> Function() url,
    double textScale = 1,
    ThemeMode mode = ThemeMode.dark,
  }) {
    themes.themeMode = mode;
    themes.brightness = mode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: theme,
        darkTheme: theme,
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    openLiveVideo(context, title: 'Radio Kyoto', url: url),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
  }

  Finder failed() => find.byKey(const ValueKey('breeze-live-failed'));
  Uri live() => Uri.parse('https://example.invalid/live.m3u8');

  testWidgets('a live that never answers: a message after the time limit, '
      'not an endless spinner', (tester) async {
    await tester.pumpWidget(app(url: () => Completer<Uri>().future));
    await open(tester);
    expect(find.byType(Spinner), findsOneWidget);
    expect(failed(), findsNothing);

    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(find.byType(Spinner), findsNothing);
    expect(find.text(_fr.liveFailedTitle), findsOneWidget);
    expect(find.text(_fr.liveFailedBody), findsOneWidget);
    expect(find.text(_fr.liveRetry), findsOneWidget);
    // Not the song clip's text.
    expect(find.text('Pas de vidéo pour ce titre'), findsNothing);
    await close(tester);
  });

  testWidgets('no network: the message at once, « Réessayer » starts the '
      'live when it works again', (tester) async {
    var offline = true;
    await tester.pumpWidget(
      app(
        url: () async {
          if (offline) throw const SocketException('no network');
          return live();
        },
      ),
    );
    await open(tester);
    expect(failed(), findsOneWidget);
    expect(videos, isEmpty);
    // Nothing to play: no play button.
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);

    offline = false;
    await tester.tap(find.text(_fr.liveRetry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(failed(), findsNothing);
    expect(videos, hasLength(1));
    expect(videos.single.playAsked, isTrue);
    expect(find.byType(VideoPlayer), findsOneWidget);
    await close(tester);
    expect(videos.single.disposed, isTrue);
  });

  testWidgets('the player fails to open the stream: the message, and the '
      'player is let go', (tester) async {
    nextVideo = () => _FakeVideo(failInit: true);
    await tester.pumpWidget(app(url: () async => live()));
    await open(tester);
    expect(failed(), findsOneWidget);
    expect(videos.single.disposed, isTrue);
    await close(tester);
  });

  testWidgets('a stream that breaks after it started: the message', (
    tester,
  ) async {
    await tester.pumpWidget(app(url: () async => live()));
    await open(tester);
    expect(find.byType(VideoPlayer), findsOneWidget);
    videos.single.breakDown();
    await tester.pump();
    expect(failed(), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
    await close(tester);
    expect(videos.single.disposed, isTrue);
  });

  testWidgets('a late answer after the time limit is stopped, not shown', (
    tester,
  ) async {
    final slow = Completer<void>();
    nextVideo = () => _FakeVideo(initDone: slow.future);
    await tester.pumpWidget(app(url: () async => live()));
    await open(tester);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(failed(), findsOneWidget);

    slow.complete();
    await tester.pump();
    await tester.pump();
    expect(failed(), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
    expect(videos.single.disposed, isTrue);
    expect(videos.single.playAsked, isFalse);
    await close(tester);
  });

  for (final (name, size) in const [
    ('cover', Size(344, 760)),
    ('phone', Size(390, 844)),
  ]) {
    for (final scale in const [1.3, 2.0]) {
      testWidgets('the message fits the $name screen at '
          '${(scale * 100).round()} %', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          app(
            url: () async => throw const SocketException('no network'),
            textScale: scale,
          ),
        );
        await open(tester);
        expect(tester.takeException(), isNull);
        // Once the « tap to go back » hint is gone (it may cover the button
        // on a small screen with very large text).
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(_fr.liveRetry).hitTestable(), findsOneWidget);
        await close(tester);
      });
    }
  }

  testWidgets('live video captures', (tester) async {
    for (final (device, size, scale) in const [
      ('cover', Size(344, 760), 1.0),
      ('cover-200', Size(344, 760), 2.0),
      ('phone', Size(390, 844), 1.0),
      ('fold', Size(673, 841), 1.0),
    ]) {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          url: () async => throw const SocketException('no network'),
          textScale: scale,
        ),
      );
      await open(tester);
      await _capture(tester, 'live-failed-$device');
      // Controls hidden after a few seconds: the message stays.
      await tester.pump(const Duration(seconds: 4));
      await _capture(tester, 'live-failed-$device-calm');
      await close(tester);
    }
  }, skip: !_shots);
}

/// A video player without a platform.
class _FakeVideo extends VideoPlayerController {
  _FakeVideo({this.failInit = false, this.initDone})
    : super.networkUrl(Uri.parse('https://example.invalid/live.m3u8'));

  final bool failInit;
  final Future<void>? initDone;
  bool playAsked = false;
  bool disposed = false;

  @override
  Future<void> initialize() async {
    if (initDone != null) await initDone;
    if (failInit) throw PlatformException(code: 'VideoError');
    value = value.copyWith(isInitialized: true, size: const Size(1280, 720));
  }

  @override
  Future<void> play() async {
    playAsked = true;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {}

  void breakDown() =>
      value = value.copyWith(errorDescription: 'stream ended unexpectedly');

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_shotsDir/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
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

void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async => null)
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
