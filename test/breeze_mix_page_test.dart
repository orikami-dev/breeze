// Breeze 2.1 « Créer un mix »: the entry of the song menu (opens the mix
// page, or says a connection is needed offline), the mix page (title,
// Lecture, Aléatoire, the songs, Lire ensuite, À la suite) and
// « Enregistrer en playlist » (a user playlist with the mix's songs and the
// name chosen, then « Voir »). Made-up songs, no network.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/bibliotheque/song_selection.dart';
import 'package:musify/ongaku/l10n/mix_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/mix/song_mix.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart';
import 'package:musify/ongaku/mix/song_mix_page.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/widgets/overflow_menu_button.dart';
import 'package:musify/widgets/song_bar.dart';

String _id(String key) => key.padRight(11, '0').substring(0, 11);

Map<String, dynamic> _song(String key, String artist, [String? title]) => {
  'ytid': _id(key),
  'title': title ?? 'Song $key',
  'artist': artist,
  'duration': 200,
};

final _seed = _song('seed', 'Nami', 'Lumière');
final _mixSongs = <Map>[
  _seed,
  _song('kazu1', 'Kazu'),
  _song('rio01', 'Rio'),
  _song('sol01', 'Sol'),
];

class _FakeSource extends SongMixSource {
  final relatedAsked = <String>[];

  @override
  Future<List<Map<String, dynamic>>> related(String videoId) async {
    relatedAsked.add(videoId);
    return [for (final song in _mixSongs.skip(1)) Map.of(song.cast())];
  }

  @override
  Future<List<Map<String, dynamic>>> search(String query) async => const [];
}

class _FakeQueue extends OndeaAppSongActions {
  final next = <List<Map>>[];
  final later = <List<Map>>[];

  @override
  Future<void> playNext(List<Map> songs) async => next.add(songs);

  @override
  Future<void> addToQueue(List<Map> songs) async => later.add(songs);
}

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
  final strings = MixStrings.forLanguage('fr');
  final nav = NavigationStrings.forLanguage('fr');

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_mix');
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

  setUp(() {
    offlineMode.value = false;
    userCustomPlaylists.value = [];
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(child: child));
    await _settle(tester);
  }

  testWidgets('song menu: « Créer un mix » opens the mix page', (tester) async {
    await tester.runAsync(() async {
      // Musify's song menu is 280 px wide: its rows overflow with the
      // square test font (not on a phone).
      _ignoreOverflow();
      final source = _FakeSource();
      songMixSource = source;
      addTearDown(() => songMixSource = const YoutubeSongMixSource());
      await show(
        tester,
        Scaffold(body: ListView(children: [SongBar(_seed, true)])),
      );
      await tester.tap(find.byType(OverflowMenuButton<String>));
      await _settle(tester);
      expect(find.text(strings.createMix), findsOneWidget);
      await tester.tap(find.text(strings.createMix));
      await _settle(tester, frames: 20);
      expect(find.byType(OndeaSongMixPage), findsOneWidget);
      expect(source.relatedAsked.first, _id('seed'));
      expect(find.text(strings.mixTitle('Lumière')), findsOneWidget);
    });
  });

  testWidgets('offline: the entry says a connection is needed', (tester) async {
    await tester.runAsync(() async {
      await show(tester, const Scaffold(body: SizedBox.expand()));
      final context = tester.element(find.byType(Scaffold));
      final items = ondeaMixMenuItems(
        context,
        _seed,
        Theme.of(context).colorScheme,
      );
      expect(items, hasLength(1));
      expect(
        ondeaMixMenuItems(context, {
          'ytid': 'radio',
          'title': 'Radio',
          'isLive': true,
        }, Theme.of(context).colorScheme),
        isEmpty,
      );
      expect(ondeaHandleMixMenuAction(context, 'play_next', _seed), isFalse);

      offlineMode.value = true;
      expect(
        ondeaHandleMixMenuAction(context, ondeaCreateMixMenuValue, _seed),
        isTrue,
      );
      await _settle(tester);
      expect(find.text(strings.needsConnection), findsOneWidget);
      expect(find.byType(OndeaSongMixPage), findsNothing);
    });
  });

  testWidgets('mix page: title, buttons, songs, queue', (tester) async {
    await tester.runAsync(() async {
      final queue = _FakeQueue();
      songMixQueue = queue;
      addTearDown(() => songMixQueue = const OndeaAppSongActions());
      await show(
        tester,
        OndeaSongMixPage(
          seed: _seed,
          make: (seed) async => SongMix(seed: seed, songs: _mixSongs),
        ),
      );
      expect(find.text(strings.mixTitle('Lumière')), findsOneWidget);
      expect(find.text(strings.withArtists('Kazu, Rio, Sol')), findsOneWidget);
      expect(find.byType(SongMixCover), findsOneWidget);
      expect(find.text(nav.play), findsOneWidget);
      expect(find.text(nav.shuffle), findsOneWidget);
      expect(find.byType(SongBar), findsNWidgets(4));

      await tester.tap(find.byKey(const ValueKey('breeze-mix-next')));
      await _settle(tester);
      expect(queue.next.single.first, same(_seed));
      expect(find.text(strings.addedNext), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('breeze-mix-later')));
      await _settle(tester);
      expect(queue.later.single, hasLength(4));
    });
  });

  testWidgets('mix page: nothing found, then again', (tester) async {
    await tester.runAsync(() async {
      var calls = 0;
      await show(
        tester,
        OndeaSongMixPage(
          seed: _seed,
          make: (seed) async {
            calls++;
            return SongMix(seed: seed, songs: calls == 1 ? [seed] : _mixSongs);
          },
        ),
      );
      expect(find.text(strings.nothing), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('breeze-mix-retry')));
      await _settle(tester);
      expect(find.text(strings.mixTitle('Lumière')), findsOneWidget);
    });
  });

  testWidgets('« Enregistrer en playlist »: name, playlist, « Voir »', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await show(
        tester,
        OndeaSongMixPage(
          seed: _seed,
          make: (seed) async => SongMix(seed: seed, songs: _mixSongs),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('breeze-mix-save')));
      await _settle(tester);
      // The name suggested, editable.
      final field = find.byKey(const ValueKey('breeze-mix-name'));
      expect(
        tester.widget<TextField>(field).controller!.text,
        strings.playlistName('Lumière'),
      );
      await tester.enterText(field, 'Mix du soir');
      await tester.tap(find.byKey(const ValueKey('breeze-mix-name-save')));
      await _settle(tester);

      final saved = getUserCustomPlaylists().single;
      expect(saved['title'], 'Mix du soir');
      expect(saved['source'], 'user-created');
      expect(
        [for (final song in saved['list'] as List) song['ytid']],
        [for (final song in _mixSongs) song['ytid']],
      );
      final stored = Hive.box('user').get('customPlaylists') as List;
      expect(stored.single['title'], 'Mix du soir');
      expect(find.text(strings.saved), findsOneWidget);
      expect(find.text(strings.view), findsOneWidget);
    });
  });

  testWidgets('cancelled or empty name: nothing saved', (tester) async {
    await tester.runAsync(() async {
      await show(
        tester,
        OndeaSongMixPage(
          seed: _seed,
          make: (seed) async => SongMix(seed: seed, songs: _mixSongs),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('breeze-mix-save')));
      await _settle(tester);
      await tester.tap(find.text(strings.cancel));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('breeze-mix-save')));
      await _settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('breeze-mix-name')),
        '   ',
      );
      await tester.tap(find.byKey(const ValueKey('breeze-mix-name-save')));
      await _settle(tester);
      expect(getUserCustomPlaylists(), isEmpty);
    });
  });

  testWidgets('narrow cover screen: the buttons wrap', (tester) async {
    await tester.runAsync(() async {
      tester.view.physicalSize = const Size(300, 700) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _App(
          child: OndeaSongMixPage(
            seed: _seed,
            make: (seed) async => SongMix(seed: seed, songs: _mixSongs),
          ),
        ),
      );
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('breeze-mix-save')), findsOneWidget);
    });
  });

  test('the profile keeps songs set aside out of a mix', () async {
    final profile = TasteProfile.empty(lessLiked: {_id('kazu1')});
    final mix = await buildSongMix(
      _seed,
      source: _FakeSource(),
      profile: profile,
    );
    expect(mix.songs.map((s) => s['ytid']), isNot(contains(_id('kazu1'))));
  });
}

/// Frames in real time (Hive writes, the dialog and the messages).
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

/// Overflow reports of the test font are left out for this test.
void _ignoreOverflow() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) return;
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
}
