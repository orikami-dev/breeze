// The fakes are set one field per line, as each test reads.
// ignore_for_file: cascade_invocations

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/models/radio_model.dart';
import 'package:musify/ongaku/android/auto_ids.dart';
import 'package:musify/ongaku/android/auto_radios.dart';
import 'package:musify/ongaku/android/auto_sources.dart';
import 'package:musify/ongaku/android/car_art.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/l10n/auto_strings.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/routines/voice_best_result.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/services/ongaku_auto_browser.dart';
import 'package:musify/services/audio_service_android_auto.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';

/// Breeze 3.0.1: the car's tree is the phone's (Accueil, Explorer,
/// Bibliothèque, Radios), and each bug of the audit has its test here
/// (stale rows, `src:` songs, missing covers, English or raw messages,
/// spinners, queue rows, profile switch).
///
/// `BREEZE_AUTO_TREE=/path/tree.md flutter test test/ongaku_auto_browser_test.dart`
/// also writes the tree of a sample library as text.

const _groupTitle = 'android.media.browse.CONTENT_STYLE_GROUP_TITLE';
const _single = 'android.media.browse.CONTENT_STYLE_SINGLE_ITEM_HINT';
final _fr = AutoStrings.forLanguage('fr');

void main() {
  late Directory directory;
  late _Host host;
  late OngakuAutoBrowser browser;
  late List<RadioStation> playedRadios;
  late List<bool> shuffles;
  late List<String> errors;
  late _Sources src;
  late DateTime now;
  final profile = ValueNotifier<Object?>('a');
  final extra = ValueNotifier<int>(0);

  late List<String> timings;

  OngakuAutoBrowser make({Duration timeout = const Duration(seconds: 8)}) =>
      OngakuAutoBrowser(
        host,
        playRadio: (station) async {
          playedRadios.add(station);
          return true;
        },
        setShuffle: (enabled) async => shuffles.add(enabled),
        sources: src.build(),
        onPlaybackError: errors.add,
        clock: () => now,
        networkTimeout: timeout,
        timingLog: timings.add,
      );

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ongaku_auto_test');
    Hive.init(directory.path);
    for (final box in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(box);
    }
    languageSetting = const Locale('fr');
    autoProfileListenable = () => profile;
    autoExtraListenables = () => [extra];
  });

  setUp(() {
    // No network in tests: what needs it is faked ([_Sources]).
    offlineMode.value = true;
    host = _Host();
    playedRadios = [];
    shuffles = [];
    errors = [];
    timings = [];
    src = _Sources();
    now = DateTime(2026, 12, 16, 8);
    browser = make();
    userLikedSongsList.value = [];
    userOfflineSongs.value = [];
    userCustomPlaylists.value = [];
    userLikedPlaylists.value = [];
    userLikedRadioStations.value = [];
    userRecentlyPlayed.value = [];
    localSongs.value = [];
    radioStationsProvider = null;
    OndeaHomeLayout.layout.value = HomeLayout.standard;
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  group('tabs, like the phone', () {
    test('Accueil, Explorer, Bibliothèque, Radios', () async {
      final tabs = await browser.children(AudioService.browsableRootId);
      expect(tabs.map((t) => t.id), [
        'ongaku_home',
        'bz_explore',
        'ongaku_library',
        'ongaku_radios',
      ]);
      expect(tabs.map((t) => t.title), [
        'Accueil',
        'Explorer',
        'Bibliothèque',
        'Radios',
      ]);
      expect(tabs.length, lessThanOrEqualTo(OngakuAutoBrowser.maxTabs));
      // Android Auto only makes tabs of browsable root children.
      expect(tabs.every((t) => t.playable == false), isTrue);
      expect(tabs.map((t) => t.artUri?.pathSegments.last), [
        'ic_breeze_auto_home',
        'ic_breeze_auto_explore',
        'ic_breeze_auto_library',
        'ic_breeze_auto_radio',
      ]);
      for (final tab in tabs) {
        expect(tab.artUri?.scheme, 'android.resource');
        expect(tab.artUri?.host, androidApplicationId);
      }
    });

    test('Bibliothèque: the phone rows, as tinted icons', () async {
      final library = await browser.children('ongaku_library');
      expect(library.map((i) => i.title), [
        'Playlists',
        'Artistes',
        'Albums',
        'Titres',
        'Titres favoris',
        'Téléchargés',
        'Écoutés récemment',
      ]);
      for (final row in library) {
        expect(
          row.extras?[_single],
          AndroidContentStyle.categoryListItemHintValue,
        );
        expect(row.artUri?.pathSegments.last, startsWith('ic_breeze_auto_'));
      }
      // Fichiers locaux, Podcasts and Serveurs when there are any.
      localSongs.value = [_local('l1', 'Local One')];
      src.shows = [
        (
          feedUrl: 'https://f.example/feed',
          title: 'Show',
          image: null,
          count: 3,
        ),
      ];
      src.servers = [(id: 'nav', name: 'Navidrome')];
      final more = await browser.children('ongaku_library');
      expect(
        more.map((i) => i.id),
        containsAllInOrder(['ongaku_local', 'bz_podcasts', 'bz_servers']),
      );
    });

    test('Explorer: the mood and genre tiles in their colours', () async {
      final tiles = await browser.children('bz_explore');
      expect(tiles, hasLength(ondeaMoods.length + ondeaGenres.length));
      expect(tiles.first.title, 'Énergie');
      expect(tiles.first.extras?[_groupTitle], 'Humeurs et moments');
      expect(tiles.last.extras?[_groupTitle], 'Genres');
      expect(
        tiles.first.artUri?.pathSegments.last,
        'breeze_auto_mood_${ondeaMoods.first.key}',
      );
      expect(tiles.every((t) => t.extras?[_single] == 2), isTrue);
    });

    test('every picture of the tree is a drawable of the app', () async {
      _sampleLibrary(host, src);
      offlineMode.value = false;
      final tree = await _walk(browser);
      final names = {
        for (final item in tree.map((e) => e.item))
          if (item.artUri?.scheme == 'android.resource')
            item.artUri!.pathSegments.last,
      };
      expect(names, isNotEmpty);
      for (final name in names) {
        expect(
          File('android/app/src/main/res/drawable/$name.xml').existsSync(),
          isTrue,
          reason: name,
        );
      }
      // Never blank: every row has a picture the car can load.
      for (final entry in tree) {
        final art = entry.item.artUri;
        if (entry.item.id.endsWith(':__empty__')) continue;
        expect(art, isNotNull, reason: entry.item.id);
        expect(['android.resource', 'content'], contains(art!.scheme));
      }
      final out = Platform.environment['BREEZE_AUTO_TREE'];
      if (out != null && out.isNotEmpty) {
        File(out).writeAsStringSync(_dump(tree));
      }
    });
  });

  group('Accueil', () {
    test('the phone sections in order, no greeting', () async {
      _sampleLibrary(host, src);
      offlineMode.value = false;
      final home = await browser.children('ongaku_home');
      final groups = <String>[];
      for (final item in home) {
        final group = item.extras?[_groupTitle]?.toString();
        if (group != null && (groups.isEmpty || groups.last != group)) {
          groups.add(group);
        }
      }
      // Breeze 3.3: the TV's rows, titles and order (big_screen_home.dart).
      expect(groups, [
        'Reprendre',
        'Mixes pour vous',
        'Humeurs et moments',
        'Pour vous',
        'Nouveautés de vos artistes',
        'Écouté récemment',
        'Nouveaux épisodes',
      ]);
      expect(
        home.map((i) => i.title),
        containsAll(['Mix du jour', 'À suivre']),
      );
      expect(home.any((i) => i.title.contains('Bonjour')), isFalse);
    });

    test('follows « Personnaliser l\'accueil »', () async {
      _sampleLibrary(host, src);
      OndeaHomeLayout.layout.value = HomeLayout(
        [
          HomeSection.recent,
          ...HomeSection.values.where((s) => s != HomeSection.recent),
        ],
        {HomeSection.podcasts},
      );
      final home = await browser.children('ongaku_home');
      // Breeze 3.0.2: À suivre and the mixes stay first in the car, then
      // the user's order.
      expect(_groups(home).take(3), [
        'Reprendre',
        'Mixes pour vous',
        'Écouté récemment',
      ]);
      expect(
        home.any((i) => i.extras?[_groupTitle] == 'Nouveaux épisodes'),
        isFalse,
      );
    });

    test('Reprendre has the phone shortcuts, Vos playlists the rest', () async {
      _sampleLibrary(host, src);
      userCustomPlaylists.value = [
        for (var i = 1; i <= 7; i++)
          {
            'ytid': 'p$i',
            'title': 'Playlist $i',
            'source': 'user-created',
            'list': [_song('s$i', 'Song $i')],
          },
      ];
      userLikedPlaylists.value = [];
      final home = await browser.children('ongaku_home');
      List<String> of(String group) => [
        for (final item in home)
          if (item.extras?[_groupTitle] == group) item.title,
      ];
      expect(of('Reprendre'), [
        'À suivre',
        'Titres favoris',
        'Playlist 7',
        'Playlist 6',
        'Playlist 5',
        'Playlist 4',
        'Playlist 3',
        'Radio hors ligne',
      ]);
      expect(of('Vos playlists'), ['Playlist 1', 'Playlist 2']);
      // A row of the car never comes twice in one list.
      expect({for (final item in home) item.id}, hasLength(home.length));
      final playlist = home.firstWhere((i) => i.title == 'Playlist 6');
      final songs = await browser.children(playlist.id);
      expect(songs.map((i) => i.title), ['Song 6']);
    });

    test('a hidden section is hidden, the mixes stay when both first ones '
        'are', () async {
      _sampleLibrary(host, src);
      offlineMode.value = false;
      OndeaHomeLayout.layout.value = HomeLayout(HomeSection.values, {
        for (final section in HomeSection.values)
          if (section != HomeSection.moods) section,
      });
      expect(_groups(await browser.children('ongaku_home')), [
        'Mixes pour vous',
        'Humeurs et moments',
        'Vos playlists',
      ]);
    });

    test(
      "Home's feed: numbered mixes, discoveries and « Parce que »",
      () async {
        _sampleLibrary(host, src);
        offlineMode.value = false;
        src.feed = _feed();
        final home = await browser.children('ongaku_home');
        expect(_groups(home), [
          'Reprendre',
          'Mixes pour vous',
          'Humeurs et moments',
          'Découvertes de la semaine',
          'Nouveautés de vos artistes',
          'Parce que vous avez écouté Graine',
          'Écouté récemment',
          'Nouveaux épisodes',
        ]);
        // Six songs of each; the tap plays the whole list from that one.
        final found = [
          for (final item in home)
            if (item.extras?[_groupTitle] == 'Découvertes de la semaine') item,
        ];
        expect(found.map((i) => i.title), [
          for (var i = 1; i <= 6; i++) 'Découverte $i',
        ]);
        await browser.playFromMediaId(found[1].id);
        expect(host.played, hasLength(8));
        expect(host.playedIndex, 1);
        final mix = home.firstWhere((i) => i.id == 'bz_playall:bz_hmix:mix-1');
        expect(mix.playable, isTrue);
        await browser.playFromMediaId(mix.id);
        expect(host.played?.map((s) => s['ytid']), ['h1', 'h2']);
        // Offline, the lists of the network leave.
        offlineMode.value = true;
        expect(_groups(await browser.children('ongaku_home')), [
          'Reprendre',
          'Mixes pour vous',
          'Écouté récemment',
          'Nouveaux épisodes',
        ]);
      },
    );

    test('a newer feed is asked for behind, once per 30 min', () async {
      offlineMode.value = false;
      final made = Completer<void>();
      src.refreshFeed = () => made.future;
      final before = await browser.children('ongaku_home');
      expect(before.any((i) => i.title == 'Découverte 1'), isFalse);
      await browser.children('ongaku_home');
      expect(src.feedRefreshes, 1);
      src.feed = _feed();
      made.complete();
      await pumpEventQueue();
      final after = await browser.children('ongaku_home');
      expect(after.any((i) => i.title == 'Découverte 1'), isTrue);
      expect(src.feedRefreshes, 1);
      now = now.add(const Duration(minutes: 31));
      await browser.children('ongaku_home');
      expect(src.feedRefreshes, 2);
    });

    test('Mix du jour plays the kept mix', () async {
      userLikedSongsList.value = [_song('a', 'Aoi')];
      src.keptMix = [_song('m1', 'Mix One'), _song('m2', 'Mix Two')];
      final home = await browser.children('ongaku_home');
      final mix = home.firstWhere((i) => i.title == 'Mix du jour');
      expect(mix.playable, isTrue);
      expect(mix.artUri?.pathSegments.last, 'breeze_auto_tile_mix');
      expect(await browser.playFromMediaId(mix.id), isTrue);
      expect(host.played?.map((s) => s['ytid']), ['m1', 'm2']);
    });

    test('Radio hors ligne when downloads can play', () async {
      src.offlineReady = true;
      final home = await browser.children('ongaku_home');
      final radio = home.firstWhere((i) => i.title == 'Radio hors ligne');
      await browser.playFromMediaId(radio.id);
      expect(src.offlineStarts, 1);
    });

    test('the library shuffle plays a song and turns shuffle on', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora'), _song('b', 'Bao')];
      final home = await browser.children('ongaku_home');
      final shuffle = home.firstWhere((i) => i.title == 'Lecture aléatoire');
      await browser.playFromMediaId(shuffle.id);
      expect(host.played, hasLength(2));
      expect(shuffles, [true]);
    });

    test('Pour vous plays the suggestion tapped, then the others', () async {
      offlineMode.value = false;
      src.recommendations = () async => [
        _song('r1', 'One'),
        _song('r2', 'Two'),
      ];
      final home = await browser.children('ongaku_home');
      final forYou = home.where((i) => i.extras?[_groupTitle] == 'Pour vous');
      expect(forYou.map((i) => i.title), ['One', 'Two']);
      await browser.playFromMediaId(forYou.last.id);
      expect(host.played?.map((s) => s['ytid']), ['r1', 'r2']);
      expect(host.playedIndex, 1);
    });

    // Bug: Accueil waited up to 12 s for suggestions with a spinner.
    test('a slow network does not hold Accueil', () async {
      offlineMode.value = false;
      browser = make(timeout: const Duration(milliseconds: 50));
      src.recommendations = () => Completer<List>().future;
      userLikedSongsList.value = [_song('a', 'Aoi')];
      final watch = Stopwatch()..start();
      final home = await browser.children('ongaku_home');
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(home.map((i) => i.title), contains('Titres favoris'));
    });

    test('suggestions loaded once stay, and refresh after 30 min', () async {
      offlineMode.value = false;
      var calls = 0;
      final later = Completer<List>();
      src.recommendations = () {
        calls++;
        return calls == 1
            ? Future.value([_song('r1', 'Reco 1')])
            : later.future;
      };
      await browser.children('ongaku_home');
      await browser.children('ongaku_home');
      expect(calls, 1);
      now = now.add(const Duration(minutes: 31));
      final shown = await browser.children('ongaku_home');
      // Shown at once from what was loaded, loaded again behind.
      expect(calls, 2);
      expect(shown.map((i) => i.title), contains('Reco 1'));
      later.complete([_song('r2', 'Reco 2')]);
      await pumpEventQueue();
      final fresh = await browser.children('ongaku_home');
      expect(fresh.map((i) => i.title), contains('Reco 2'));
    });
  });

  // Breeze 3.0.2: « un slide sur le lecteur sur le homescreen affiche les
  // radios » — the dashboard's suggestions.
  group('dashboard suggestions', () {
    test('the queue first when something is queued', () async {
      _sampleLibrary(host, src);
      final home = await browser.children('ongaku_home');
      expect(home.first.title, 'À suivre');
      final picked = await _dashboard(browser);
      expect(picked.map((i) => i.title), ['En cours', 'Ensuite']);
    });

    test('else the mixes, never the radios', () async {
      _sampleLibrary(host, src);
      host.queue.clear();
      userLikedRadioStations.value = [radioStationsDB[3].id];
      OndeaHomeLayout.layout.value = HomeLayout([
        HomeSection.radios,
        ...HomeSection.values.where((s) => s != HomeSection.radios),
      ], const {});
      final home = await browser.children('ongaku_home');
      expect(home.first.title, 'Mix du jour');
      final picked = await _dashboard(browser);
      expect(picked.map((i) => i.title), ['Mix du jour', 'Lecture aléatoire']);
      expect(picked.any((i) => i.id.startsWith('ongaku_radio:')), isFalse);
    });

    test('Accueil never waits for the network', () async {
      _sampleLibrary(host, src);
      offlineMode.value = false;
      browser = make(); // 8 s for the network, as in the car
      final later = Completer<List>();
      src.recommendations = () => later.future;
      final watch = Stopwatch()..start();
      final home = await browser.children('ongaku_home');
      expect(watch.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(home.first.title, 'À suivre');
      // « Pour vous » comes when it is there, and Accueil is redrawn.
      later.complete([_song('r9', 'Plus tard')]);
      await pumpEventQueue();
      final again = await browser.children('ongaku_home');
      expect(again.map((i) => i.title), contains('Plus tard'));
    });

    test('suggested root: the queue from the song playing, then mixes, '
        'favourites and playlists, all playable', () async {
      _sampleLibrary(host, src);
      host.queue.add(_song('q3', 'Après'));
      browser = OngakuAutoBrowser(
        host,
        sources: src.build(),
        onPlaybackError: errors.add,
        clock: () => now,
        queueIndex: () => 1,
      );
      final items = await browser.children(AudioService.suggestedRootId);
      expect(items.map((i) => i.title), [
        'Ensuite',
        'Après',
        'Mix du jour',
        'Lecture aléatoire',
        'Titres favoris',
        'Road Trip',
        'Discovery',
      ]);
      expect(items.every((i) => i.playable ?? false), isTrue);
      expect(items.length, lessThanOrEqualTo(10));
      for (final item in items) {
        expect(item.artUri?.scheme, anyOf('content', 'android.resource'));
      }
      // A queue row jumps in the queue.
      await browser.playFromMediaId(items.first.id);
      expect(host.skippedTo, 1);
    });

    test('suggested root without a queue: mixes and playlists', () async {
      _sampleLibrary(host, src);
      host.queue.clear();
      final items = await browser.children(AudioService.suggestedRootId);
      expect(items.first.title, 'Mix du jour');
      expect(items.any((i) => i.id.startsWith('ongaku_radio:')), isFalse);
    });

    test('a suggested playlist plays from its first song', () async {
      _sampleLibrary(host, src);
      final items = await browser.children(AudioService.suggestedRootId);
      final trip = items.firstWhere((i) => i.title == 'Road Trip');
      expect(await browser.playFromMediaId(trip.id), isTrue);
      expect(host.played?.map((s) => s['ytid']), ['x', 'y']);
      expect(host.playedIndex, 0);
      final liked = items.firstWhere((i) => i.title == 'Titres favoris');
      expect(await browser.playFromMediaId(liked.id), isTrue);
      expect(host.played?.map((s) => s['ytid']), ['a', 'b', 'e']);
    });

    test('recent root: the last song, resumable', () async {
      host.resumable = _song('b', 'Bao');
      final items = await browser.children(AudioService.recentRootId);
      expect(items, hasLength(1));
      expect(items.single.title, 'Bao');
      expect(items.single.playable, isTrue);
    });
  });

  group('song rows (bugs of the audit)', () {
    // Bug: rows were positions (`ongaku_all:3`): a list that changed
    // between browsing and the tap played another song.
    test('a row plays its song even when the list changed', () async {
      userLikedSongsList.value = [_song('a', 'Aoi'), _song('b', 'Bao')];
      final rows = await browser.children('liked_songs');
      final bao = rows.firstWhere((r) => r.title == 'Bao');
      userLikedSongsList.value = [
        _song('new', 'Nouveau'),
        _song('a', 'Aoi'),
        _song('b', 'Bao'),
      ];
      await browser.playFromMediaId(bao.id);
      expect(host.played?[host.playedIndex!]['ytid'], 'b');
    });

    test('a song gone from the list since still plays', () async {
      userLikedSongsList.value = [_song('a', 'Aoi'), _song('b', 'Bao')];
      final rows = await browser.children('liked_songs');
      userLikedSongsList.value = [_song('a', 'Aoi')];
      final bao = rows.firstWhere((r) => r.title == 'Bao');
      expect(await browser.playFromMediaId(bao.id), isTrue);
      expect(host.played?[host.playedIndex!]['ytid'], 'b');
    });

    // Bug: upstream split ids at the last colon: a server or podcast song
    // (`src:<source>:<id>`) in favourites played nothing.
    test('a server song in favourites plays', () async {
      userLikedSongsList.value = [
        _song('src:subsonic:nav:42', 'Serveur'),
        _song('a', 'Aoi'),
      ];
      final rows = await browser.children('liked_songs');
      final row = rows.firstWhere((r) => r.title == 'Serveur');
      expect(await browser.playFromMediaId(row.id), isTrue);
      expect(host.played?[host.playedIndex!]['ytid'], 'src:subsonic:nav:42');
      expect(errors, isEmpty);
    });

    test('row ids hold any list and any song', () {
      final id = autoSongId('playlist:youtube:PL:x', 'src:jam:1:2');
      expect(parseAutoSongId(id), (
        container: 'playlist:youtube:PL:x',
        token: 'src:jam:1:2',
      ));
      expect(parseAutoSongId('ongaku_all:3'), isNull);
      expect(parseAutoSongId('bz:99:short'), isNull);
    });

    test('the queue: a row jumps to it, no new queue', () async {
      host.queue.addAll([_song('q1', 'Un'), _song('q2', 'Deux')]);
      final rows = await browser.children('current_queue');
      await browser.playFromMediaId(rows.last.id);
      expect(host.skippedTo, 1);
      expect(host.played, isNull);
    });

    test('Écoutés récemment plays from the song tapped', () async {
      userRecentlyPlayed.value = [_song('c', 'Ciel'), _song('d', 'Dune')];
      final rows = await browser.children('recently_played');
      await browser.playFromMediaId(rows.last.id);
      expect(host.played?.map((s) => s['ytid']), ['c', 'd']);
      expect(host.playedIndex, 1);
    });

    test('old ids of 2.x still play (the system resumption)', () async {
      userLikedSongsList.value = [_song('a', 'Aoi')];
      expect(await browser.playFromMediaId('song:liked_songs:a'), isTrue);
      expect(host.played?.single['ytid'], 'a');
    });

    test('an id the browser does not know says so in French', () async {
      expect(await browser.playFromMediaId('bz:5:nopeXsong'), isFalse);
      expect(errors, ['Connexion requise']);
      offlineMode.value = false;
      await browser.playFromMediaId('what');
      expect(errors.last, 'Lecture impossible pour le moment');
    });

    test('explicit and downloaded songs carry the car badges', () async {
      userOfflineSongs.value = [
        {..._song('d', 'Down'), 'audioPath': '/x/d.m4a'},
      ];
      userLikedSongsList.value = [
        {..._song('e', 'Explicit'), 'explicit': true},
        _song('d', 'Down'),
      ];
      final rows = await browser.children('liked_songs');
      final explicit = rows.firstWhere((r) => r.title == 'Explicit');
      final down = rows.firstWhere((r) => r.title == 'Down');
      expect(explicit.extras?['android.media.IS_EXPLICIT'], 1);
      expect(down.extras?['android.media.extra.DOWNLOAD_STATUS'], 2);
    });
  });

  group('covers (bug: blank items)', () {
    test('a song without a picture gets the placeholder', () async {
      userLikedSongsList.value = [
        {..._song('a', 'Aoi'), 'highResImage': null, 'lowResImage': null},
      ];
      final rows = await browser.children('liked_songs');
      expect(rows.single.artUri?.pathSegments.last, 'breeze_auto_cover_song');
    });

    test('a playlist without image gets the playlist placeholder', () async {
      userCustomPlaylists.value = [
        {
          'ytid': 'p1',
          'title': 'Road Trip',
          'source': 'user-created',
          'list': [_song('x', 'Xylo')],
        },
      ];
      final rows = await browser.children('playlists');
      expect(
        rows.single.artUri?.pathSegments.last,
        'breeze_auto_cover_playlist',
      );
    });

    test('a station without image gets the radio placeholder', () async {
      radioStationsProvider = () async => [
        const RadioStation(
          id: 'w1',
          name: 'World',
          image: '',
          streamUrl: 'https://example.com/s',
        ),
      ];
      final rows = await browser.children('ongaku_radios');
      expect(rows.first.artUri?.pathSegments.last, 'breeze_auto_cover_radio');
    });

    test('online covers go through the content provider', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora')];
      final rows = await browser.children('liked_songs');
      final art = rows.single.artUri!;
      expect(art.scheme, 'content');
      expect(art.host, '$androidApplicationId.ongaku.art');
      expect(_decoded(art), 'https://example.com/a.jpg');
    });

    // Breeze 3.1: timing lines with the kind of list only (addition 7).
    test('the car requests are timed in the journal, no titles', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora'), _song('b', 'Bao')];
      final rows = await browser.children('liked_songs');
      await browser.search('Aoi Sora');
      await browser.playFromMediaId(rows.last.id);
      await browser.children('ongaku_artist:X'); // an artist's name stays out
      expect(timings, hasLength(4));
      expect(
        timings[0],
        matches(r'^Car timing: children liked rows=3 ms=\d+( slow)?$'),
      );
      expect(timings[1], startsWith('Car timing: search search rows='));
      expect(timings[2], startsWith('Car timing: play song:liked rows=1 '));
      expect(timings[3], startsWith('Car timing: children artist rows='));
      for (final line in timings) {
        expect(line, isNot(contains('Aoi')));
        expect(line, isNot(contains('Bao')));
        expect(line, isNot(contains(':X')));
      }
    });

    // Breeze 3.1: the library is merged once per change of it.
    test('Titres follow a change of the library, never a stale copy', () async {
      userLikedSongsList.value = [_song('b', 'Bao')];
      final first = await browser.children('ongaku_all');
      expect(
        first.where(
          (r) => r.playable == true && !r.id.startsWith('ongaku_shuffle:'),
        ),
        hasLength(1),
      );
      // Asked again with nothing changed: the same songs.
      final again = await browser.children('ongaku_all');
      expect(again.map((r) => r.id), first.map((r) => r.id));
      // A new favourite (a new list, as the app does): seen at once.
      userLikedSongsList.value = [_song('a', 'Aoi'), _song('b', 'Bao')];
      final after = await browser.children('ongaku_all');
      expect(
        after
            .where(
              (r) => r.playable == true && !r.id.startsWith('ongaku_shuffle:'),
            )
            .map((r) => r.title),
        ['Aoi', 'Bao'],
      );
      // A download too.
      userOfflineSongs.value = [_song('c', 'Ciel')];
      expect(
        (await browser.children('ongaku_all')).where(
          (r) => r.playable == true && !r.id.startsWith('ongaku_shuffle:'),
        ),
        hasLength(3),
      );
      // Playing the list (which may shuffle what it is given) leaves the
      // kept library as it is.
      final shuffle = (await browser.children('ongaku_all')).first;
      await browser.playFromMediaId(shuffle.id);
      host.played?.clear();
      expect(
        (await browser.children('ongaku_all'))
            .where(
              (r) => r.playable == true && !r.id.startsWith('ongaku_shuffle:'),
            )
            .map((r) => r.title),
        ['Aoi', 'Bao', 'Ciel'],
      );
    });

    test('a scroll through pages writes one line, not one per page', () async {
      userLikedSongsList.value = [
        for (var i = 0; i < 250; i++) _song('s$i', 'Titre $i'),
      ];
      final pages = await browser.children('liked_songs');
      for (final page in pages.where((p) => p.id.startsWith('ongaku_page:'))) {
        await browser.children(page.id);
      }
      expect(
        timings.where((l) => l.contains('children page:liked')),
        hasLength(1),
      );
    });

    // Breeze 3.1: rows carry a small cover (about 300 px), the picture and
    // the extra the car's lists read (decision 7).
    test('rows of lists, search and queue get a small cover', () async {
      userLikedSongsList.value = [
        _song('a', 'Aoi Sora'),
        {
          ..._song('yt', 'Clip'),
          'highResImage':
              'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
        },
      ];
      host.queue.addAll([_song('q1', 'Un')]);
      final liked = await browser.children('liked_songs');
      final queue = await browser.children('current_queue');
      final found = await browser.search('Aoi');
      final songs = [
        for (final row in [...liked, ...queue, ...found])
          if (row.playable == true && !row.id.startsWith('ongaku_shuffle:'))
            row,
      ];
      expect(songs, hasLength(4));
      for (final row in songs) {
        final car = row.extras?['breezeCarArt'] as String?;
        expect(car, isNotNull, reason: row.id);
        for (final art in [row.artUri!, Uri.parse(car!)]) {
          expect(art.scheme, 'content', reason: row.id);
          final small =
              art.queryParameters['s'] == '300' ||
              _decoded(art).contains('/mqdefault.');
          expect(small, isTrue, reason: '${row.id}: $art');
        }
      }
      expect(_decoded(songs.first.artUri!), 'https://example.com/a.jpg');
      expect(
        _decoded(songs[1].artUri!),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
      );
    });

    test('a local song keeps its own cover, small', () async {
      final rows = [
        carArtUri(Uri.file('/data/user/0/app/art/a.jpg'), thumb: 300)!,
        carArtUri(Uri.parse('/data/user/0/app/art/a.jpg'), thumb: 300)!,
        carArtUri(
          Uri.parse('http://127.0.0.1:41397/art/nav/al-1'),
          thumb: 300,
        )!,
      ];
      expect(rows.map(_decoded), [
        '/data/user/0/app/art/a.jpg',
        '/data/user/0/app/art/a.jpg',
        'http://127.0.0.1:41397/art/nav/al-1',
      ]);
      expect(rows.map((u) => u.queryParameters['s']), ['300', '300', '300']);
      final drawable = Uri.parse(
        'android.resource://$androidApplicationId/drawable/x',
      );
      expect(carArtUri(drawable, thumb: 300), drawable);
    });

    // Bug: server covers come from the app's loopback proxy (http): they
    // were turned to https and never loaded.
    test('server covers keep the loopback http address', () {
      final art = carArtUri(Uri.parse('http://127.0.0.1:41397/art/nav/al-1'));
      expect(_decoded(art!), 'http://127.0.0.1:41397/art/nav/al-1');
      final other = carArtUri(Uri.parse('http://img.example/c.jpg'));
      expect(_decoded(other!), 'https://img.example/c.jpg');
      expect(carArtUri(Uri.parse('null')), isNull);
      expect(carArtUri(Uri.parse('https:///nohost')), isNull);
    });

    // Bug: the queue in the car showed no covers (the session had only
    // https addresses).
    test('a song carries its car cover for the queue', () {
      final extra = breezeCarArtExtra(Uri.parse('https://example.com/a.jpg'));
      expect(Uri.parse(extra[breezeCarArtKey]!).scheme, 'content');
      expect(breezeCarArtExtra(Uri.parse('null')), isEmpty);
    });
  });

  group('messages (bug: English, empty or endless lists)', () {
    test('empty lists say so in French', () async {
      Future<String> only(String id) async =>
          (await browser.children(id)).single.title;
      expect(await only('liked_songs'), 'Aucun titre favori');
      expect(await only('offline_songs'), 'Aucun téléchargement');
      expect(await only('recently_played'), 'Aucune écoute récente');
      expect(await only('playlists'), 'Aucune playlist');
      expect(await only('current_queue'), _fr.empty);
      userCustomPlaylists.value = [
        {'ytid': 'p1', 'title': 'Vide', 'source': 'user-created', 'list': []},
      ];
      expect(await only('playlist:user-created:p1'), 'Playlist vide');
    });

    test('a message opens on itself and never plays', () async {
      final message = (await browser.children('liked_songs')).single;
      expect(message.playable, isFalse);
      final again = await browser.children(message.id);
      expect(again.single.title, message.title);
    });

    test('Explorer offline asks for a connection', () async {
      final rows = await browser.children('bz_mood:${ondeaMoods.first.key}');
      expect(rows.single.title, 'Connexion requise');
    });

    test('a failing catalogue says it briefly, no raw error', () async {
      offlineMode.value = false;
      src.playlistsFor = (_) async => throw const SocketException('boom');
      final rows = await browser.children('bz_genre:${ondeaGenres.first.key}');
      expect(rows.single.title, 'Chargement impossible. Réessayez plus tard.');
    });

    test('a slow catalogue stops waiting', () async {
      offlineMode.value = false;
      browser = make(timeout: const Duration(milliseconds: 50));
      src.playlistsFor = (_) => Completer<List<Map>>().future;
      final rows = await browser.children('bz_mood:${ondeaMoods.first.key}');
      expect(rows.single.title, 'Chargement impossible. Réessayez plus tard.');
    });

    test('no English strings of upstream anywhere', () async {
      _sampleLibrary(host, src);
      final tree = await _walk(browser);
      final english = RegExp(
        r'Nothing in the queue|This playlist is empty|^Playlist$|Liked|'
        r'Downloads|Recently|Shuffle|Songs$|Library',
      );
      for (final entry in tree) {
        expect(
          english.hasMatch(entry.item.title),
          isFalse,
          reason: entry.item.title,
        );
      }
    });
  });

  group('Explorer, Sorties, podcasts, servers', () {
    test('a mood opens playlists that play', () async {
      offlineMode.value = false;
      src.playlistsFor = (_) async => [
        {'id': 'PL1', 'title': 'Énergie mix', 'image': null},
      ];
      src.playlistSongs = {
        'PL1': [_song('x', 'Xylo'), _song('y', 'Yume')],
      };
      final playlists = await browser.children(
        'bz_mood:${ondeaMoods.first.key}',
      );
      expect(playlists.single.id, 'bz_pl:PL1');
      final songs = await browser.children('bz_pl:PL1');
      expect(songs.first.title, 'Lecture aléatoire');
      await browser.playFromMediaId(songs.last.id);
      expect(host.played?.map((s) => s['ytid']), ['x', 'y']);
      expect(host.playedIndex, 1);
      // Kept for the drive: offline later, it still opens.
      offlineMode.value = true;
      expect(await browser.children('bz_pl:PL1'), hasLength(3));
    });

    test(
      'Musique libre: the catalogues switched on, then their tracks',
      () async {
        offlineMode.value = false;
        final none = await browser.children('bz_explore');
        expect(none.any((t) => t.title == 'Musique libre'), isFalse);
        src.free = [
          (id: 'audius', name: 'Audius'),
          (id: 'jamendo', name: 'Jamendo'),
        ];
        src.freeTracks = {
          'audius': [
            _song('src:audius:1', 'Un'),
            _song('src:audius:2', 'Deux'),
          ],
        };
        final tiles = await browser.children('bz_explore');
        expect(tiles.first.title, 'Musique libre');
        expect(tiles.first.displaySubtitle, 'Audius · Jamendo');
        expect(
          tiles.first.artUri?.pathSegments.last,
          'breeze_auto_tile_free_music',
        );
        final catalogues = await browser.children(tiles.first.id);
        expect(catalogues.map((c) => c.title), ['Audius', 'Jamendo']);
        final songs = await browser.children(catalogues.first.id);
        await browser.playFromMediaId(songs.last.id);
        expect(host.played?[host.playedIndex!]['ytid'], 'src:audius:2');
      },
    );

    test('Sorties open as albums', () async {
      offlineMode.value = false;
      src.releases = [
        {'id': 'MPREb1', 'title': 'Album', 'artist': 'Kaze', 'image': null},
      ];
      src.playlistSongs = {
        'MPREb1': [_song('t1', 'Track')],
      };
      final home = await browser.children('ongaku_home');
      final release = home.firstWhere((i) => i.title == 'Album');
      expect(release.artUri?.pathSegments.last, 'breeze_auto_cover_album');
      final songs = await browser.children(release.id);
      expect(songs.single.title, 'Track');
    });

    test('podcasts: shows, then episodes with their progress', () async {
      src.shows = [
        (
          feedUrl: 'https://f.example/feed',
          title: 'Show',
          image: null,
          count: 2,
        ),
      ];
      src.episodes = {
        'https://f.example/feed': [
          {..._song('src:podcast:e1', 'Épisode 1'), 'breezeProgress': 1.0},
          {..._song('src:podcast:e2', 'Épisode 2'), 'breezeProgress': 0.4},
        ],
      };
      final shows = await browser.children('bz_podcasts');
      expect(shows.single.displaySubtitle, '2 épisodes');
      final episodes = await browser.children(shows.single.id);
      final rows = episodes.where((e) => e.playable ?? false).toList();
      expect(rows.first.extras?['android.media.extra.PLAYBACK_STATUS'], 2);
      expect(rows.last.extras?['android.media.extra.PLAYBACK_STATUS'], 1);
      expect(
        rows
            .last
            .extras?['androidx.media.MediaItem.Extras.COMPLETION_PERCENTAGE'],
        0.4,
      );
      await browser.playFromMediaId(rows.last.id);
      expect(host.played?[host.playedIndex!]['ytid'], 'src:podcast:e2');
    });

    test('a music server: albums and playlists, then songs', () async {
      offlineMode.value = false;
      src.servers = [(id: 'nav', name: 'Navidrome')];
      src.serverItems = (_) async => [
        (kind: 'a', id: 'al-1', title: 'Album', subtitle: 'Kaze', image: null),
        (kind: 'p', id: 'pl-1', title: 'Liste', subtitle: null, image: null),
      ];
      src.serverSongs = (server, kind, id) async => [
        _song('src:subsonic:nav:1', 'Un'),
        _song('src:subsonic:nav:2', 'Deux'),
      ];
      final servers = await browser.children('bz_servers');
      expect(servers.single.title, 'Navidrome');
      final items = await browser.children(servers.single.id);
      expect(items.map((i) => i.extras?[_groupTitle]), ['Albums', 'Playlists']);
      final songs = await browser.children(items.first.id);
      await browser.playFromMediaId(songs.last.id);
      expect(host.played?[host.playedIndex!]['ytid'], 'src:subsonic:nav:2');
    });
  });

  group('following the app', () {
    test('a change of favourites redraws the opened list', () async {
      browser.setupMediaBrowserSubscriptions();
      await browser.children('liked_songs');
      final events = <Object>[];
      final sub = browser
          .subscribeToChildren('liked_songs')
          .skip(1)
          .listen(events.add);
      addTearDown(sub.cancel);
      userLikedSongsList.value = [_song('a', 'Aoi')];
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(events, isNotEmpty);
    });

    // Breeze 3.0.2: « parfois ça lag »: a song change redrew every list
    // the car had opened.
    test(
      'a new played song redraws Accueil and Écoutés récemment only',
      () async {
        _sampleLibrary(host, src);
        browser.setupMediaBrowserSubscriptions();
        for (final parent in [
          'ongaku_home',
          'recently_played',
          'liked_songs',
          'playlist:user-created:p1',
        ]) {
          await browser.children(parent);
        }
        final redrawn = <String>{};
        for (final parent in [
          'ongaku_home',
          'recently_played',
          'liked_songs',
          'playlist:user-created:p1',
        ]) {
          final sub = browser
              .subscribeToChildren(parent)
              .skip(1)
              .listen((_) => redrawn.add(parent));
          addTearDown(sub.cancel);
        }
        userRecentlyPlayed.value = [_song('n', 'Nouveau')];
        await Future<void>.delayed(const Duration(milliseconds: 400));
        // (The upstream base also redraws its own recent lists.)
        expect(redrawn, {'ongaku_home', 'recently_played'});
      },
    );

    test(
      'the queue redraws the suggestions, Accueil when it empties',
      () async {
        _sampleLibrary(host, src);
        browser.setupMediaBrowserSubscriptions();
        await browser.children('ongaku_home');
        await browser.children(AudioService.suggestedRootId);
        await browser.children('liked_songs');
        final redrawn = <String>[];
        for (final parent in [
          'ongaku_home',
          AudioService.suggestedRootId,
          'liked_songs',
        ]) {
          final sub = browser
              .subscribeToChildren(parent)
              .skip(1)
              .listen((_) => redrawn.add(parent));
          addTearDown(sub.cancel);
        }
        host.queueEvents.add(const []);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(redrawn, [AudioService.suggestedRootId]);
        redrawn.clear();
        host.queue.clear();
        await Future<void>.delayed(const Duration(milliseconds: 2100));
        host.queueEvents.add(const []);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(
          redrawn,
          containsAll(['ongaku_home', AudioService.suggestedRootId]),
        );
      },
    );

    test('a profile switch forgets the other profile', () async {
      offlineMode.value = false;
      browser.setupMediaBrowserSubscriptions();
      var calls = 0;
      src.recommendations = () async {
        calls++;
        return [_song('r$calls', 'Reco $calls')];
      };
      await browser.children('ongaku_home');
      profile.value = 'b';
      final home = await browser.children('ongaku_home');
      expect(calls, 2);
      expect(home.map((i) => i.title), contains('Reco 2'));
      expect(home.map((i) => i.title), isNot(contains('Reco 1')));
    });
  });

  group('lists', () {
    test('Titres: Shuffle first, then A to Z under letters', () async {
      userLikedSongsList.value = [
        _song('b', 'Washi Dreams'),
        _song('a', 'Aoi Sora'),
      ];
      final items = await browser.children('ongaku_all');
      expect(items.first.id, 'ongaku_shuffle:ongaku_all');
      expect(items[1].title, 'Aoi Sora');
      expect(items[2].extras?[_groupTitle], 'W');
      await browser.playFromMediaId(items[2].id);
      expect(host.played?.map((s) => s['ytid']), ['a', 'b']);
      expect(host.playedIndex, 1);
    });

    test('long lists are split into pages of at most 100', () async {
      userLikedSongsList.value = [
        for (var i = 0; i < 250; i++) _song('s$i', 'Song ${1000 + i}'),
      ];
      final items = await browser.children('ongaku_all');
      expect(items.first.id, 'ongaku_shuffle:ongaku_all');
      final pages = items.skip(1).toList();
      expect(pages, hasLength(3));
      expect(pages.every((p) => p.playable == false), isTrue);

      final second = await browser.children(pages[1].id);
      expect(second, hasLength(OngakuAutoBrowser.pageSize));
      final last = await browser.children(pages[2].id);
      expect(last, hasLength(50));

      await browser.playFromMediaId(second.first.id);
      expect(host.played, hasLength(250));
      expect(host.playedIndex, 100);
    });

    // Breeze 3.0.3: the list of the pages, and each page, made every row
    // of the whole list (seconds of work for a library of 3,000 songs).
    test('a long list only makes the rows the car shows', () async {
      host.queue.addAll([
        for (var i = 0; i < 250; i++) _song('q$i', 'Song ${1000 + i}'),
      ]);
      final pages = await browser.children('current_queue');
      expect(pages.map((p) => p.title), ['1 – 100', '101 – 200', '201 – 250']);
      expect(host.rowsMade, 0);

      final second = await browser.children(pages[1].id);
      expect(second.map((s) => s.title), [
        for (var i = 100; i < 200; i++) 'Song ${1000 + i}',
      ]);
      expect(host.rowsMade, 100);

      // The car's own paging: the slice only, too.
      host.rowsMade = 0;
      final slice = await browser.children('current_queue', {
        'android.media.browse.extra.PAGE': 4,
        'android.media.browse.extra.PAGE_SIZE': 50,
      });
      expect(slice.first.title, 'Song 1200');
      expect(host.rowsMade, 50);
    });

    test('Titres in pages: each page is named by its letters', () async {
      userLikedSongsList.value = [
        for (var i = 0; i < 150; i++) _song('a$i', 'Aube ${1000 + i}'),
        for (var i = 0; i < 100; i++) _song('z$i', 'Zénith ${1000 + i}'),
      ];
      final items = await browser.children('ongaku_all');
      expect(items.first.id, 'ongaku_shuffle:ongaku_all');
      expect(items.skip(1).map((p) => p.title), ['A', 'A – Z', 'Z']);
      final second = await browser.children(items[2].id);
      expect(second.first.title, 'Aube 1100');
      expect(second.first.extras?[_groupTitle], 'A');
      expect(second.last.title, 'Zénith 1049');
      expect(second.last.extras?[_groupTitle], 'Z');
    });

    test('a page asked by the car is a slice of the list', () async {
      userLikedSongsList.value = [
        for (var i = 0; i < 30; i++) _song('s$i', 'Song ${100 + i}'),
      ];
      final page = await browser.children('ongaku_all', {
        'android.media.browse.extra.PAGE': 1,
        'android.media.browse.extra.PAGE_SIZE': 20,
      });
      expect(page.map((i) => i.title), [
        for (var i = 20; i < 30; i++) 'Song ${100 + i}',
      ]);
    });

    test('artists group the library songs', () async {
      userLikedSongsList.value = [
        _song('a', 'One', artist: 'Kaze'),
        _song('b', 'Two', artist: 'Ame'),
        _song('c', 'Three', artist: 'kaze'),
      ];
      final artists = await browser.children('ongaku_artists');
      expect(artists.map((a) => a.title), ['Ame', 'Kaze']);
      expect(artists.last.displaySubtitle, '2 titres');

      final kaze = await browser.children(artists.last.id);
      expect(kaze.first.id, 'ongaku_shuffle:${artists.last.id}');
      expect(kaze.skip(1).map((s) => s.title), ['One', 'Three']);
      await browser.playFromMediaId(kaze[2].id);
      expect(host.played?.map((s) => s['ytid']), ['a', 'c']);
      expect(host.playedIndex, 1);
    });

    test('albums of local files', () async {
      localSongs.value = [
        {..._local('l2', 'Deux'), 'album': 'Disque'},
        {..._local('l1', 'Un'), 'album': 'Disque'},
      ];
      final albums = await browser.children('ongaku_albums');
      expect(albums.single.title, 'Disque');
      expect(albums.single.extras?[_single], 2);
      final songs = await browser.children(albums.single.id);
      expect(songs.skip(1).map((s) => s.title), ['Un', 'Deux']);
    });
  });

  group('Radios', () {
    test('liked stations first, then the fixed ones without repeats', () async {
      final liked = radioStationsDB[3];
      userLikedRadioStations.value = [liked.id];
      final items = await browser.children('ongaku_radios');
      expect(items.first.id, 'ongaku_radio:${liked.id}');
      expect(items, hasLength(radioStationsDB.length));
      expect(items.first.extras?[_groupTitle], 'Stations favorites');
      expect(items.last.extras?[_groupTitle], 'Stations');
    });

    test('the provider plugs its favourites in first', () async {
      const world = RadioStation(
        id: 'world_1',
        name: 'World One',
        image: 'https://example.com/w.png',
        streamUrl: 'https://example.com/stream',
        genre: 'Jazz',
      );
      radioStationsProvider = () async => [world];
      final items = await browser.children('ongaku_radios');
      expect(items.first.id, 'ongaku_radio:world_1');
      await browser.playFromMediaId('ongaku_radio:world_1');
      expect(playedRadios.single.streamUrl, 'https://example.com/stream');
    });

    test('a failing provider falls back to the fixed list', () async {
      radioStationsProvider = () async => throw StateError('offline');
      final items = await browser.children('ongaku_radios');
      expect(items, hasLength(radioStationsDB.length));
    });

    test('stations with a bad stream address are left out', () async {
      radioStationsProvider = () async => [
        const RadioStation(
          id: 'bad',
          name: 'Bad',
          image: '',
          streamUrl: 'javascript:alert(1)',
        ),
      ];
      final items = await browser.children('ongaku_radios');
      expect(items.any((i) => i.id == 'ongaku_radio:bad'), isFalse);
    });
  });

  group('search and voice', () {
    test('search groups songs, playlists and stations', () async {
      userLikedSongsList.value = [_song('a', 'Capital Song')];
      userCustomPlaylists.value = [
        {
          'ytid': 'p1',
          'title': 'Capital Mix',
          'source': 'user-created',
          'list': [_song('x', 'Xylo')],
        },
      ];
      final results = await browser.search('capital');
      final groups = results.map((r) => r.extras?[_groupTitle]).toSet();
      expect(groups, {'Titres', 'Playlists', 'Radios'});
      expect(results.any((i) => i.id == 'ongaku_radio:r_cap_london'), isTrue);
      await browser.playFromMediaId(results.first.id);
      expect(host.played?.single['ytid'], 'a');
    });

    test('a search without result says so', () async {
      final results = await browser.search('zzzz');
      expect(results.single.title, 'Aucun résultat');
    });

    test('"mes titres aimés sur Breeze" plays the liked songs', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora'), _song('b', 'Bao')];
      await browser.playFromSearch('mes titres aimés sur Breeze');
      expect(host.played?.map((s) => s['ytid']), ['a', 'b']);
      expect(host.playedIndex, 0);
    });

    test('a playlist of the user by name', () async {
      userCustomPlaylists.value = [
        {
          'ytid': 'p1',
          'title': 'Road Trip',
          'source': 'user-created',
          'list': [_song('x', 'Xylo'), _song('y', 'Yume')],
        },
      ];
      await browser.playFromSearch('la playlist road trip');
      expect(host.played?.map((s) => s['ytid']), ['x', 'y']);
    });

    test('an artist from the assistant extras', () async {
      userLikedSongsList.value = [
        _song('a', 'One', artist: 'Kaze'),
        _song('b', 'Two', artist: 'Ame'),
        _song('c', 'Three', artist: 'Kaze'),
      ];
      await browser.playFromSearch('kaze', {
        'android.intent.extra.focus': 'vnd.android.cursor.item/artist',
        'android.intent.extra.artist': 'Kaze',
      });
      expect(host.played?.map((s) => s['ytid']).toSet(), {'a', 'c'});
    });

    test('a radio station by name', () async {
      final station = radioStationsDB.first;
      await browser.playFromSearch('la radio ${station.name}');
      expect(playedRadios.single.id, station.id);
    });

    test('a song falls back to the song search', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora', artist: 'Kaze')];
      await browser.playFromSearch('aoi sora');
      expect(host.played?.map((s) => s['ytid']), ['a']);
    });

    test('a song not in the library plays the best online result', () async {
      final saved = breezeVoiceSources;
      breezeVoiceSources = OndeaSearchSources(
        songs: (q) async => [
          _song('y2', 'Harder Better Faster Stronger', artist: 'Daft Punk'),
          _song('y1', 'Get Lucky', artist: 'Daft Punk'),
        ],
        artists: (_) async => const [],
        albums: (_) async => const [],
        playlists: (_) async => const [],
        radios: (_, {online = true}) async => const [],
        phone: (_) => const [],
        suggestions: (_) async => const [],
      );
      offlineMode.value = false;
      addTearDown(() => breezeVoiceSources = saved);
      await browser.playFromSearch('harder better faster stronger sur Breeze');
      expect(host.played?.first['ytid'], 'y2');
      expect(host.playedIndex, 0);
    });

    test('nothing found offline: a French message on the player', () async {
      await browser.playFromSearch('morceau introuvable quelque part');
      expect(host.played, isNull);
      expect(errors, ['Connexion requise']);
    });

    test('an empty request resumes', () async {
      host.queue.add(_song('q', 'Queued'));
      await browser.playFromSearch('');
      expect(host.resumed, isTrue);
    });
  });
}

String _decoded(Uri art) =>
    utf8.decode(base64Url.decode(base64Url.normalize(art.pathSegments.last)));

Map<String, dynamic> _song(String id, String title, {String artist = 'X'}) => {
  'id': id,
  'ytid': id,
  'title': title,
  'artist': artist,
  'highResImage': 'https://example.com/$id.jpg',
  'lowResImage': 'https://example.com/$id-small.jpg',
  'isLive': false,
};

Map<String, dynamic> _local(String id, String title) => {
  'id': id,
  'ytid': id,
  'title': title,
  'artist': 'Moi',
  'isLocal': true,
  'audioPath': '/music/$id.mp3',
};

/// A library like Orikami's, for the whole tree.
/// The group titles of [items], in order, each once.
List<String> _groups(List<MediaItem> items) {
  final groups = <String>[];
  for (final item in items) {
    final group = item.extras?[_groupTitle]?.toString();
    if (group != null && (groups.isEmpty || groups.last != group)) {
      groups.add(group);
    }
  }
  return groups;
}

/// What Android Auto's dashboard suggests when the app gives no
/// suggestions of its own: from the top of the tree, depth first, the
/// first [count] playable items (developer.android.com, « Provide
/// recommendations »: "the default logic is to pull recommendations from
/// the top of the browse tree").
Future<List<MediaItem>> _dashboard(
  OngakuAutoBrowser browser, {
  int count = 2,
}) async {
  final found = <MediaItem>[];
  Future<void> visit(String parent, int depth) async {
    if (depth > 4) return;
    for (final item in await browser.children(parent)) {
      if (found.length >= count) return;
      if (item.id.endsWith(':__empty__')) continue;
      if (item.playable ?? true) {
        found.add(item);
      } else {
        await visit(item.id, depth + 1);
      }
    }
  }

  await visit(AudioService.browsableRootId, 0);
  return found;
}

/// What the phone's Accueil saved last.
HomeFeed _feed() => HomeFeed(
  mixes: [
    HomeMix(
      id: 'mix-1',
      number: 1,
      artists: const ['Kaze'],
      songs: [_feedSong('h1', 'Mixé 1'), _feedSong('h2', 'Mixé 2')],
    ),
  ],
  discoveries: HomeDiscoveries(
    week: '2026-12-14',
    songs: [for (var i = 1; i <= 8; i++) _feedSong('d$i', 'Découverte $i')],
  ),
  because: HomeBecause(
    seed: _feedSong('g', 'Graine'),
    songs: [for (var i = 1; i <= 3; i++) _feedSong('c$i', 'Proche $i')],
  ),
);

Map<String, dynamic> _feedSong(String id, String title) =>
    Map<String, dynamic>.from(_song(id, title));

void _sampleLibrary(_Host host, _Sources src) {
  userLikedSongsList.value = [
    _song('a', 'Aoi Sora', artist: 'Kaze'),
    _song('b', 'Bao', artist: 'Ame'),
    {..._song('e', 'Explicit Song', artist: 'Kaze'), 'explicit': true},
  ];
  userRecentlyPlayed.value = [_song('b', 'Bao', artist: 'Ame')];
  userCustomPlaylists.value = [
    {
      'ytid': 'p1',
      'title': 'Road Trip',
      'source': 'user-created',
      'list': [_song('x', 'Xylo'), _song('y', 'Yume')],
    },
  ];
  userLikedPlaylists.value = [
    {
      'ytid': 'MPREalbum',
      'title': 'Discovery',
      'artist': 'Daft Punk',
      'image': 'https://example.com/disc.jpg',
      'isAlbum': true,
      'source': 'youtube',
    },
  ];
  localSongs.value = [
    {..._local('l1', 'Fichier'), 'album': 'Démo'},
  ];
  host.queue.addAll([_song('q1', 'En cours'), _song('q2', 'Ensuite')]);
  src.recommendations = () async => [_song('r1', 'Suggestion', artist: 'Ame')];
  src.keptMix = [_song('m1', 'Mix One')];
  src.offlineReady = true;
  src.releases = [
    {'id': 'MPREb1', 'title': 'Nouvel album', 'artist': 'Kaze', 'image': null},
  ];
  src.shows = [
    (
      feedUrl: 'https://f.example/feed',
      title: 'Le podcast',
      image: 'https://example.com/pod.jpg',
      count: 2,
    ),
  ];
  src.newEpisodes = [
    {..._song('src:podcast:e1', 'Épisode 1'), 'breezeProgress': 0.5},
  ];
  src.episodes = {
    'https://f.example/feed': [
      {..._song('src:podcast:e1', 'Épisode 1'), 'breezeProgress': 0.5},
    ],
  };
  src.servers = [(id: 'nav', name: 'Navidrome')];
  src.serverItems = (_) async => [
    (
      kind: 'a',
      id: 'al-1',
      title: 'Album du serveur',
      subtitle: 'Kaze',
      image: 'http://127.0.0.1:41397/art/nav/al-1',
    ),
  ];
  src.serverSongs = (server, kind, id) async => [
    _song('src:subsonic:nav:1', 'Titre du serveur'),
  ];
  src.playlistsFor = (query) async => [
    {'id': 'PLx', 'title': 'Playlist $query', 'image': null},
  ];
  src.free = [(id: 'audius', name: 'Audius')];
  src.freeTracks = {
    'audius': [_song('src:audius:1', 'Titre libre')],
  };
  src.playlistSongs = {
    'MPREb1': [_song('t1', 'Track')],
    'MPREalbum': [_song('da', 'One More Time', artist: 'Daft Punk')],
  };
}

class _Sources {
  Future<List> Function() recommendations = () async => const [];
  HomeFeed? feed;
  Future<void> Function() refreshFeed = () async {};
  int feedRefreshes = 0;
  Future<List<Map>> Function(String query) playlistsFor = (_) async => const [];
  Map<String, List<Map>> playlistSongs = {};
  List<Map> keptMix = const [];
  bool offlineReady = false;
  int offlineStarts = 0;
  List<Map> releases = const [];
  List<AutoShow> shows = const [];
  List<Map> newEpisodes = const [];
  Map<String, List<Map>> episodes = {};
  List<AutoServer> servers = const [];
  Future<List<AutoServerItem>> Function(String serverId) serverItems = (
    _,
  ) async => const [];
  Future<List<Map>> Function(String serverId, String kind, String id)
  serverSongs = (_, _, _) async => const [];
  List<AutoCatalogue> free = const [];
  Map<String, List<Map>> freeTracks = {};

  AutoSources build() => AutoSources(
    recommendations: () => recommendations(),
    homeFeed: () => feed,
    refreshHomeFeed: () {
      feedRefreshes++;
      return refreshFeed();
    },
    playlistsFor: (query) => playlistsFor(query),
    playlistSongs: (id) async => playlistSongs[id] ?? const [],
    keptMix: () => keptMix,
    todayMix: () async => keptMix,
    offlineRadioReady: () => offlineReady,
    startOfflineRadio: () async {
      offlineStarts++;
      return offlineReady;
    },
    releases: () => releases,
    podcastShows: () => shows,
    newEpisodes: () => newEpisodes,
    episodesOf: (feedUrl) => episodes[feedUrl] ?? const [],
    servers: () => servers,
    serverItems: (id) => serverItems(id),
    serverSongs: (server, kind, id) => serverSongs(server, kind, id),
    freeCatalogues: () => free,
    freeTracks: (id) async => freeTracks[id] ?? const [],
  );
}

typedef _Entry = ({int depth, MediaItem item});

/// The car's tree, three levels down from the tabs.
Future<List<_Entry>> _walk(OngakuAutoBrowser browser) async {
  final out = <_Entry>[];
  Future<void> visit(String parent, int depth) async {
    final items = await browser.children(parent);
    for (final item in items) {
      out.add((depth: depth, item: item));
      final browsable =
          item.playable == false &&
          !item.id.endsWith(':__empty__') &&
          !item.id.startsWith('ongaku_page:');
      if (browsable && depth < 2) await visit(item.id, depth + 1);
    }
  }

  await visit(AudioService.browsableRootId, 0);
  return out;
}

String _dump(List<_Entry> tree) {
  const styles = {
    1: 'liste',
    2: 'grille',
    3: 'liste à icônes',
    4: 'grille à icônes',
  };
  const intro =
      'Produit par `BREEZE_AUTO_TREE=… flutter test '
      'test/ongaku_auto_browser_test.dart`. Chaque ligne : titre — '
      'sous-titre · [groupe] · style · image.';
  final lines = <String>[
    '# Android Auto — arbre de navigation (bibliothèque d\'exemple)',
    '',
    intro,
    '',
  ];
  for (final entry in tree) {
    final item = entry.item;
    final extras = item.extras ?? const {};
    final parts = <String>[
      if (item.displaySubtitle?.isNotEmpty ?? false) item.displaySubtitle!,
      if (extras[_groupTitle] != null) '[${extras[_groupTitle]}]',
      if (extras[_single] != null) 'élément : ${styles[extras[_single]]}',
      if (extras[AndroidContentStyle.browsableHintKey] != null)
        'dossiers : ${styles[extras[AndroidContentStyle.browsableHintKey]]}',
      if (extras[AndroidContentStyle.playableHintKey] != null &&
          item.playable == false)
        'titres : ${styles[extras[AndroidContentStyle.playableHintKey]]}',
      if (item.playable == false) 'ouvre' else 'joue',
      if (extras['android.media.IS_EXPLICIT'] == 1) 'E',
      if (extras['android.media.extra.DOWNLOAD_STATUS'] == 2) 'téléchargé',
      if (extras['androidx.media.MediaItem.Extras.COMPLETION_PERCENTAGE']
          case final double p)
        'écouté ${(p * 100).round()} %',
      _picture(item.artUri),
    ];
    final indent = '  ' * entry.depth;
    lines.add('$indent- **${item.title}** — ${parts.join(' · ')}');
  }
  return '${lines.join('\n')}\n';
}

String _picture(Uri? art) {
  if (art == null) return 'sans image';
  if (art.scheme == 'android.resource') return art.pathSegments.last;
  if (art.scheme == 'content') {
    final kind = art.pathSegments.first == 'f' ? 'fichier' : 'web';
    return 'pochette ($kind) ${_decoded(art)}';
  }
  return art.toString();
}

class _Host implements AndroidAutoHost {
  final List<Map> queue = [];
  List<Map>? played;
  int? playedIndex;
  int? skippedTo;
  bool resumed = false;

  @override
  List<Map> get browserQueue => queue;

  final queueEvents = StreamController<List<MediaItem>>.broadcast();

  @override
  Stream<List<MediaItem>> get browserQueueStream => queueEvents.stream;

  Map? resumable;

  @override
  Map? latestResumableSong() => resumable;

  @override
  Map<String, dynamic>? normaliseResumableSong(Map song) {
    final ytid = song['ytid']?.toString();
    if (ytid == null || ytid.isEmpty) return null;
    return {...Map<String, dynamic>.from(song), 'id': ytid, 'ytid': ytid};
  }

  @override
  Future<void> playResumableSong(Map song) async {}

  /// Rows of the queue made for the car (each asks for its entry id).
  int rowsMade = 0;

  @override
  String ensureBrowserQueueEntryId(Map song) {
    rowsMade++;
    return 'entry-${song['ytid']}';
  }

  @override
  void logBrowserError(
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {}

  @override
  Future<void> resumeAudio() async => resumed = true;

  @override
  Future<void> skipToQueueItem(int index) async => skippedTo = index;

  @override
  Future<void> playBrowserPlaylist(
    List<Map> songs, {
    required int songIndex,
  }) async {
    played = songs;
    playedIndex = songIndex;
  }

  @override
  void publishPreparedBrowserItem(MediaItem item) {}
}
