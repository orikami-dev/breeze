// Breeze 3.3: the rows of Accueil shared by the TV and the car
// (lib/ongaku/home/big_screen_home.dart): which ones, in which order, under
// which titles, and what « Personnaliser l'accueil » does to them.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/home/big_screen_home.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('big_screen_home');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  const standard = HomeLayout.standard;

  group('rows', () {
    test('the standard Accueil: where to start first, then the phone\'s '
        'order, without the phone\'s own pages', () {
      expect(bigScreenHome(standard), [
        HomeSection.mixes,
        HomeSection.resume,
        HomeSection.moods,
        HomeSection.discoveries,
        HomeSection.releases,
        HomeSection.because,
        HomeSection.recent,
        HomeSection.podcasts,
      ]);
    });

    test('a car with a queue starts with Reprendre', () {
      expect(bigScreenHome(standard, resumeFirst: true).take(2), [
        HomeSection.resume,
        HomeSection.mixes,
      ]);
    });

    test('hidden sections are left out; the mixes stay when both of the '
        'first two are hidden', () {
      var layout = standard.toggled(HomeSection.mixes);
      expect(bigScreenHome(layout).first, HomeSection.resume);
      expect(bigScreenHome(layout), isNot(contains(HomeSection.mixes)));
      layout = layout.toggled(HomeSection.resume);
      expect(bigScreenHome(layout).take(2), [
        HomeSection.mixes,
        HomeSection.moods,
      ]);
    });

    test('offline: only what can play', () {
      final layout = standard.toggled(HomeSection.radios);
      expect(bigScreenHome(layout, offline: true), [
        HomeSection.mixes,
        HomeSection.resume,
        HomeSection.recent,
        HomeSection.podcasts,
      ]);
    });

    test('every row has a title, in French and in English', () {
      for (final code in ['fr', 'en']) {
        final titles = {
          for (final section in bigScreenSections)
            bigScreenTitle(section, code),
        };
        expect(titles, hasLength(bigScreenSections.length));
        expect(titles.every((t) => t.trim().isNotEmpty), isTrue);
      }
      expect(bigScreenTitle(HomeSection.moods, 'fr'), 'Humeurs et moments');
    });
  });

  group('moved with a remote', () {
    test('one place at a time, over the phone\'s own sections', () {
      // Replay (phone only) sits between recent and podcasts.
      final up = bigScreenMoved(standard, HomeSection.podcasts, -1);
      expect(bigScreenOrder(up).last, HomeSection.radios);
      final again = bigScreenMoved(up, HomeSection.podcasts, -1);
      final order = bigScreenOrder(again);
      expect(
        order.indexOf(HomeSection.podcasts),
        order.indexOf(HomeSection.recent) - 1,
      );
      expect(again.order.toSet(), HomeSection.values.toSet());
      expect(again.order, hasLength(HomeSection.values.length));
    });

    test('down then up comes back to the same order', () {
      for (final section in bigScreenOrder(standard)) {
        final down = bigScreenMoved(standard, section, 1);
        if (identical(down, standard)) continue;
        expect(
          bigScreenOrder(bigScreenMoved(down, section, -1)),
          bigScreenOrder(standard),
          reason: section.name,
        );
      }
    });

    test('the first two stay at the top, the ends do not move', () {
      expect(bigScreenMoved(standard, HomeSection.mixes, 1), same(standard));
      expect(bigScreenMoved(standard, HomeSection.moods, -1), same(standard));
      expect(bigScreenMoved(standard, HomeSection.podcasts, 1), same(standard));
    });

    test('a hidden section keeps its place in the list', () {
      final layout = standard.toggled(HomeSection.because);
      expect(bigScreenOrder(layout), bigScreenOrder(standard));
    });
  });

  test('« Vos playlists » has those Reprendre does not show', () {
    addTearDown(() => userCustomPlaylists.value = []);
    userLikedSongsList.value = [];
    userCustomPlaylists.value = [
      for (var i = 0; i < 9; i++)
        {
          'ytid': 'customId-$i',
          'title': 'Playlist $i',
          'source': 'user-created',
          'list': <Map>[
            {'ytid': 'songsong00$i', 'title': 't', 'artist': 'a'},
          ],
        },
    ];
    final resume = bigScreenResume();
    final shown = {
      for (final shortcut in resume)
        if (shortcut.kind == ResumeKind.playlist) shortcut.id,
    };
    final rest = bigScreenPlaylists(resume).map(bigScreenPlaylistId).toSet();
    expect(shown, isNotEmpty);
    expect(shown.intersection(rest), isEmpty);
    expect(shown.union(rest), hasLength(9));
  });

  test('every mood and genre of the TV has its tile in the car', () {
    final art = Directory('android/app/src/main/res/drawable');
    for (final genre in ondeaGenres) {
      expect(
        File('${art.path}/breeze_auto_genre_${genre.key}.xml').existsSync(),
        isTrue,
        reason: genre.key,
      );
    }
    for (final mood in ondeaMoods) {
      expect(
        File('${art.path}/breeze_auto_mood_${mood.key}.xml').existsSync(),
        isTrue,
        reason: mood.key,
      );
    }
  });
}
