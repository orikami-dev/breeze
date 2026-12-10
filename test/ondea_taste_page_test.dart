// Ondéa 2.0 "Tes goûts": the personalisation switch, the favourite artists
// found by the profile, the familiar / discovery balance, what was set
// aside, the reset, and the song actions ("Moins comme ça", "Ne plus
// recommander cet artiste"). Made-up listening, no network.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_actions.dart';
import 'package:musify/ongaku/reco/taste_page.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;

Map<String, dynamic> _song(String id, String artist) => {
  'ytid': id,
  'title': 'Song $id',
  'artist': artist,
  'highResImage': 'https://i.ytimg.com/vi/$id/hq.jpg',
};

TasteEvent _play(Map song, DateTime at) => TasteEvent.play(
  song,
  at: at,
  listened: const Duration(seconds: 200),
  duration: const Duration(seconds: 200),
  end: PlayEnd.natural,
);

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
  final strings = RecoStrings.forLanguage('fr');

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_taste');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    _mockPlatform(directory.path);
    audioHandler = MusifyAudioHandler();
    await OndeaReco.open();
  });

  tearDownAll(() async {
    await OndeaReco.resetForTests();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    await OndeaReco.resetForTests();
    OndeaReco.statsEnabled = () => true;
    OndeaReco.priors = (_) => TastePriors.empty;
    OndeaReco.clock = () => DateTime(2026, 12, 7, 21);
  });

  void listenEvenings() {
    for (var d = 1; d < 8; d++) {
      for (final (i, artist) in ['Luna', 'Sol'].indexed) {
        // Luna every evening, Sol on some.
        if (artist == 'Sol' && d.isOdd) continue;
        OndeaReco.record(
          _play(_song('song$i${d}xxxx', artist), DateTime(2026, 12, d, 21)),
        );
      }
    }
  }

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(child: child));
    await _settle(tester);
  }

  testWidgets('favourites, when they are heard, and the switch', (
    tester,
  ) async {
    await tester.runAsync(() async {
      listenEvenings();
      await show(tester, const OndeaTastePage());
      expect(find.text(strings.tasteTitle), findsWidgets);
      expect(find.text('Luna'), findsOneWidget);
      expect(find.text('Sol'), findsOneWidget);
      expect(find.text('Surtout le soir'), findsWidgets);
      expect(find.text(strings.balanceValue(30)), findsOneWidget);
      expect(find.text(strings.signals(10)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ondea-personalize')));
      await _settle(tester);
      expect(recoPersonalize.value, isFalse);
      expect(find.text('Luna'), findsNothing);
      expect(find.text(strings.personalOff), findsOneWidget);
      expect(find.byKey(const ValueKey('ondea-discovery-share')), findsNothing);
      // Off: nothing more is recorded.
      OndeaReco.record(_play(_song('songoff0001', 'Luna'), DateTime(2026)));
      expect(OndeaReco.store.events.length, 10);

      await tester.tap(find.byKey(const ValueKey('ondea-personalize')));
      await _settle(tester);
      expect(recoPersonalize.value, isTrue);
    });
  });

  testWidgets('the balance follows the slider', (tester) async {
    await tester.runAsync(() async {
      await show(tester, const OndeaTastePage());
      recoDiscoveryShare.value = 0.5;
      await _settle(tester);
      expect(find.text(strings.balanceValue(50)), findsOneWidget);
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('ondea-discovery-share')),
      );
      slider.onChanged!(0.13);
      expect(recoDiscoveryShare.value, 0.1);
    });
  });

  testWidgets('a favourite blocked, then restored', (tester) async {
    await tester.runAsync(() async {
      listenEvenings();
      await show(tester, const OndeaTastePage());
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('ondea-favorite-sol')),
          matching: find.byType(IconButton),
        ),
      );
      await _settle(tester);
      expect(OndeaReco.store.blockedArtists.keys, ['sol']);
      expect(find.byKey(const ValueKey('ondea-favorite-sol')), findsNothing);
      // The message with its undo covers the bottom of the page.
      expect(find.text(strings.undo), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(OndeaTastePage)))
          .removeCurrentSnackBar();
      await _settle(tester);
      // Breeze 2.3: the artists set aside are listed on « Titres et
      // artistes masqués » only; a row leads there.
      final link = find.byKey(const ValueKey('ondea-hidden-artists-link'));
      await tester.scrollUntilVisible(link, 200);
      await _settle(tester);
      expect(find.text('1 artiste masqué'), findsOneWidget);
      OndeaReco.unblockArtist('sol');
      await _settle(tester);
      expect(link, findsNothing);
      expect(OndeaReco.store.blockedArtists, isEmpty);
    });
  });

  testWidgets('reset asks first, then forgets everything', (tester) async {
    await tester.runAsync(() async {
      listenEvenings();
      OndeaReco.lessLikeThis(_song('setaside001', 'Vent'));
      await show(tester, const OndeaTastePage());
      expect(
        find.byKey(const ValueKey('ondea-less-setaside001')),
        findsOneWidget,
      );
      final reset = find.byKey(const ValueKey('ondea-reset-taste'));
      await tester.scrollUntilVisible(reset, 200);
      await _settle(tester);
      await tester.tap(reset);
      await _settle(tester);
      expect(find.text(strings.resetQuestion), findsOneWidget);
      await tester.tap(find.text(strings.cancel));
      await _settle(tester);
      expect(OndeaReco.store.events, isNotEmpty);

      await tester.tap(reset);
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('ondea-reset-confirm')));
      await _settle(tester);
      expect(OndeaReco.store.events, isEmpty);
      expect(OndeaReco.store.lessLiked, isEmpty);
      expect(find.text(strings.resetDone), findsOneWidget);
      expect(find.text(strings.noFavorites), findsOneWidget);
    });
  });

  testWidgets('the settings row, its state and its search words', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await show(
        tester,
        const Scaffold(body: Builder(builder: ondeaTasteSettingsEntry)),
      );
      expect(find.text(strings.tasteTitle), findsOneWidget);
      expect(find.text(strings.entryDescription), findsOneWidget);
      recoPersonalize.value = false;
      await _settle(tester);
      expect(find.text(strings.personalOff), findsOneWidget);
      final context = tester.element(find.byType(Scaffold));
      expect(ondeaTasteSettingsTerms(context), contains('Vos goûts'));
    });
  });

  testWidgets('song actions: sheet, menu rows and their handler', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final song = _song('aaaaaaaaaa1', 'Nami feat. Kazu');
      await show(tester, const Scaffold(body: SizedBox.expand()));
      final context = tester.element(find.byType(Scaffold));

      unawaitedSheet(showOndeaTasteActions(context, song));
      await _settle(tester);
      expect(find.text(strings.lessLikeThis), findsOneWidget);
      // Breeze 2.3: « Ne plus proposer » replaces « Ne plus recommander ».
      expect(
        find.text(FiltresStrings.forLanguage('fr').hideArtist),
        findsOneWidget,
      );
      expect(
        find.text(FiltresStrings.forLanguage('fr').hideSong),
        findsOneWidget,
      );
      await tester.tap(find.text(strings.lessLikeThis));
      await _settle(tester);
      expect(OndeaReco.store.lessLiked.keys, ['aaaaaaaaaa1']);
      expect(find.text(strings.lessDone), findsOneWidget);
      // Undo from the message.
      await tester.tap(find.text(strings.undo));
      await _settle(tester);
      expect(OndeaReco.store.lessLiked, isEmpty);

      final items = ondeaRecoMenuItems(
        context,
        song,
        Theme.of(context).colorScheme,
      );
      expect(items.length, 3);
      expect(
        ondeaRecoMenuItems(context, {
          'ytid': 'radio',
          'isLive': true,
        }, Theme.of(context).colorScheme),
        isEmpty,
      );
      expect(
        ondeaHandleRecoMenuAction(context, ondeaBlockArtistMenuValue, song),
        isTrue,
      );
      expect(OndeaReco.store.blockedArtists.keys, ['nami']);
      expect(ondeaHandleRecoMenuAction(context, 'play_next', song), isFalse);
      await _settle(tester);
    });
  });

  test('likes, unlikes and playlist adds become signals, imports do not', () {
    List<TasteKind> kinds() => [
      for (final event in OndeaReco.store.events) event.kind,
    ];
    final song = _song('liked000001', 'Nami');
    userLikedSongsList.value = [song];
    expect(kinds(), [TasteKind.like]);
    userLikedSongsList.value = [];
    expect(kinds(), [TasteKind.like, TasteKind.unlike]);
    expect(OndeaReco.store.events.last.artists, ['Nami']);
    // An import or a restore: many at once, not a choice about one song.
    userLikedSongsList.value = [
      for (var i = 0; i < 10; i++) _song('imported00$i', 'X'),
    ];
    expect(kinds().length, 2);

    userCustomPlaylists.value = [
      {
        'ytid': 'customId-1',
        'title': 'Soir',
        'list': [song],
      },
    ];
    expect(kinds().last, TasteKind.playlistAdd);
    userCustomPlaylists.value = [
      {
        'ytid': 'customId-1',
        'title': 'Soir',
        'list': [song, for (var i = 0; i < 8; i++) _song('bulk00000$i', 'Y')],
      },
    ];
    expect(kinds().length, 3);

    // Statistics off: nothing.
    OndeaReco.statsEnabled = () => false;
    userLikedSongsList.value = [];
    userLikedSongsList.value = [_song('liked000002', 'Kazu')];
    expect(kinds().length, 3);
    OndeaReco.statsEnabled = () => true;
    recoPersonalize.value = false;
    userLikedSongsList.value = [];
    expect(kinds().length, 3);
  });
}

void unawaitedSheet(Future<void> future) => future.ignore();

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
