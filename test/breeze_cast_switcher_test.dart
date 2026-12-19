// Breeze 3.0 « Diffuser »: the output list in French with large text on
// the narrow cover screen (344 dp, 130 %): this phone, Bluetooth and
// more, the TVs and speakers found, connecting, then casting with the
// device's volume; and the mini player's « Salon · Artiste » line.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_cast_switcher_test.dart \
//     --plain-name 'Breeze 3.0, cast captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/cast-shots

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
import 'package:musify/ongaku/cast/cast_controller.dart';
import 'package:musify/ongaku/cast/cast_discovery.dart';
import 'package:musify/ongaku/cast/cast_media.dart';
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/cast_switcher.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/cast-shots',
);

/// Shows what was found, without sockets.
class _QuietDiscovery extends CastDiscovery {
  int holds = 0;
  @override
  void hold() => holds++;
  @override
  void release() => holds--;
}

class _Connection implements CastConnection {
  _Connection(this.device);
  @override
  final CastDevice device;
  final _statuses = StreamController<CastStatus>.broadcast();
  final _lost = LostSignal();
  bool closed = false;
  @override
  Stream<CastStatus> get statuses => _statuses.stream;
  @override
  Future<void> get lost => _lost.future;
  @override
  bool get canSetVolume => true;
  @override
  Future<void> connect() async {}
  @override
  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoplay = true,
  }) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double level) async {}
  @override
  Future<void> close({bool stopReceiver = true}) async {
    closed = true;
    _lost.fire();
  }
}

class _Host implements CastHost {
  final events = <String>[];
  @override
  Duration get localPosition => const Duration(seconds: 30);
  @override
  bool get localPlaying => true;
  @override
  Future<void> pauseLocal() async => events.add('pauseLocal');
  @override
  Future<void> loadCurrent({required bool play}) async =>
      events.add('loadCurrent');
  @override
  Future<void> resumeLocal(Duration position, {required bool play}) async =>
      events.add('resumeLocal');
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
  Future<String?> localAddress(String deviceHost) async => '127.0.0.1';
}

final _salon = CastDevice(
  id: 'cc:salon',
  name: 'Salon',
  kind: CastKind.chromecast,
  type: CastDeviceType.tv,
  host: '192.168.1.40',
  port: 8009,
);
final _cuisine = CastDevice(
  id: 'dlna:uuid:cuisine',
  name: 'Enceinte de la cuisine avec un très long nom',
  kind: CastKind.dlna,
  type: CastDeviceType.speaker,
  host: '192.168.1.41',
  port: 80,
  dlna: DlnaEndpoints(avTransport: Uri.parse('http://192.168.1.41/av')),
);
final _maison = CastDevice(
  id: 'cc:group',
  name: 'Toute la maison',
  kind: CastKind.chromecast,
  type: CastDeviceType.group,
  host: '192.168.1.42',
  port: 32187,
);

void main() {
  late _QuietDiscovery discovery;
  late _Host host;
  late BreezeCast cast;
  final connections = <_Connection>[];

  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_cast');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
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
    BreezeCast.session.value = null;
    discovery = _QuietDiscovery();
    host = _Host();
    connections.clear();
    cast = BreezeCast(
      host: host,
      resolver: CastMediaResolver(
        headersFor: (_) => const {},
        freshUrl: (_) async => null,
      ),
      connect: (device) {
        final c = _Connection(device);
        connections.add(c);
        return c;
      },
    );
  });

  tearDown(() async {
    BreezeCast.session.value = null;
    await cast.proxy.stop();
  });

  Widget app({ThemeMode mode = ThemeMode.dark, Widget? body}) {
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
        home: Scaffold(
          body: Center(
            child:
                body ??
                Builder(
                  builder: (context) => IconButton(
                    key: const ValueKey('open'),
                    icon: const Icon(Icons.cast_rounded),
                    onPressed: () => showBreezeCastSwitcher(
                      context,
                      controller: () => cast,
                      phoneOutput: 'Haut-parleur',
                      otherOutputs: () {},
                      discovery: discovery,
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
  }

  Future<void> cover(
    WidgetTester tester, {
    Size size = const Size(344, 760),
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> open(
    WidgetTester tester, {
    ThemeMode mode = ThemeMode.dark,
  }) async {
    await tester.pumpWidget(app(mode: mode));
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
  }

  /// Lets real sockets (the relay) and the widgets take turns.
  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('lists this phone, Bluetooth and the devices found', (
    tester,
  ) async {
    await cover(tester);
    discovery
      ..addDevice(_salon)
      ..addDevice(_cuisine)
      ..addDevice(_maison);
    await open(tester);
    expect(discovery.holds, 1);
    expect(find.text('Diffuser'), findsOneWidget);
    expect(find.text('Sur ce téléphone'), findsOneWidget);
    expect(find.text('Haut-parleur'), findsOneWidget);
    expect(find.text('Bluetooth et autres'), findsOneWidget);
    expect(find.text('Téléviseurs et enceintes'), findsOneWidget);
    expect(find.text('Salon'), findsOneWidget);
    expect(find.text('Téléviseur · Google Cast'), findsOneWidget);
    expect(find.text('Enceinte · DLNA'), findsOneWidget);
    expect(find.text('Groupe · Google Cast'), findsOneWidget);
    expect(find.byIcon(Icons.tv_rounded), findsOneWidget);
    expect(find.byIcon(Icons.speaker_group_rounded), findsOneWidget);
    // Breeze 3.1: the relay is plain HTTP on the Wi-Fi.
    expect(find.text('À utiliser sur un Wi-Fi de confiance.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // TVs come first.
    expect(
      tester.getTopLeft(find.text('Salon')).dy,
      lessThan(tester.getTopLeft(find.text('Toute la maison')).dy),
    );
    // Closing stops the search.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(discovery.holds, 0);
  });

  testWidgets('says when nothing is found', (tester) async {
    await cover(tester);
    await open(tester);
    expect(find.text('Aucun appareil trouvé'), findsOneWidget);
    expect(find.text('Utilisez le même Wi-Fi que la TV.'), findsOneWidget);
    expect(find.byKey(const ValueKey('cast-trusted-wifi')), findsNothing);
    discovery.searching.value = true;
    await tester.pump();
    expect(find.text('Recherche…'), findsOneWidget);
    discovery.searching.value = false;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('choosing a TV casts there; « Sur ce téléphone » comes back', (
    tester,
  ) async {
    await cover(tester);
    discovery.addDevice(_salon);
    await open(tester);
    await tester.tap(find.text('Salon'));
    await settleIo(tester);
    expect(BreezeCast.active, isTrue);
    expect(host.events, ['pauseLocal', 'loadCurrent']);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Sur ce téléphone'));
    await settleIo(tester);
    expect(BreezeCast.active, isFalse);
    expect(connections.single.closed, isTrue);
    expect(host.events.last, 'resumeLocal');
  });

  testWidgets('the mini player line names the device', (tester) async {
    await cover(tester);
    const style = TextStyle(fontSize: 13);
    await tester.pumpWidget(
      app(
        body: const SizedBox(
          width: 200,
          child: BreezeCastArtistLine(artist: 'Daft Punk', style: style),
        ),
      ),
    );
    expect(find.text('Daft Punk'), findsOneWidget);
    BreezeCast.session.value = CastSession(_salon, CastPhase.on);
    await tester.pump();
    expect(find.text('Daft Punk'), findsNothing);
    expect(find.textContaining('Salon', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel('Sur Salon, Daft Punk'), findsOneWidget);
  });

  testWidgets('Breeze 3.0, cast captures', (tester) async {
    for (final (device, size) in const [
      ('cover', Size(344, 760)),
      ('phone', Size(390, 844)),
      ('fold', Size(673, 841)),
    ]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await cover(tester, size: size);
        BreezeCast.session.value = null;
        discovery = _QuietDiscovery()
          ..addDevice(_salon)
          ..addDevice(_cuisine)
          ..addDevice(_maison);
        await open(tester, mode: mode);
        await _capture(tester, 'list-$device-${mode.name}');
        await tester.tap(find.text('Salon'));
        await settleIo(tester);
        await _capture(tester, 'casting-$device-${mode.name}');
        await tester.runAsync(cast.stop);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        discovery = _QuietDiscovery();
        await open(tester, mode: mode);
        await _capture(tester, 'empty-$device-${mode.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    }
  }, skip: !_shots);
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
