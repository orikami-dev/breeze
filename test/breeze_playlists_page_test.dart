// Breeze 2.3 playlists: the store (smart playlists and folder places kept
// in the user box, reloaded, deleted playlists and folders forgotten), the
// Library's playlists list with a folder (folders first, smart playlist
// with its badge, references counted and moved), the folder page, the
// « + » menu, the smart playlist editor (templates, live count, save) and
// page, and the phrase page with a fake maker. No network.

import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/bibliotheque/folder_page.dart';
import 'package:musify/ongaku/bibliotheque/library_filters.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart';
import 'package:musify/ongaku/bibliotheque/playlists_page.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/l10n/playlists_strings.dart';
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/phrase_page.dart';
import 'package:musify/ongaku/playlists/phrase_parser.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/playlists/smart_editor_page.dart';
import 'package:musify/ongaku/playlists/smart_playlist_page.dart';
import 'package:musify/ongaku/playlists/smart_rules.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

final strings = PlaylistsStrings.forLanguage('fr');
final biblio = BibliothequeStrings.forLanguage('fr');

String _id(String key) => key.padRight(11, '0').substring(0, 11);

Map<String, dynamic> _song(String key, String artist, [String? title]) => {
  'ytid': _id(key),
  'title': title ?? 'Song $key',
  'artist': artist,
  'duration': 200,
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

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_playlists');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    _mockPlatform(directory.path);
    audioHandler = MusifyAudioHandler();
    startBreezePlaylists();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    offlineMode.value = false;
    await Hive.box('user').clear();
    userCustomPlaylists.value = [];
    userPlaylistFolders.value = [];
    userLikedPlaylists.value = [];
    userPlaylists.value = [];
    userLikedSongsList.value = [];
    userRecentlyPlayed.value = [];
    reloadBreezePlaylists();
    ondeaCollectionLayout.value = OndeaCollectionLayout.list;
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(child: child));
    await _settle(tester);
  }

  group('store', () {
    test('smart playlists and folder places are kept and reloaded', () async {
      saveSmartPlaylist(
        const SmartPlaylist(
          id: 's1',
          name: 'Oubliés',
          rules: [SmartRule(SmartField.liked)],
        ),
      );
      moveItemToFolder('smart:s1', 'f1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final box = Hive.box('user');
      expect(box.get(smartPlaylistsKey), isA<List>());
      expect(box.get(folderItemsKey), {
        'f1': ['smart:s1'],
      });

      smartPlaylists.value = [];
      folderItems.value = {};
      reloadBreezePlaylists();
      expect(smartPlaylistById('smart:s1')?.name, 'Oubliés');
      expect(folderItems.value['f1'], ['smart:s1']);

      saveSmartPlaylist(smartPlaylistById('s1')!.copyWith(name: 'Renommée'));
      expect(smartPlaylists.value, hasLength(1));
      expect(smartPlaylists.value.single.name, 'Renommée');
    });

    test('deleting a smart playlist forgets its folder place', () {
      saveSmartPlaylist(const SmartPlaylist(id: 's2', name: 'X'));
      moveItemToFolder('smart:s2', 'f1');
      deleteSmartPlaylist('s2');
      expect(smartPlaylistById('s2'), isNull);
      expect(folderItems.value, isEmpty);
    });

    test('a deleted folder sends its references back to the root', () {
      userPlaylistFolders.value = [
        {'id': 'f1', 'name': 'A', 'playlists': <Map>[]},
      ];
      saveSmartPlaylist(const SmartPlaylist(id: 's3', name: 'X'));
      moveItemToFolder('smart:s3', 'f1');
      expect(smartItemsAtRoot(), isEmpty);
      expect(folderPlaylistCount(userPlaylistFolders.value.first), 1);
      userPlaylistFolders.value = [];
      expect(smartItemsAtRoot().map((i) => i['title']), ['X']);
      pruneFolderItemsNow();
      expect(folderItems.value, isEmpty);
    });

    test('unliked playlists leave their folder', () {
      userPlaylistFolders.value = [
        {'id': 'f1', 'name': 'A', 'playlists': <Map>[]},
      ];
      userLikedPlaylists.value = [
        {'ytid': 'PLfollow', 'title': 'Suivie'},
      ];
      expect(isFolderReferenceItem(userLikedPlaylists.value.first), isTrue);
      moveItemToFolder('PLfollow', 'f1');
      expect(extraItemsInFolder('f1').map((i) => i['title']), ['Suivie']);
      userLikedPlaylists.value = [];
      expect(extraItemsInFolder('f1'), isEmpty);
    });

    test('own playlists and albums are not references', () {
      expect(
        isFolderReferenceItem({'ytid': 'c', 'source': 'user-created'}),
        isFalse,
      );
      userLikedPlaylists.value = [
        {'ytid': 'MPRE1', 'title': 'Album', 'isAlbum': true},
      ];
      expect(isFolderReferenceItem(userLikedPlaylists.value.first), isFalse);
    });

    test('the pool follows the library', () {
      userLikedSongsList.value = [_song('a', 'Nami')];
      reloadBreezePlaylists();
      final playlist = smartTemplate(
        SmartTemplate.neverPlayed,
        id: 't',
        name: 'T',
      );
      expect(smartPlaylistSongs(playlist).map((s) => s.id), [_id('a')]);
      userRecentlyPlayed.value = [
        {..._song('a', 'Nami'), 'listeningCount': 2},
      ];
      reloadBreezePlaylists();
      expect(smartPlaylistSongs(playlist), isEmpty);
    });
  });

  testWidgets('playlists list: folders first, smart playlist, references', (
    tester,
  ) async {
    await tester.runAsync(() async {
      userPlaylistFolders.value = [
        {
          'id': 'f1',
          'name': 'Soirées',
          'playlists': [
            {
              'ytid': 'customId-1',
              'title': 'Été',
              'source': 'user-created',
              'list': <Map>[],
            },
          ],
        },
      ];
      userCustomPlaylists.value = [
        {
          'ytid': 'customId-2',
          'title': 'Route',
          'source': 'user-created',
          'list': [_song('r', 'Nami')],
        },
      ];
      userLikedPlaylists.value = [
        {'ytid': 'PLfollow', 'title': 'Suivie'},
      ];
      saveSmartPlaylist(
        const SmartPlaylist(
          id: 'sm',
          name: 'Ma sélection',
          rules: [SmartRule(SmartField.liked)],
        ),
      );
      await show(tester, const OndeaPlaylistsPage());

      expect(find.text('Soirées'), findsOneWidget);
      expect(find.text(biblio.playlistCount(1)), findsOneWidget);
      expect(find.text('Route'), findsOneWidget);
      expect(find.text('Ma sélection'), findsOneWidget);
      expect(find.text(strings.smartPlaylist), findsOneWidget);
      expect(find.byType(SmartPlaylistArtwork), findsOneWidget);
      expect(find.text('Suivie'), findsOneWidget);
      // Folders come first.
      expect(
        tester.getTopLeft(find.text('Soirées')).dy,
        lessThan(tester.getTopLeft(find.text('Route')).dy),
      );

      // Into the folder: gone from the root, counted in the folder.
      moveItemToFolder('smart:sm', 'f1');
      moveItemToFolder('PLfollow', 'f1');
      await _settle(tester);
      expect(find.text('Ma sélection'), findsNothing);
      expect(find.text('Suivie'), findsNothing);
      expect(find.text(biblio.playlistCount(3)), findsOneWidget);

      // The ⋯ menu offers « Déplacer vers… » for the own playlist.
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('Route'),
            matching: find.byType(InkWell),
          ),
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
      );
      await _settle(tester);
      expect(find.text(strings.moveTo), findsOneWidget);
    });
  });

  testWidgets('grid layout: smart tile and folder mosaic, narrow screen', (
    tester,
  ) async {
    await tester.runAsync(() async {
      ondeaCollectionLayout.value = OndeaCollectionLayout.grid;
      userPlaylistFolders.value = [
        {'id': 'f1', 'name': 'Soirées', 'playlists': <Map>[]},
      ];
      userLikedSongsList.value = [_song('a', 'Nami')];
      saveSmartPlaylist(
        const SmartPlaylist(
          id: 'g1',
          name: 'Grille',
          rules: [SmartRule(SmartField.liked)],
        ),
      );
      // The folded phone's cover screen.
      tester.view.physicalSize = const Size(300, 700) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const _App(child: OndeaPlaylistsPage()));
      await _settle(tester);
      expect(find.text('Grille'), findsOneWidget);
      expect(find.byType(SmartPlaylistArtwork), findsOneWidget);
      expect(find.text('Soirées'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('folder page shows its playlists and references', (tester) async {
    await tester.runAsync(() async {
      userPlaylistFolders.value = [
        {
          'id': 'f1',
          'name': 'Soirées',
          'playlists': [
            {
              'ytid': 'customId-1',
              'title': 'Été',
              'source': 'user-created',
              'list': <Map>[],
            },
          ],
        },
      ];
      saveSmartPlaylist(const SmartPlaylist(id: 'sm', name: 'Intello'));
      moveItemToFolder('smart:sm', 'f1');
      await show(
        tester,
        const OndeaFolderPage(folderId: 'f1', folderName: 'Soirées'),
      );
      expect(find.text('Été'), findsOneWidget);
      expect(find.text('Intello'), findsOneWidget);
      expect(find.text(biblio.playlistCount(2)), findsWidgets);

      // « Retirer du dossier » from the smart playlist's menu.
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('Intello'),
            matching: find.byType(InkWell),
          ),
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
      );
      await _settle(tester);
      expect(find.text(strings.editRules), findsOneWidget);
      expect(find.text(strings.freeze), findsOneWidget);
      await tester.tap(find.text(biblio.removeFromFolder));
      await _settle(tester);
      expect(find.text('Intello'), findsNothing);
      expect(folderItems.value, isEmpty);
    });
  });

  testWidgets('« + » offers the five ways to start', (tester) async {
    await tester.runAsync(() async {
      await show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOndeaAddMenu(context),
              child: const Text('+'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('+'));
      await _settle(tester);
      expect(find.text(strings.emptyPlaylist), findsOneWidget);
      expect(find.byKey(const ValueKey('breeze-add-import')), findsOneWidget);
      expect(find.text(strings.smartPlaylist), findsOneWidget);
      expect(find.text(strings.fromPhrase), findsOneWidget);
      expect(find.text(biblio.newFolder), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('breeze-add-smart')));
      await _settle(tester);
      expect(find.byType(OndeaSmartEditorPage), findsOneWidget);
    });
  });

  testWidgets('editor: templates, live count, rules, save', (tester) async {
    await tester.runAsync(() async {
      final now = DateTime.now();
      final pool = [
        LibrarySong(song: _song('a', 'Nami'), id: _id('a'), liked: true),
        LibrarySong(
          song: _song('b', 'Kazu'),
          id: _id('b'),
          liked: true,
          plays: 10,
          lastPlayed: now.subtract(const Duration(days: 200)),
        ),
        LibrarySong(
          song: _song('c', 'Rio'),
          id: _id('c'),
          plays: 4,
          lastPlayed: now,
        ),
      ];
      SmartPlaylist? saved;
      await show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                saved = await Navigator.of(context).push(
                  MaterialPageRoute<SmartPlaylist>(
                    builder: (_) => OndeaSmartEditorPage(pool: pool),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);

      // A new playlist starts with « Aimé : Oui ».
      expect(find.text(strings.songCount(2)), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('breeze-smart-template-mostPlayed')),
      );
      await _settle(tester);
      expect(find.text(strings.songCount(2)), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('breeze-smart-template-forgotten')),
      );
      await _settle(tester);
      expect(find.text(strings.songCount(2)), findsOneWidget);
      expect(find.text(strings.field(SmartField.notPlayedFor)), findsOneWidget);

      // Remove « Pas écouté depuis »: every liked song.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('breeze-smart-rule-1')),
          matching: find.byIcon(Icons.remove_circle_outline_rounded),
        ),
      );
      await _settle(tester);
      expect(find.text(strings.songCount(2)), findsOneWidget);

      // Flip « Aimé » to « Non »: only the song not liked.
      await tester.tap(find.text(strings.yes));
      await _settle(tester);
      expect(find.text(strings.songCount(1)), findsOneWidget);

      // Add « Jamais écouté »: nothing left.
      await tester.tap(find.byKey(const ValueKey('breeze-smart-add-rule')));
      await _settle(tester);
      // Breeze 2.3: the glass sheet floats above the system bar, the last
      // options are reached by scrolling.
      await tester.ensureVisible(
        find.text(strings.field(SmartField.neverPlayed)).last,
      );
      await _settle(tester);
      await tester.tap(find.text(strings.field(SmartField.neverPlayed)).last);
      await _settle(tester);
      expect(find.text(strings.songCount(0)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('breeze-smart-save')));
      await _settle(tester);
      expect(saved, isNotNull);
      expect(saved!.name, strings.template(SmartTemplate.forgotten));
      expect(saved!.rules.map((r) => r.field), [
        SmartField.liked,
        SmartField.neverPlayed,
      ]);
      expect(smartPlaylistById(saved!.id), isNotNull);
    });
  });

  testWidgets('smart playlist page: songs and actions', (tester) async {
    await tester.runAsync(() async {
      userLikedSongsList.value = [
        _song('a', 'Nami', 'Lumière'),
        _song('b', 'Kazu', 'Nuit'),
      ];
      reloadBreezePlaylists();
      saveSmartPlaylist(
        const SmartPlaylist(
          id: 'pg',
          name: 'Mes aimés',
          rules: [SmartRule(SmartField.liked)],
          order: SmartOrder.title,
        ),
      );
      await show(tester, const OndeaSmartPlaylistPage(id: 'pg'));
      expect(find.text('Mes aimés'), findsOneWidget);
      expect(
        find.text('${strings.smartPlaylist} · ${strings.songCount(2)}'),
        findsOneWidget,
      );
      expect(find.text('Lumière'), findsOneWidget);
      expect(find.byKey(const ValueKey('breeze-smart-edit')), findsOneWidget);
      expect(find.byKey(const ValueKey('breeze-smart-freeze')), findsOneWidget);

      // « Figer »: an ordinary playlist with the songs now.
      await tester.tap(find.byKey(const ValueKey('breeze-smart-freeze')));
      await _settle(tester);
      final frozen = getUserCustomPlaylists().single;
      expect(frozen['title'], strings.frozenName('Mes aimés'));
      expect((frozen['list'] as List).length, 2);
      expect(tester.takeException(), isNull);

      // The library changes: the page follows.
      userLikedSongsList.value = [_song('a', 'Nami', 'Lumière')];
      await _settle(tester);
      expect(
        find.text('${strings.smartPlaylist} · ${strings.songCount(1)}'),
        findsOneWidget,
      );
    });
  });

  testWidgets('phrase page: understood, list, remove, regenerate', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final asked = <(PhraseRequest, Set<String>)>[];
      Future<List<Map<String, dynamic>>> make(
        PhraseRequest request, {
        Random? random,
        Set<String> avoid = const {},
      }) async {
        asked.add((request, avoid));
        final base = avoid.isEmpty ? 'a' : 'z';
        return [for (var i = 0; i < 3; i++) _song('$base$i', 'Artist $i')];
      }

      await show(tester, OndeaPhrasePlaylistPage(make: make));
      expect(find.text(strings.examples.first), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('breeze-phrase-field')),
        'rock des années 80 pour courir, 1 heure',
      );
      await tester.tap(find.byKey(const ValueKey('breeze-phrase-make')));
      await _settle(tester);

      expect(asked.single.$1.genres, ['rock']);
      expect(find.text('rock'), findsOneWidget);
      expect(find.text('courir'), findsOneWidget);
      expect(find.text(strings.decade(1980)), findsOneWidget);
      expect(find.text('Song a0'), findsOneWidget);
      expect(find.text(strings.songCount(3), findRichText: true), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('breeze-phrase-song-${_id('a1')}')),
          matching: find.byIcon(Icons.remove_circle_outline_rounded),
        ),
      );
      await _settle(tester);
      expect(find.text('Song a1'), findsNothing);
      expect(find.text('Song a0'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('breeze-phrase-again')));
      await _settle(tester);
      expect(asked.last.$2, {_id('a0'), _id('a2')});
      expect(find.text('Song z0'), findsOneWidget);

      // Saved as an ordinary playlist.
      await tester.tap(find.byKey(const ValueKey('breeze-phrase-save')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('breeze-phrase-name-save')));
      await _settle(tester);
      final saved = getUserCustomPlaylists().single;
      expect(saved['title'], 'rock des années 80 pour courir, 1 heure');
      expect((saved['list'] as List).length, 3);
    });
  });

  testWidgets('phrase page offline: a connection is needed', (tester) async {
    await tester.runAsync(() async {
      var calls = 0;
      await show(
        tester,
        OndeaPhrasePlaylistPage(
          initialPhrase: 'rock',
          make: (r, {random, avoid = const {}}) async {
            calls++;
            return const [];
          },
        ),
      );
      offlineMode.value = true;
      await tester.tap(find.byKey(const ValueKey('breeze-phrase-make')));
      await _settle(tester);
      expect(calls, 0);
      expect(find.text(strings.needsConnection), findsOneWidget);
    });
  });
}

/// Frames in real time (Hive writes, sheets and messages).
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
