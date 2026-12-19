// Breeze 2.5 « Appareils audio » screens in French with large text on a
// narrow cover screen (344 dp, 130 %): the device list, a device's page
// (on connection, forget), the model picker with fake AutoEq answers, the
// equalizer's « Profil : <modèle> » chip, and the AutoEq client itself.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_casque_pages_test.dart \
//     --plain-name 'Breeze 2.5, casque captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/casque-shots

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/autoeq_client.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:musify/ongaku/casque/autoeq_library.dart';
import 'package:musify/ongaku/casque/casque_binding.dart';
import 'package:musify/ongaku/casque/casque_channel.dart';
import 'package:musify/ongaku/casque/casque_routes.dart';
import 'package:musify/ongaku/casque/casque_store.dart';
import 'package:musify/ongaku/casque/casque_widgets.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show ongakuPushPage;
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/sound/equalizer_page.dart';
import 'package:musify/ongaku/sound/ondea_sound_page.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:ongaku_sound/ongaku_sound.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/casque-shots',
);

const _sony = OutputRoute(OutputType.bluetooth, 'WH-1000XM4', 'bt:WH-1000XM4');
const _wired = OutputRoute(OutputType.wired, '', 'wired:');

const _fixedBand = '''
Preamp: -6.2 dB
Filter 1: ON PK Fc 31 Hz Gain 5.8 dB Q 1.41
Filter 2: ON PK Fc 62 Hz Gain 1.5 dB Q 1.41
Filter 3: ON PK Fc 125 Hz Gain -3.0 dB Q 1.41
Filter 4: ON PK Fc 250 Hz Gain -0.8 dB Q 1.41
Filter 5: ON PK Fc 500 Hz Gain 0.2 dB Q 1.41
Filter 6: ON PK Fc 1000 Hz Gain 0.4 dB Q 1.41
Filter 7: ON PK Fc 2000 Hz Gain -1.9 dB Q 1.41
Filter 8: ON PK Fc 4000 Hz Gain 3.6 dB Q 1.41
Filter 9: ON PK Fc 8000 Hz Gain 1.1 dB Q 1.41
Filter 10: ON PK Fc 16000 Hz Gain -2.5 dB Q 1.41
''';

class _FakeChannel implements CasqueChannel {
  bool allowed = false;
  bool grant = true;
  int requests = 0;
  final background = <bool>[];

  @override
  Future<CasqueAudioStatus> audioStatus() async => const CasqueAudioStatus();

  @override
  Future<bool> takeWake() async => false;

  @override
  Future<bool> setBackgroundConnect({required bool enabled}) async {
    background.add(enabled);
    return enabled;
  }

  @override
  Future<bool> bluetoothAllowed() async => allowed;

  @override
  Future<bool> requestBluetooth() async {
    requests++;
    allowed = grant;
    return grant;
  }

  @override
  Future<bool> prepareToPlay() async => true;

  @override
  Future<void> releasePlayStart() async {}

  /// Breeze 3.1: the phone may refuse a start with the app closed.
  bool phoneRestricts = false;

  @override
  Future<bool> batteryHint({required bool enabled}) async =>
      enabled && phoneRestricts;
}

CasqueDevice _device(
  OutputRoute route, {
  ConnectRule rule = const ConnectRule(),
  DeviceProfile? profile,
  int daysAgo = 0,
}) {
  final seen = DateTime(2026, 12, 10).subtract(Duration(days: daysAgo));
  return CasqueDevice(
    id: route.id,
    type: route.type,
    name: route.name,
    firstSeen: seen,
    lastSeen: seen,
    rule: rule,
    profile: profile,
  );
}

const _hd650 = DeviceProfile(
  model: 'Sennheiser HD 650',
  folder: 'oratory1990/over-ear',
  gains: [5.8, 1.5, -3, -0.8, 0.2, 0.4, -1.9, 3.6, 1.1, -2.5],
  preamp: -6.2,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _FakeChannel channel;
  final asked = <Uri>[];

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_casque');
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

  setUp(() async {
    asked.clear();
    await Hive.box('settings').clear();
    casqueReload();
    channel = _FakeChannel();
    BreezeCasque.channel = channel;
    BreezeCasque.proposals.value = const {};
    OngakuSoundEngine.supported.value = true;
    OngakuSoundEngine.route.value = _sony;
    AutoEqLibrary.reset();
    AutoEqLibrary.newClient = () => AutoEqClient(
      client: MockClient((request) async {
        asked.add(request.url);
        if (request.url.pathSegments.last ==
            'Sennheiser HD 650 FixedBandEQ.txt') {
          return http.Response(_fixedBand, 200);
        }
        return http.Response('Not found', 404);
      }),
    );
  });

  Widget app(String initial, {ThemeMode mode = ThemeMode.light}) {
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/settings/audio',
          builder: (context, state) => const OndeaSoundPage(),
          routes: [
            GoRoute(
              path: 'equalizer',
              builder: (context, state) => const OndeaEqualizerPage(),
            ),
            ...breezeCasqueRoutes(ongakuPushPage),
          ],
        ),
      ],
    );
    themes.themeMode = mode;
    themes.brightness = mode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp.router(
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
        routerConfig: router,
      ),
    );
  }

  /// The cover screen of the Fold (344 dp) with the text at 130 %.
  Future<void> pumpCover(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(344, 760) * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // The bundled list of models is read from the assets for real.
    await tester.runAsync(AutoEqLibrary.entries);
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
  }

  /// Lets a toast go away before the test ends.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  testWidgets('Son lists « Appareils audio » once, in its own group', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app('/settings/audio'));
    await tester.pumpAndSettle();
    expect(find.text('Appareils audio'), findsOneWidget);
    expect(
      find.text('Casques, écouteurs, enceintes, voiture.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Appareils audio'));
    await tester.pumpAndSettle();
    expect(find.text('Pause au retrait'), findsOneWidget);
  });

  testWidgets('the device list, the switches and the permission asked once '
      'with one sentence', (tester) async {
    casqueDevices.value = {
      _sony.id: _device(
        _sony,
        rule: const ConnectRule(action: ConnectAction.favorites),
        profile: _hd650,
      ),
      _wired.id: _device(_wired, daysAgo: 3),
    };
    await pumpCover(tester, app('/settings/audio/devices'));

    expect(find.text('Appareils audio'), findsOneWidget);
    expect(find.text('Pause au retrait'), findsOneWidget);
    expect(find.text('Toujours'), findsOneWidget);
    // The connected one first, with what it does.
    expect(find.text('WH-1000XM4'), findsOneWidget);
    expect(find.text('Connecté · Favoris · Sennheiser HD 650'), findsOneWidget);
    expect(find.text('Casque filaire'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('WH-1000XM4')).dy,
      lessThan(tester.getTopLeft(find.text('Casque filaire')).dy),
    );

    // « Reprise au retour »: off by default, kept.
    expect(casqueResumeOnReturn.value, isFalse);
    await tester.tap(find.byKey(const ValueKey('casque-resume-switch')));
    await tester.pumpAndSettle();
    expect(casqueResumeOnReturn.value, isTrue);
    expect(Hive.box('settings').get('breezeCasqueResumeOnReturn'), isTrue);

    // « Même app fermée »: one sentence first, then Android's question.
    final background = find.byKey(const ValueKey('casque-background-switch'));
    await tester.scrollUntilVisible(
      background,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(background);
    await tester.pumpAndSettle();
    expect(find.text('Appareils à proximité'), findsOneWidget);
    expect(channel.requests, 0);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(casqueBackgroundConnect.value, isFalse);
    expect(channel.requests, 0);

    await tester.tap(background);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(channel.requests, 1);
    expect(casqueBackgroundConnect.value, isTrue);

    // Refused: the switch stays off and says why.
    casqueBackgroundConnect.value = false;
    channel
      ..allowed = false
      ..grant = false;
    await tester.pumpAndSettle();
    await tester.tap(background);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(casqueBackgroundConnect.value, isFalse);
    expect(find.text('Autorisation non accordée.'), findsOneWidget);
    await finish(tester);
  });

  // Breeze 3.1.
  testWidgets('« Batterie non restreinte » shows only while the option is on '
      'and the phone may refuse; cover screen, large text', (tester) async {
    final opened = <String>[];
    BreezeReveil.channel = _Settings(opened);
    addTearDown(() => BreezeReveil.channel = defaultReveilChannel());
    addTearDown(() {
      casqueBackgroundConnect.value = false;
      BreezeCasque.batteryHint.value = false;
    });
    channel
      ..allowed = true
      ..phoneRestricts = true;
    for (final scale in [1.0, 1.3, 2.0]) {
      casqueBackgroundConnect.value = false;
      await BreezeCasque.syncBatteryHint();
      tester.view.physicalSize = const Size(300, 760) * 3;
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(app('/settings/audio/devices'));
      await tester.pumpAndSettle();
      final hint = find.byKey(const ValueKey('casque-battery-hint'));
      expect(hint, findsNothing);

      casqueBackgroundConnect.value = true;
      await BreezeCasque.syncBatteryHint();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        hint,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(hint);
      await tester.pumpAndSettle();
      expect(find.text('Batterie non restreinte'), findsOneWidget);
      // With very large text the words keep the row's width.
      expect(find.text('Autoriser'), scale > 1.3 ? findsNothing : findsOne);
      // Under the group: where the setting is.
      final note = find.textContaining('Batterie > Non restreinte');
      await tester.scrollUntilVisible(
        note,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(note, findsOne);
      await tester.ensureVisible(hint);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'text scale $scale');

      // « Autoriser » opens Breeze's page in Android's settings; done
      // there, the hint goes.
      opened.clear();
      channel.phoneRestricts = false;
      await tester.tap(hint);
      await tester.pumpAndSettle();
      expect(opened, ['app']);
      expect(hint, findsNothing);
      channel.phoneRestricts = true;
    }
  });

  testWidgets('no device yet: one sentence says how they come', (tester) async {
    await pumpCover(tester, app('/settings/audio/devices'));
    expect(
      find.text('Branchez un casque ou une enceinte : il apparaît ici.'),
      findsOneWidget,
    );
  });

  testWidgets('a device: what plays on connection, shuffle, forget', (
    tester,
  ) async {
    casqueDevices.value = {_sony.id: _device(_sony)};
    await pumpCover(tester, app(breezeAudioDevicePath(_sony.id)));

    expect(find.text('WH-1000XM4'), findsOneWidget);
    expect(find.text('Bluetooth · Connecté'), findsOneWidget);
    expect(find.text('Rien'), findsOneWidget);
    // Nothing to shuffle yet.
    expect(find.byKey(const ValueKey('casque-shuffle-switch')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('casque-on-connect')));
    await tester.pumpAndSettle();
    expect(find.text('Mix du jour'), findsOneWidget);
    expect(find.text('Téléchargements'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('casque-action-favorites')));
    await tester.pumpAndSettle();
    expect(casqueDevices.value[_sony.id]!.rule.action, ConnectAction.favorites);
    expect(find.text('Favoris'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('casque-shuffle-switch')));
    await tester.pumpAndSettle();
    expect(casqueDevices.value[_sony.id]!.rule.shuffle, isTrue);
    // Kept in the box.
    final stored = Hive.box('settings').get('breezeCasqueDevices') as Map;
    expect((stored[_sony.id] as Map)['rule'], {
      'action': 'favorites',
      'shuffle': true,
    });

    final forget = find.byKey(const ValueKey('casque-forget'));
    await tester.ensureVisible(forget);
    await tester.pumpAndSettle();
    await tester.tap(forget);
    await tester.pumpAndSettle();
    expect(find.text('Oublier cet appareil ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Oublier'));
    await tester.pumpAndSettle();
    expect(casqueDevices.value, isEmpty);
  });

  testWidgets('the model picker: the name\'s model first, a search, one '
      'file fetched over HTTPS, AutoEq credited', (tester) async {
    casqueDevices.value = {_sony.id: _device(_sony)};
    await pumpCover(tester, app(breezeAudioDevicePath(_sony.id)));

    expect(find.text('Égaliseur automatique'), findsOneWidget);
    expect(find.text('Aucun'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('casque-auto-eq')));
    await tester.pumpAndSettle();

    expect(find.text('Modèle'), findsOneWidget);
    // The Bluetooth name's model, shown, never applied by itself.
    expect(find.text('Sony WH-1000XM4'), findsOneWidget);
    expect(casqueDevices.value[_sony.id]!.profile, isNull);
    expect(asked, isEmpty);
    expect(
      find.textContaining('AutoEq de Jaakko Pasanen (licence MIT)'),
      findsOneWidget,
    );

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('casque-model-search')),
        matching: find.byType(TextField),
      ),
      'hd650',
    );
    await tester.pumpAndSettle();
    // Searching reads the bundled list only.
    expect(asked, isEmpty);
    final row = find.byKey(
      const ValueKey('casque-model-oratory1990/over-ear/Sennheiser HD 650'),
    );
    expect(row, findsOneWidget);
    await tester.tap(row);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(asked, hasLength(1));
    expect(asked.single.scheme, 'https');
    expect(asked.single.host, 'raw.githubusercontent.com');
    final profile = casqueDevices.value[_sony.id]!.profile!;
    expect(profile.model, 'Sennheiser HD 650');
    expect(profile.gains, hasLength(10));
    expect(profile.gains.every((g) => g.abs() <= 12), isTrue);
    expect(profile.preamp, lessThanOrEqualTo(0));
    // Back on the device's page, with the profile's switch.
    expect(find.text('Profil appliqué.'), findsOneWidget);
    expect(find.text('Sennheiser HD 650'), findsOneWidget);
    expect(find.byKey(const ValueKey('casque-profile-switch')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a model AutoEq no longer has says so', (tester) async {
    casqueDevices.value = {_sony.id: _device(_sony)};
    await pumpCover(tester, app(breezeAutoEqPickerPath(_sony.id)));
    await tester.tap(find.text('Sony WH-1000XM4'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Profil introuvable. Actualisez la liste.'), findsOne);
    expect(casqueDevices.value[_sony.id]!.profile, isNull);
    // The three files were tried, nothing else.
    expect(asked, hasLength(3));
    await finish(tester);
  });

  testWidgets('equalizer: « Profil : <modèle> », one tap turns it off', (
    tester,
  ) async {
    casqueDevices.value = {_sony.id: _device(_sony, profile: _hd650)};
    await pumpCover(tester, app('/settings/audio/equalizer'));

    expect(find.text('Profil : Sennheiser HD 650'), findsOneWidget);
    expect(OngakuSoundEngine.deviceProfileGains, _hd650.gains);
    await tester.tap(find.byKey(const ValueKey('casque-profile-chip')));
    await tester.pumpAndSettle();
    expect(casqueDevices.value[_sony.id]!.profile!.enabled, isFalse);
    expect(OngakuSoundEngine.deviceProfileGains, isNull);
    expect(
      find.text('Profil désactivé. Touchez pour le remettre.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('casque-profile-chip')));
    await tester.pumpAndSettle();
    expect(casqueDevices.value[_sony.id]!.profile!.enabled, isTrue);

    // Another output: not this profile.
    OngakuSoundEngine.route.value = OutputRoute.speaker;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('casque-profile-chip')), findsNothing);
    expect(OngakuSoundEngine.deviceProfileGains, isNull);
  });

  testWidgets('equalizer: a proposed model asks before anything is applied', (
    tester,
  ) async {
    casqueDevices.value = {_sony.id: _device(_sony)};
    final entry = await tester.runAsync(
      () => breezeProposalFor(casqueDevices.value[_sony.id]!),
    );
    expect(entry?.name, 'Sony WH-1000XM4');
    BreezeCasque.proposals.value = {_sony.id: entry!};
    await pumpCover(tester, app('/settings/audio/equalizer'));

    expect(find.text('Proposé : Sony WH-1000XM4'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('casque-profile-chip')));
    await tester.pumpAndSettle();
    expect(find.text('Appliquer'), findsOneWidget);
    expect(find.text('Non merci'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('casque-proposal-decline')));
    await tester.pumpAndSettle();
    expect(casqueDevices.value[_sony.id]!.proposalDeclined, isTrue);
    expect(casqueDevices.value[_sony.id]!.profile, isNull);
    expect(BreezeCasque.proposals.value, isEmpty);
    expect(asked, isEmpty);
    // Declined: never proposed again.
    expect(
      await tester.runAsync(
        () => breezeProposalFor(casqueDevices.value[_sony.id]!),
      ),
      isNull,
    );
  });

  group('AutoEq client', () {
    const entry = AutoEqEntry(
      name: 'Sennheiser HD 650',
      folder: 'oratory1990/over-ear',
    );

    test('the next file is tried when one is missing', () async {
      final paths = <String>[];
      final client = AutoEqClient(
        client: MockClient((request) async {
          paths.add(request.url.pathSegments.last);
          if (request.url.path.endsWith('ParametricEQ.txt')) {
            return http.Response(
              'Preamp: -3.0 dB\n'
              'Filter 1: ON LSC Fc 105 Hz Gain 3.0 dB Q 0.70\n',
              200,
            );
          }
          return http.Response('', 404);
        }),
      );
      final curve = await client.fetchCurve(entry);
      expect(curve.filters, hasLength(1));
      expect(paths, [
        'Sennheiser HD 650 FixedBandEQ.txt',
        'Sennheiser HD 650 ParametricEQ.txt',
      ]);
    });

    test(
      'an answer too large, a server error or a timeout is refused',
      () async {
        Future<AutoEqException> fails(
          MockClient mock, {
          Duration? limit,
        }) async {
          final client = AutoEqClient(
            client: mock,
            timeout: limit ?? const Duration(seconds: 12),
          );
          try {
            await client.fetchCurve(entry);
          } on AutoEqException catch (e) {
            return e;
          }
          fail('no exception');
        }

        final big = await fails(
          MockClient((_) async => http.Response('x' * 40000, 200)),
        );
        expect(big.message, 'answer too large');
        final error = await fails(
          MockClient((_) async => http.Response('', 500)),
        );
        expect(error.notFound, isFalse);
        final slow = await fails(
          MockClient((_) async {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            return http.Response(_fixedBand, 200);
          }),
          limit: const Duration(milliseconds: 20),
        );
        expect(slow.message, 'timeout');
        final missing = await fails(
          MockClient((_) async => http.Response('', 404)),
        );
        expect(missing.notFound, isTrue);
      },
    );

    test('a model with an odd name or folder is never asked for', () async {
      var asked = 0;
      final client = AutoEqClient(
        client: MockClient((_) async {
          asked++;
          return http.Response(_fixedBand, 200);
        }),
      );
      for (final odd in const [
        AutoEqEntry(name: '../../etc', folder: 'oratory1990/over-ear'),
        AutoEqEntry(name: 'HD 650', folder: 'oratory1990'),
        AutoEqEntry(name: 'HD 650', folder: 'a/b/c'),
      ]) {
        await expectLater(
          client.fetchCurve(odd),
          throwsA(isA<AutoEqException>()),
        );
      }
      expect(asked, 0);
    });

    test('the list is refused when it is not the list', () async {
      final client = AutoEqClient(
        client: MockClient(
          (_) async => http.Response(
            '# Recommended Results\n'
            '- [Sennheiser HD 650](./oratory1990/over-ear/Sennheiser%20HD%20650)\n',
            200,
          ),
        ),
      );
      await expectLater(client.fetchList(), throwsA(isA<AutoEqException>()));
      expect(await client.fetchList(minModels: 1), hasLength(1));
    });
  });

  // Captures for Orikami: phone and open Fold, light and dark.
  testWidgets('Breeze 2.5, casque captures', (tester) async {
    casqueDevices.value = {
      _sony.id: _device(
        _sony,
        rule: const ConnectRule(
          action: ConnectAction.playlist,
          playlistId: 'p1',
          playlistTitle: 'Trajet du matin',
          shuffle: true,
        ),
        profile: _hd650,
      ),
      _wired.id: _device(_wired, daysAgo: 2),
      'bt:JBL Flip 6': _device(
        const OutputRoute(OutputType.bluetooth, 'JBL Flip 6', 'bt:JBL Flip 6'),
        daysAgo: 5,
      ),
      'bt:Galaxy Buds2 Pro': _device(
        const OutputRoute(
          OutputType.bluetooth,
          'Galaxy Buds2 Pro',
          'bt:Galaxy Buds2 Pro',
        ),
        rule: const ConnectRule(action: ConnectAction.resume),
        daysAgo: 1,
      ),
    };
    for (final (device, size) in const [
      ('cover', Size(344, 760)),
      ('phone', Size(390, 844)),
      ('fold', Size(673, 841)),
    ]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.runAsync(AutoEqLibrary.entries);
        for (final (name, location) in [
          ('devices', '/settings/audio/devices'),
          ('device', breezeAudioDevicePath(_sony.id)),
          ('picker', breezeAutoEqPickerPath('bt:Galaxy Buds2 Pro')),
          ('equalizer', '/settings/audio/equalizer'),
        ]) {
          await tester.pumpWidget(app(location, mode: mode));
          await tester.pumpAndSettle();
          await _capture(tester, '$name-$device-${mode.name}');
        }
        // The rule's sheet over the device page.
        await tester.pumpWidget(
          app(breezeAudioDevicePath(_sony.id), mode: mode),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('casque-on-connect')));
        await tester.pumpAndSettle();
        await _capture(tester, 'connect-sheet-$device-${mode.name}');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  }, skip: !_shots);

  // Breeze 3.1: « Batterie non restreinte », cover screen and phone.
  testWidgets('Breeze 3.1, battery hint captures', (tester) async {
    casqueDevices.value = {
      _sony.id: _device(
        _sony,
        rule: const ConnectRule(action: ConnectAction.favorites),
      ),
    };
    channel
      ..allowed = true
      ..phoneRestricts = true;
    casqueBackgroundConnect.value = true;
    addTearDown(() {
      casqueBackgroundConnect.value = false;
      BreezeCasque.batteryHint.value = false;
    });
    await BreezeCasque.syncBatteryHint();
    for (final (device, size, scale) in const [
      ('cover', Size(344, 760), 1.0),
      ('cover-x2', Size(344, 760), 2.0),
      ('phone', Size(390, 844), 1.0),
    ]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(app('/settings/audio/devices', mode: mode));
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, 'battery-hint-$device-${mode.name}');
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

/// Android's settings, as the alarm's channel opens them.
class _Settings extends Fake implements ReveilChannel {
  _Settings(this.opened);

  final List<String> opened;

  @override
  Future<bool> openSettings(String which) async {
    opened.add(which);
    return true;
  }
}
