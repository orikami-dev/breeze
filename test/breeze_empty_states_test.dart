// Breeze 3.1: the seven screens that had their own empty state use the
// shared `OndeaEmptyMessage`: Fichiers du téléphone, Tous les titres,
// Réveil, the search without results, the settings search without
// results, a page not found and the « Diffuser » list with nothing found.
// Each one is checked in French, at 200 % text on the cover screen too.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_empty_states_test.dart --plain-name captures \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/empty-shots
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart';
import 'package:musify/ongaku/cast/cast_controller.dart';
import 'package:musify/ongaku/cast/cast_discovery.dart';
import 'package:musify/ongaku/cast/cast_media.dart';
import 'package:musify/ongaku/cast/cast_switcher.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/navigation/ondea_routes.dart'
    show OndeaNotFoundPage;
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show nowPlayingStream;
import 'package:musify/ongaku/reglages/settings_browser.dart';
import 'package:musify/ongaku/reveil/reveil_page.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/screens/local_files_page.dart';
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/unified_search_view.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/screens/settings_page.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/theme/app_themes.dart' as themes;

import 'breeze_reveil_page_test.dart'
    show FakeReveilChannel, FakeReveilLibrary, FakeReveilPlayer;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/empty-shots',
);

class _QuietDiscovery extends CastDiscovery {
  @override
  void hold() {}
  @override
  void release() {}
}

class _Host implements CastHost {
  @override
  Duration get localPosition => Duration.zero;
  @override
  bool get localPlaying => false;
  @override
  Future<void> pauseLocal() async {}
  @override
  Future<void> loadCurrent({required bool play}) async {}
  @override
  Future<void> resumeLocal(Duration position, {required bool play}) async {}
  @override
  void refreshState() {}
  @override
  Future<void> songEnded() async {}
  @override
  void setRemoteVolume(double? level) {}
  @override
  void notify(CastNotice notice, String deviceName) {}
  @override
  Future<void> keepAwake({required bool on}) async {}
  @override
  Future<String?> localAddress(String deviceHost) async => null;
}

OndeaSearchSources _nothing() => OndeaSearchSources(
  songs: (q) async => const [],
  artists: (q) async => const [],
  albums: (q) async => const [],
  playlists: (q) async => const [],
  radios: (q, {online = true}) async => const <WorldStation>[],
  phone: (q) => const [],
  suggestions: (q) async => const [],
);

Widget _app(Widget home, {bool dark = true}) {
  themes.brightness = dark ? Brightness.dark : Brightness.light;
  final theme = getOngakuTheme(getOngakuColorScheme(null, null))
      .copyWith(platform: TargetPlatform.android);
  return RepaintBoundary(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    ),
  );
}

/// The seven screens, each in its empty state: a name, the page and what
/// to do once it is shown (type a search...).
typedef _Screen = (
  String name,
  Widget Function() page,
  Future<void> Function(WidgetTester tester)? then,
);

Future<void> _type(
  WidgetTester tester,
  String text, {
  bool submit = false,
}) async {
  await tester.enterText(find.byType(TextField).first, text);
  if (submit) await tester.testTextInput.receiveAction(TextInputAction.search);
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late BreezeCast cast;

  setUpAll(() async {
    if (_shots) await _loadFonts();
    directory = await Directory.systemTemp.createTemp('breeze_empty');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    nowPlayingStream = () => const Stream.empty();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => directory.path,
        );
    cast = BreezeCast(
      host: _Host(),
      resolver: CastMediaResolver(
        headersFor: (_) => const {},
        freshUrl: (_) async => null,
      ),
    );
  });

  tearDownAll(() async {
    await cast.proxy.stop();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    searchHistoryNotifier.value = [];
    offlineMode.value = false;
    localSongs.value = const [];
    ondeaSettingsSelection.value = null;
    BreezeReveil.resetForTests();
    BreezeReveil.channel = FakeReveilChannel();
    BreezeReveil.player = FakeReveilPlayer();
    BreezeReveil.library = FakeReveilLibrary();
    BreezeReveil.clock = () => DateTime(2026, 12, 9, 6);
  });

  tearDown(BreezeReveil.resetForTests);

  final screens = <_Screen>[
    ('fichiers', () => const LocalFilesPage(), null),
    ('tous-les-titres', () => const OngakuAllSongsPage(), null),
    ('reveil', () => const ReveilPage(), null),
    (
      'recherche',
      () => Scaffold(body: OndeaUnifiedSearch(sources: _nothing())),
      (tester) => _type(tester, 'zzqx', submit: true),
    ),
    (
      'parametres-recherche',
      () => const SettingsPage(),
      (tester) => _type(tester, 'zzqx'),
    ),
    ('introuvable', () => const OndeaNotFoundPage(), null),
    (
      'diffuser',
      () => Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: Material(
              color: Colors.transparent,
              child: BreezeCastPanel(
                cast: cast,
                discovery: _QuietDiscovery(),
                phoneOutput: 'Haut-parleur',
              ),
            ),
          ),
        ),
      ),
      null,
    ),
  ];

  Future<void> show(
    WidgetTester tester,
    _Screen screen, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = true,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_app(screen.$2(), dark: dark));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await screen.$3?.call(tester);
  }

  for (final screen in screens) {
    testWidgets('${screen.$1}: the shared empty state, 200 % on the cover', (
      tester,
    ) async {
      await show(tester, screen);
      expect(find.byType(OndeaEmptyMessage), findsOneWidget);
      await show(tester, screen, size: const Size(344, 882), scale: 2);
      expect(find.byType(OndeaEmptyMessage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('captures', (tester) async {
    Directory(_outDir).createSync(recursive: true);
    for (final screen in screens) {
      await show(tester, screen);
      await _capture(tester, screen.$1);
      await show(tester, screen, size: const Size(344, 882), scale: 2);
      await _capture(tester, '${screen.$1}-cover-200');
      await show(tester, screen, dark: false);
      await _capture(tester, '${screen.$1}-light');
    }
    await tester.pumpWidget(const SizedBox());
  }, skip: !_shots);
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.pump();
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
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
