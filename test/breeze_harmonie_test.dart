// Breeze 2.3 « harmonie »: the one glass song menu (what it offers in each
// context, nothing overflows at 300 dp nor at 1100 dp, a sheet on a phone
// and a popover on a wide screen), the swipes (left removes, right likes,
// read-only lists do neither), the undo that puts a song back at its place,
// the selection bar's short chips, and the shared glass sheet, menu, dialog
// and toast. Made-up songs, no network.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/bibliotheque/song_selection.dart';
import 'package:musify/ongaku/harmonie/glass_dialog.dart';
import 'package:musify/ongaku/harmonie/glass_menu.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/harmonie/glass_toast.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart';
import 'package:musify/ongaku/harmonie/song_swipe.dart';
import 'package:musify/ongaku/harmonie/swipe_remove.dart';
import 'package:musify/ongaku/l10n/harmonie_strings.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';

const _yt = 'dQw4w9WgXcQ';

Map<String, dynamic> _song({
  String id = _yt,
  String title = 'Sakura Night',
  String artist = 'Hikari Ensemble',
  Map<String, dynamic> more = const {},
}) => {'ytid': id, 'title': title, 'artist': artist, 'duration': 200, ...more};

Widget _app(Widget home, {Locale locale = const Locale('fr')}) => MaterialApp(
  theme: getOngakuTheme(getOngakuColorScheme(null, null)),
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void _screen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// Lets a sheet or a popover open, or close.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Finder _menu(String value) => find.byKey(ValueKey('song-menu-$value'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  // The theme and the song menu read settings from Hive.
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_harmonie');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    offlineMode.value = false;
    ondeaLeaveSelection();
  });

  group('song menu: what it offers', () {
    List<String> values(
      Map song, {
      bool offline = false,
      bool downloaded = false,
      OndeaSongMenuContext context = const OndeaSongMenuContext(),
      bool playsOffline = false,
    }) => ondeaSongMenuValues(
      song,
      offline: offline,
      downloaded: downloaded,
      context: context,
      playsOffline: playsOffline,
    );

    test('a YouTube song online: every action of Musify\'s popup', () {
      final got = values(_song());
      expect(
        got,
        containsAll([
          OndeaSongAction.playNext,
          OndeaSongAction.addToQueue,
          OndeaSongAction.like,
          OndeaSongAction.offline,
          OndeaSongAction.addToPlaylist,
          OndeaSongAction.goToArtist,
          OndeaSongAction.goToAlbum,
        ]),
      );
      expect(got, isNot(contains(OndeaSongAction.rename)));
      expect(got, isNot(contains(OndeaSongAction.remove)));
      expect(got, isNot(contains(OndeaSongAction.removeFromRecents)));
    });

    test('favourites: « Renommer »; a playlist: « Retirer » too', () {
      final liked = values(
        _song(),
        context: const OndeaSongMenuContext(canRename: true),
      );
      expect(liked, contains(OndeaSongAction.rename));
      expect(liked, isNot(contains(OndeaSongAction.remove)));

      final playlist = values(
        _song(),
        context: const OndeaSongMenuContext(canRename: true, canRemove: true),
      );
      expect(
        playlist,
        containsAll([OndeaSongAction.rename, OndeaSongAction.remove]),
      );
    });

    test('history: « Retirer de l\'historique »', () {
      final got = values(
        _song(),
        context: const OndeaSongMenuContext(isRecentSong: true),
      );
      expect(got, contains(OndeaSongAction.removeFromRecents));
    });

    test('offline mode: only what works without a connection', () {
      final kept = values(_song(), offline: true, downloaded: true);
      expect(
        kept,
        containsAll([
          OndeaSongAction.playNext,
          OndeaSongAction.addToQueue,
          OndeaSongAction.offline,
        ]),
      );
      for (final online in [
        OndeaSongAction.like,
        OndeaSongAction.addToPlaylist,
        OndeaSongAction.goToArtist,
        OndeaSongAction.goToAlbum,
      ]) {
        expect(kept, isNot(contains(online)), reason: online);
      }
      // Not downloaded: nothing to remove, nothing to download.
      expect(
        values(_song(), offline: true),
        isNot(contains(OndeaSongAction.offline)),
      );
    });

    test('the queue: no « Lire ensuite » nor « À la file »', () {
      final got = values(
        _song(),
        context: const OndeaSongMenuContext(showQueueActions: false),
      );
      expect(got, isNot(contains(OndeaSongAction.playNext)));
      expect(got, isNot(contains(OndeaSongAction.addToQueue)));
      expect(got, contains(OndeaSongAction.like));
    });

    test('a phone file: no download, no album', () {
      final got = values(_song(id: 'local_abc', more: const {'isLocal': true}));
      expect(got, isNot(contains(OndeaSongAction.offline)));
      expect(got, isNot(contains(OndeaSongAction.goToAlbum)));
      expect(
        got,
        containsAll([
          OndeaSongAction.playNext,
          OndeaSongAction.addToQueue,
          OndeaSongAction.like,
          OndeaSongAction.addToPlaylist,
        ]),
      );
      expect(ondeaSongIsLocal(_song(id: 'local_abc')), isTrue);
      expect(ondeaSongIsLocal(_song()), isFalse);
    });

    test('a song of another source (src:): no download, no album', () {
      final got = values(_song(id: 'src:navidrome:42'));
      expect(got, isNot(contains(OndeaSongAction.offline)));
      expect(got, isNot(contains(OndeaSongAction.goToAlbum)));
      expect(got, contains(OndeaSongAction.playNext));
    });

    test('a radio (live): no album, nothing to teach the tastes', () {
      final got = values(_song(more: const {'isLive': true}));
      for (final value in [
        OndeaSongAction.goToAlbum,
        OndeaSongAction.lessLikeThis,
        OndeaSongAction.hideSong,
        OndeaSongAction.hideArtist,
        OndeaSongAction.offlineRadio,
      ]) {
        expect(got, isNot(contains(value)), reason: value);
      }
    });

    test('chips first, in one order; unknown values stay, as rows', () {
      final layout = ondeaSongMenuLayout([
        OndeaSongAction.goToArtist,
        'something_else',
        OndeaSongAction.offline,
        OndeaSongAction.remove,
        OndeaSongAction.playNext,
        OndeaSongAction.like,
      ]);
      expect(layout.chips, [
        OndeaSongAction.playNext,
        OndeaSongAction.like,
        OndeaSongAction.offline,
      ]);
      expect(layout.rows, [
        OndeaSongAction.goToArtist,
        OndeaSongAction.remove,
        'something_else',
      ]);
    });
  });

  group('song menu: on screen', () {
    final all = [
      OndeaSongAction.playNext,
      OndeaSongAction.goToArtist,
      OndeaSongAction.addToQueue,
      OndeaSongAction.like,
      OndeaSongAction.rename,
      OndeaSongAction.remove,
      OndeaSongAction.addToPlaylist,
      OndeaSongAction.removeFromRecents,
      OndeaSongAction.offline,
      OndeaSongAction.createMix,
      OndeaSongAction.lessLikeThis,
      OndeaSongAction.offlineRadio,
      OndeaSongAction.hideSong,
      OndeaSongAction.hideArtist,
      OndeaSongAction.goToAlbum,
    ];
    final longSong = _song(
      title:
          'A very long song title that never ends, live at the Budokan '
          '(2026 remaster, deluxe edition)',
      artist: 'An orchestra with a very long name and its many guests',
    );

    Future<List<String>> open(
      WidgetTester tester,
      Size size, {
      Locale locale = const Locale('fr'),
    }) async {
      _screen(tester, size);
      final picked = <String>[];
      await tester.pumpWidget(
        _app(
          locale: locale,
          Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showOndeaSongMenu(
                    context,
                    longSong,
                    anchor: context,
                    values: all,
                    onSelected: picked.add,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      return picked;
    }

    for (final locale in const [Locale('fr'), Locale('en')]) {
      testWidgets('300 dp, ${locale.languageCode}: a sheet, every action, '
          'nothing overflows', (tester) async {
        final picked = await open(tester, const Size(300, 640), locale: locale);
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomSheet), findsOneWidget);
        for (final value in all) {
          expect(_menu(value), findsOneWidget, reason: value);
        }
        // The panel stays inside the screen.
        final panel = tester.getRect(find.byType(OndeaGlassPanel));
        expect(panel.left, greaterThanOrEqualTo(0));
        expect(panel.right, lessThanOrEqualTo(300));
        expect(panel.bottom, lessThanOrEqualTo(640));

        await tester.tap(_menu(OndeaSongAction.playNext));
        await _settle(tester);
        expect(picked, [OndeaSongAction.playNext]);
        expect(find.byType(OndeaSongMenu), findsNothing);
        // The tint's notifier is let go a second after the menu closed.
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('1100 dp: a popover of bounded width next to the button', (
      tester,
    ) async {
      final picked = await open(tester, const Size(1100, 800));
      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsNothing);
      final panel = tester.getRect(find.byType(OndeaGlassPanel));
      expect(panel.width, lessThanOrEqualTo(400));
      expect(panel.right, lessThanOrEqualTo(1100));
      expect(panel.bottom, lessThanOrEqualTo(800));
      // Next to its button, on the right half of the screen.
      expect(panel.center.dx, greaterThan(550));
      for (final value in all) {
        expect(_menu(value), findsOneWidget, reason: value);
      }

      // A row at the bottom of the menu is reachable and runs.
      await tester.ensureVisible(_menu(OndeaSongAction.hideArtist));
      await tester.pump();
      await tester.tap(_menu(OndeaSongAction.hideArtist));
      await _settle(tester);
      expect(picked, [OndeaSongAction.hideArtist]);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a tap outside closes it and runs nothing', (tester) async {
      final picked = await open(tester, const Size(390, 844));
      expect(find.byType(OndeaSongMenu), findsOneWidget);
      await tester.tapAt(const Offset(195, 20));
      await _settle(tester);
      expect(find.byType(OndeaSongMenu), findsNothing);
      expect(picked, isEmpty);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the row button turns Musify\'s popup entries into the menu', (
      tester,
    ) async {
      _screen(tester, const Size(390, 844));
      final picked = <String>[];
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Center(
              child: OndeaSongMenuButton(
                song: _song(),
                onSelected: picked.add,
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'play_next', child: Text('old next')),
                  PopupMenuItem(value: 'like', child: Text('old like')),
                  PopupMenuItem(value: 'remove', child: Text('old remove')),
                  PopupMenuItem(value: 'house_rule', child: Text('Maison')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(OndeaSongMenuButton));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      // Musify's own rows are not shown: Breeze's chips and rows are.
      expect(find.text('old next'), findsNothing);
      expect(_menu('play_next'), findsOneWidget);
      expect(_menu('like'), findsOneWidget);
      expect(_menu('remove'), findsOneWidget);
      // A value Breeze does not know keeps its own label.
      expect(find.text('Maison'), findsOneWidget);
      // Breeze adds « Voir l'album » to a YouTube song.
      expect(_menu(OndeaSongAction.goToAlbum), findsOneWidget);

      await tester.tap(_menu('house_rule'));
      await _settle(tester);
      expect(picked, ['house_rule']);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a phone file gets no download chip from the row button', (
      tester,
    ) async {
      _screen(tester, const Size(390, 844));
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Center(
              child: OndeaSongMenuButton(
                song: _song(id: 'local_abc', more: const {'isLocal': true}),
                onSelected: (_) {},
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'play_next', child: Text('a')),
                  PopupMenuItem(value: 'offline', child: Text('b')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(OndeaSongMenuButton));
      await _settle(tester);
      expect(_menu('play_next'), findsOneWidget);
      expect(_menu('offline'), findsNothing);
      expect(_menu(OndeaSongAction.goToAlbum), findsNothing);
      await tester.tapAt(const Offset(195, 20));
      await _settle(tester);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('chips', () {
    test('even rows: 6 chips make 3 + 3, 5 make 3 + 2, 4 make 2 + 2', () {
      expect(OndeaChipGrid.columnsFor(6, 360), 3);
      expect(OndeaChipGrid.columnsFor(5, 360), 3);
      expect(OndeaChipGrid.columnsFor(4, 360), 2);
      expect(OndeaChipGrid.columnsFor(3, 360), 3);
      // A narrow cover screen: fewer columns rather than cut labels.
      expect(OndeaChipGrid.columnsFor(6, 200), lessThanOrEqualTo(2));
    });

    testWidgets('a long label shrinks instead of being cut', (tester) async {
      _screen(tester, const Size(300, 400));
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 72,
                child: OndeaActionChip(
                  icon: Icons.download_rounded,
                  label: 'Supprimer le téléchargement',
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final chip = tester.getRect(find.byType(OndeaActionChip));
      final label = tester.getRect(find.text('Supprimer le téléchargement'));
      expect(label.left, greaterThanOrEqualTo(chip.left));
      expect(label.right, lessThanOrEqualTo(chip.right));
    });
  });

  group('swipe', () {
    late List<String> calls;
    late bool leaves;

    Future<void> pump(
      WidgetTester tester, {
      bool removable = true,
      bool likable = true,
    }) async {
      _screen(tester, const Size(400, 800));
      calls = [];
      leaves = true;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ListView(
              children: [
                OndeaSongSwipe(
                  identity: 'a',
                  onLike: likable ? () async => calls.add('like') : null,
                  onRemove: removable
                      ? () {
                          calls.add('remove');
                          return leaves;
                        }
                      : null,
                  child: const SizedBox(
                    height: 64,
                    child: ListTile(title: Text('Alpha')),
                  ),
                ),
                const SizedBox(height: 64, child: Text('Bravo')),
              ],
            ),
          ),
        ),
      );
    }

    Future<void> drag(WidgetTester tester, double dx) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Alpha')),
      );
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(dx / 10, 0));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await gesture.up();
      await tester.pump();
    }

    testWidgets('to the left past the threshold: removes, the row closes', (
      tester,
    ) async {
      await pump(tester);
      await drag(tester, -400 * (ondeaSwipeThreshold + 0.1));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(calls, ['remove']);
      // The row gave its room back: the next one moved up.
      expect(tester.getTopLeft(find.text('Bravo')).dy, lessThan(10));
      // A list that never drops the row gets it back after a moment.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(tester.getTopLeft(find.text('Bravo')).dy, 64);
    });

    testWidgets('the icon and the tinted background show under the row', (
      tester,
    ) async {
      await pump(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Alpha')),
      );
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();
      expect(find.byType(OndeaSwipeBackground), findsOneWidget);
      expect(find.byIcon(Icons.remove_circle_outline_rounded), findsOneWidget);
      // Let go before the threshold: nothing is removed.
      await gesture.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(calls, isEmpty);
      expect(tester.getTopLeft(find.text('Alpha')).dx, greaterThanOrEqualTo(0));
    });

    testWidgets('the list refuses: the row comes back', (tester) async {
      await pump(tester);
      leaves = false;
      await drag(tester, -400 * (ondeaSwipeThreshold + 0.1));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(calls, ['remove']);
      expect(tester.getTopLeft(find.text('Bravo')).dy, 64);
      expect(find.text('Alpha'), findsOneWidget);
    });

    testWidgets('to the right: likes, never removes', (tester) async {
      await pump(tester);
      await drag(tester, 400 * (ondeaSwipeThreshold + 0.1));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(calls, ['like']);
      expect(tester.getTopLeft(find.text('Bravo')).dy, 64);
    });

    testWidgets('a read-only list: the left swipe does nothing', (
      tester,
    ) async {
      await pump(tester, removable: false);
      await drag(tester, -300);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(calls, isEmpty);
      expect(find.byType(OndeaSwipeBackground), findsNothing);
      expect(tester.getTopLeft(find.text('Bravo')).dy, 64);
    });

    testWidgets('an up-and-down drag scrolls the list, not the row', (
      tester,
    ) async {
      await pump(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Alpha')),
      );
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(-3, 30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(calls, isEmpty);
    });
  });

  group('undo puts the song back at its place', () {
    final a = _song(id: 'aaaaaaaaaaa', title: 'A');
    final b = _song(id: 'bbbbbbbbbbb', title: 'B');
    final c = _song(id: 'ccccccccccc', title: 'C');

    test('which list a page is', () {
      expect(OndeaSongListKind.ofUserSongsPage('liked'), OndeaListKind.liked);
      expect(
        OndeaSongListKind.ofUserSongsPage('offline'),
        OndeaListKind.downloads,
      );
      expect(
        OndeaSongListKind.ofUserSongsPage('recents'),
        OndeaListKind.history,
      );
      expect(OndeaSongListKind.ofUserSongsPage('anything'), isNull);
    });

    List<String> ids(List list) => [
      for (final song in list) (song as Map)['ytid'] as String,
    ];

    test(
      'a favourite: gone at once, « Annuler » puts it back in between',
      () async {
        userLikedSongsList.value = [a, b, c];
        final undo = ondeaUnlikeWithUndo(b);
        expect(undo, isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(ids(userLikedSongsList.value), ['aaaaaaaaaaa', 'ccccccccccc']);

        undo!();
        expect(ids(userLikedSongsList.value), [
          'aaaaaaaaaaa',
          'bbbbbbbbbbb',
          'ccccccccccc',
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        // Saved too: the song is still a favourite after a restart.
        expect(ids(Hive.box('user').get('likedSongs') as List), [
          'aaaaaaaaaaa',
          'bbbbbbbbbbb',
          'ccccccccccc',
        ]);
        // A second « Annuler » adds nothing; a song that is not a favourite
        // has nothing to undo.
        undo();
        expect(userLikedSongsList.value, hasLength(3));
        expect(ondeaUnlikeWithUndo(_song(id: 'zzzzzzzzzzz')), isNull);
        userLikedSongsList.value = [];
      },
    );

    test('the history: « Annuler » puts the song back at its place', () async {
      userRecentlyPlayed.value = [a, b, c];
      final undo = ondeaRemoveFromHistoryWithUndo(a);
      expect(undo, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ids(userRecentlyPlayed.value), ['bbbbbbbbbbb', 'ccccccccccc']);
      undo!();
      expect(ids(userRecentlyPlayed.value), [
        'aaaaaaaaaaa',
        'bbbbbbbbbbb',
        'ccccccccccc',
      ]);
      expect(ondeaRemoveFromHistoryWithUndo(_song(id: 'zzzzzzzzzzz')), isNull);
      userRecentlyPlayed.value = [];
    });

    testWidgets('a download: off the list at once, deleted after the window', (
      tester,
    ) async {
      final deleted = <String>[];
      userOfflineSongs.value = [a, b, c];
      final undo = ondeaRemoveDownloadWithUndo(
        b,
        delete: (id) async {
          deleted.add(id);
          return true;
        },
      );
      expect(undo, isNotNull);
      expect(userOfflineSongs.value, [a, c]);
      await tester.pump(const Duration(seconds: 4));
      expect(deleted, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(deleted, ['bbbbbbbbbbb']);
    });

    testWidgets('a download: « Annuler » in time keeps the file and the '
        'place', (tester) async {
      final deleted = <String>[];
      userOfflineSongs.value = [a, b, c];
      final undo = ondeaRemoveDownloadWithUndo(
        b,
        delete: (id) async {
          deleted.add(id);
          return true;
        },
      )!;
      await tester.pump(const Duration(seconds: 2));
      undo();
      expect(userOfflineSongs.value, [a, b, c]);
      await tester.pump(const Duration(seconds: 10));
      expect(deleted, isEmpty);
      // A second call changes nothing.
      undo();
      expect(userOfflineSongs.value, [a, b, c]);
    });

    test('a download: not on the list, nothing to undo', () {
      userOfflineSongs.value = [a];
      expect(ondeaRemoveDownloadWithUndo(b), isNull);
      expect(userOfflineSongs.value, [a]);
    });
  });

  group('selection bar', () {
    testWidgets('300 dp: short chips, nothing overflows, the bars step aside', (
      tester,
    ) async {
      _screen(tester, const Size(300, 640));
      final songs = <Map>[
        _song(id: 'aaaaaaaaaaa', title: 'Alpha'),
        _song(id: 'bbbbbbbbbbb', title: 'Bravo'),
      ];
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: OndeaSongSelectionScope(
              songs: () => songs,
              actions: _QuietActions(),
              removal: OndeaSelectionRemoval(
                kind: OndeaRemovalKind.playlist,
                onRemove: (_) {},
              ),
              child: ListView(
                children: [
                  for (final song in songs)
                    OndeaSelectableSong(
                      song: song,
                      child: ListTile(title: Text(song['title'] as String)),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(ondeaSelecting.value, isFalse);
      await tester.longPress(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The shell hides the dock and the mini player on this signal.
      expect(ondeaSelecting.value, isTrue);

      final strings = HarmonieStrings.forLanguage('fr');
      expect(find.text(strings.selected(1)), findsOneWidget);
      expect(find.text(strings.selectAll), findsOneWidget);
      // Compact chips with short labels, inside the screen.
      final chips = find.byType(OndeaActionChip);
      expect(chips, findsAtLeastNWidgets(4));
      for (final element in chips.evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(300));
        expect(rect.bottom, lessThanOrEqualTo(640));
      }
      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Playlist'), findsOneWidget);
      expect(find.text('Retirer'), findsOneWidget);

      await tester.tap(find.text(strings.selectAll));
      await tester.pumpAndSettle();
      expect(find.text(strings.selected(2)), findsOneWidget);

      ondeaLeaveSelection();
      await tester.pumpAndSettle();
      expect(ondeaSelecting.value, isFalse);
      expect(find.byType(OndeaActionChip), findsNothing);
    });
  });

  group('shared glass surfaces', () {
    testWidgets('a sheet floats on glass, bounded on a wide screen', (
      tester,
    ) async {
      _screen(tester, const Size(1100, 800));
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showOndeaModalSheet<void>(
                  context: context,
                  builder: (_) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 4; i++)
                          ListTile(title: Text('Choice $i')),
                      ],
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(find.byType(OndeaGlassPanel));
      expect(panel.width, lessThanOrEqualTo(560));
      expect((panel.center.dx - 550).abs(), lessThan(1));
      expect(panel.bottom, lessThan(800));
      expect(find.byType(OndeaSheetHandle), findsOneWidget);
      expect(find.text('Choice 3'), findsOneWidget);
    });

    testWidgets('a sheet with a pulled list (the time machine\'s) lays out', (
      tester,
    ) async {
      _screen(tester, const Size(390, 844));
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showOndeaModalSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => DraggableScrollableSheet(
                    expand: false,
                    initialChildSize: 0.72,
                    maxChildSize: 0.92,
                    minChildSize: 0.45,
                    builder: (context, controller) => ListView.builder(
                      controller: controller,
                      itemCount: 40,
                      itemBuilder: (_, i) => ListTile(title: Text('Song $i')),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Song 0'), findsOneWidget);
      final panel = tester.getRect(find.byType(OndeaGlassPanel));
      expect(panel.height, greaterThan(300));
      expect(panel.bottom, lessThan(844));
    });

    testWidgets('Settings\' picker: glass sheet, the chosen row marked', (
      tester,
    ) async {
      _screen(tester, const Size(300, 640));
      var picked = '';
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCustomBottomSheet(
                  context,
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BottomSheetBar('Basse', () => picked = 'low', false),
                      BottomSheetBar(
                        'Une qualité au nom vraiment très long pour un '
                        'écran étroit',
                        () => picked = 'long',
                        true,
                        icon: Icons.speaker_rounded,
                      ),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(isCustomBottomSheetOpen, isTrue);
      expect(find.byType(OndeaGlassPanel), findsOneWidget);
      await tester.tap(find.text('Basse'));
      expect(picked, 'low');
      closeCurrentBottomSheet();
      await _settle(tester);
      expect(isCustomBottomSheetOpen, isFalse);
      expect(find.byType(OndeaGlassPanel), findsNothing);
    });

    testWidgets('a page menu: Material\'s entries on a glass popover', (
      tester,
    ) async {
      _screen(tester, const Size(300, 640));
      final picked = <Object>[];
      await tester.pumpWidget(
        _app(
          Scaffold(
            appBar: AppBar(
              actions: [
                OndeaGlassMenuButton<Object>(
                  onSelected: picked.add,
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'files',
                      child: Text(
                        'Ajouter des fichiers de musique du '
                        'téléphone à la bibliothèque',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'folder',
                      child: ListTile(
                        leading: Icon(Icons.folder_rounded),
                        title: Text('Ajouter un dossier'),
                      ),
                    ),
                    const PopupMenuDivider(),
                    const CheckedPopupMenuItem(
                      value: 1,
                      checked: true,
                      child: Text('Titre'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byType(OndeaGlassMenuButton<Object>));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(OndeaGlassPanel), findsOneWidget);
      final panel = tester.getRect(find.byType(OndeaGlassPanel));
      expect(panel.left, greaterThanOrEqualTo(0));
      expect(panel.right, lessThanOrEqualTo(300));

      await tester.tap(find.text('Ajouter un dossier'));
      await _settle(tester);
      expect(picked, ['folder']);
      expect(find.byType(OndeaGlassPanel), findsNothing);

      // A tap outside picks nothing.
      await tester.tap(find.byType(OndeaGlassMenuButton<Object>));
      await _settle(tester);
      await tester.tapAt(const Offset(20, 600));
      await _settle(tester);
      expect(picked, ['folder']);
    });

    testWidgets('a dialog is a pane of glass; its buttons still answer', (
      tester,
    ) async {
      _screen(tester, const Size(300, 640));
      bool? answer;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  answer = await showOndeaDialog<bool>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: const Text('Retirer ce titre des favoris ?'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Annuler'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Retirer'),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(OndeaDialogGlass), findsOneWidget);
      // The card itself is clear: the glass is painted behind it.
      final card = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(card.color, Colors.transparent);
      await tester.tap(find.text('Retirer'));
      await _settle(tester);
      expect(answer, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a toast is a pane of glass, « Annuler » runs the undo', (
      tester,
    ) async {
      _screen(tester, const Size(300, 640));
      var undone = 0;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ondeaRemovedToast(context, () => undone++),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(OndeaToastBody), findsOneWidget);
      expect(find.text('Retiré'), findsOneWidget);
      // Written like the app's other buttons, not in capitals.
      expect(find.text('Annuler'), findsOneWidget);
      final toast = tester.getRect(find.byType(OndeaToastBody));
      expect(toast.left, greaterThanOrEqualTo(0));
      expect(toast.right, lessThanOrEqualTo(300));

      await tester.tap(find.text('Annuler'));
      await _settle(tester);
      expect(undone, 1);
      expect(find.byType(OndeaToastBody), findsNothing);
    });

    testWidgets('a toast leaves by itself; a new one replaces it', (
      tester,
    ) async {
      _screen(tester, const Size(390, 844));
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showToast(context, 'Premier'),
                    child: const Text('one'),
                  ),
                  TextButton(
                    onPressed: () => showToast(context, 'Second'),
                    child: const Text('two'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('one'));
      await _settle(tester);
      expect(find.text('Premier'), findsOneWidget);
      await tester.tap(find.text('two'));
      await _settle(tester);
      expect(find.text('Premier'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await _settle(tester);
      expect(find.text('Second'), findsNothing);
    });

    test('button words in capitals are written like the others', () {
      expect(ondeaButtonCase('ANNULER'), 'Annuler');
      expect(ondeaButtonCase('Annuler'), 'Annuler');
      expect(ondeaButtonCase('OK'), 'Ok');
      expect(ondeaButtonCase('X'), 'X');
      expect(ondeaButtonCase('123'), '123');
    });
  });

  group('wording', () {
    test('one short word next to « Lecture », singular for one song', () {
      final fr = HarmonieStrings.forLanguage('fr');
      final en = HarmonieStrings.forLanguage('en');
      expect(fr.shuffle, 'Aléatoire');
      expect(fr.songCount(1), '1 titre');
      expect(fr.songCount(12), '12 titres');
      expect(en.songCount(1), '1 song');
      expect(en.songCount(2), '2 songs');
      // An unknown language falls back to English.
      expect(HarmonieStrings.forLanguage('xx').shuffle, en.shuffle);
    });
  });
}

/// The selection bar's actions, without a player.
class _QuietActions extends OndeaSongActions {
  @override
  bool get offline => false;

  @override
  Future<void> playNext(List<Map> songs) async {}

  @override
  Future<void> addToQueue(List<Map> songs) async {}

  @override
  void addToPlaylist(BuildContext context, List<Map> songs) {}

  @override
  bool isDownloaded(Map song) => false;

  @override
  Future<bool> download(Map song) async => true;

  @override
  Future<bool> removeDownload(Map song) async => true;

  @override
  void toast(BuildContext context, String text) {}
}
