// Breeze 2.3 « filtres »: the « Titres et artistes masqués » page, the
// explicit switch and the « Radio hors ligne » card.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/filtres/hidden_page.dart';
import 'package:musify/ongaku/filtres/offline_radio_card.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart' show userOfflineSongs;
import 'package:musify/services/settings_manager.dart' show offlineMode;

Map<String, dynamic> _song(String id, String artist) => {
  'ytid': id,
  'title': 'Song $id',
  'artist': artist,
};

class _App extends StatelessWidget {
  const _App({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android),
    locale: const Locale('fr'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final strings = FiltresStrings.forLanguage('fr');

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_filtres_page');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    _mockPlatform(directory.path);
    audioHandler = MusifyAudioHandler();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    OndeaFiltres.resetForTests();
    await OndeaReco.resetForTests();
    offlineMode.value = false;
    userOfflineSongs.value = [];
  });

  Future<void> show(WidgetTester tester, Widget child, {Size? size}) async {
    tester.view.physicalSize = (size ?? const Size(390, 844)) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(child: child));
    await _settle(tester);
  }

  testWidgets('hidden songs and artists, shown again in one tap', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await show(tester, const OndeaHiddenPage());
      expect(find.text(strings.hiddenTitle), findsWidgets);
      expect(find.text(strings.nothingHidden), findsOneWidget);

      OndeaFiltres.hideSong(_song('aaaaaaaaaa1', 'Nami'));
      OndeaFiltres.hideArtist('Kazu');
      await _settle(tester);
      expect(find.text(strings.nothingHidden), findsNothing);
      expect(find.text('Song aaaaaaaaaa1'), findsOneWidget);
      expect(find.text('Kazu'), findsOneWidget);
      expect(find.text(strings.songs.toUpperCase()), findsOneWidget);
      expect(find.text(strings.artists.toUpperCase()), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ondea-show-artist-kazu')));
      await _settle(tester);
      expect(OndeaReco.store.blockedArtists, isEmpty);
      expect(find.text(strings.shownAgain), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('ondea-show-song-aaaaaaaaaa1')),
      );
      await _settle(tester);
      expect(OndeaFiltres.store.songs, isEmpty);
      expect(find.text(strings.nothingHidden), findsOneWidget);
    });
  });

  testWidgets('the page fits a narrow cover screen', (tester) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 12; i++) {
        OndeaFiltres.hideSong(_song('song0000000$i', 'A very long artist $i'));
      }
      await show(tester, const OndeaHiddenPage(), size: const Size(300, 700));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('settings rows: the explicit switch', (tester) async {
    await tester.runAsync(() async {
      await show(
        tester,
        const Scaffold(
          body: Column(
            children: [
              Builder(builder: ondeaHiddenSettingsEntry),
              Builder(builder: ondeaExplicitSettingsEntry),
            ],
          ),
        ),
      );
      expect(find.text(strings.hiddenTitle), findsOneWidget);
      expect(find.text(strings.explicitTitle), findsOneWidget);
      expect(find.text(strings.explicitDesc), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ondea-hide-explicit')));
      await _settle(tester);
      expect(OndeaFiltres.hideExplicit, isTrue);
      final context = tester.element(find.byType(Scaffold));
      expect(ondeaExplicitSettingsTerms(context), contains('explicite'));
    });
  });

  testWidgets('offline radio card: Home only offline, Library with songs', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const card = ValueKey('ondea-offline-radio');
      await show(
        tester,
        const Scaffold(
          body: Column(
            children: [
              OndeaOfflineRadioCard(onlyOffline: true),
              OndeaOfflineRadioCard(),
            ],
          ),
        ),
      );
      expect(find.byKey(card), findsNothing);
      userOfflineSongs.value = [_song('d1', 'A')];
      await _settle(tester);
      expect(find.byKey(card), findsOneWidget);
      expect(find.text(strings.offlineRadioDesc), findsOneWidget);
      offlineMode.value = true;
      await _settle(tester);
      expect(find.byKey(card), findsNWidgets(2));
      expect(find.text(strings.offlineRadioHome), findsOneWidget);
    });
  });
}

/// Frames in real time (Hive writes and the sheets' animations).
Future<void> _settle(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 10));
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
