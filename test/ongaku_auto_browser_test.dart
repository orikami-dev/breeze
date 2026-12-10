import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/models/radio_model.dart';
import 'package:musify/ongaku/android/auto_radios.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/routines/voice_best_result.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/services/ongaku_auto_browser.dart';
import 'package:musify/services/audio_service_android_auto.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';

const _groupTitle = 'android.media.browse.CONTENT_STYLE_GROUP_TITLE';

void main() {
  late Directory directory;
  late _Host host;
  late OngakuAutoBrowser browser;
  late List<RadioStation> playedRadios;
  late List<bool> shuffles;
  late List<Map> recommendations;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ongaku_auto_test');
    Hive.init(directory.path);
    for (final box in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(box);
    }
    // No network in tests: upstream's online search and For You stay off.
    offlineMode.value = true;
  });

  setUp(() {
    host = _Host();
    playedRadios = [];
    shuffles = [];
    recommendations = [];
    browser = OngakuAutoBrowser(
      host,
      playRadio: (station) async {
        playedRadios.add(station);
        return true;
      },
      setShuffle: (enabled) async => shuffles.add(enabled),
      recommendations: () async => recommendations,
    );
    userLikedSongsList.value = [];
    userOfflineSongs.value = [];
    userCustomPlaylists.value = [];
    userLikedPlaylists.value = [];
    userLikedRadioStations.value = [];
    radioStationsProvider = null;
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  group('tabs', () {
    test('four tabs: Accueil, Bibliothèque, Récents, Radios', () async {
      final tabs = await browser.children(AudioService.browsableRootId);
      expect(tabs.map((t) => t.id), [
        'ongaku_home',
        'ongaku_library',
        'recently_played',
        'ongaku_radios',
      ]);
      expect(tabs.length, lessThanOrEqualTo(OngakuAutoBrowser.maxTabs));
      // Android Auto only makes tabs of browsable root children.
      expect(tabs.every((t) => t.playable == false), isTrue);
      expect(tabs.every((t) => t.extras?['isBrowsable'] == true), isTrue);
    });

    test('each tab has its own icon from the app drawables', () async {
      final tabs = await browser.children(AudioService.browsableRootId);
      expect(tabs.map((t) => t.artUri?.pathSegments.last), [
        'ic_ongaku_auto_home',
        'ic_ongaku_auto_library',
        'ic_ongaku_auto_recent',
        'ic_ongaku_auto_radio',
      ]);
      for (final tab in tabs) {
        expect(tab.artUri?.scheme, 'android.resource');
        expect(tab.artUri?.host, androidApplicationId);
      }
    });

    test('Radios shows its stations as a grid', () async {
      final tabs = await browser.children(AudioService.browsableRootId);
      final radios = tabs.last;
      expect(
        radios.extras?[AndroidContentStyle.playableHintKey],
        AndroidContentStyle.gridItemHintValue,
      );
    });

    test('Bibliothèque lists playlists, artists, albums and songs', () async {
      final library = await browser.children('ongaku_library');
      expect(library.map((i) => i.id), [
        'playlists',
        'ongaku_artists',
        'ongaku_albums',
        'liked_songs',
        'ongaku_all',
        'ongaku_local',
        'offline_songs',
      ]);
    });

    test('Récents says so when nothing was played', () async {
      final recents = await browser.children('recently_played');
      expect(recents, hasLength(1));
      expect(recents.single.playable, isFalse);
    });
  });

  group('Accueil', () {
    test('shuffle the library first, then For You', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora')];
      recommendations = [_song('r1', 'Reco One'), _song('r2', 'Reco Two')];
      offlineMode.value = false;
      addTearDown(() => offlineMode.value = true);

      final home = await browser.children('ongaku_home');
      expect(home.first.id, 'ongaku_shuffle:ongaku_all');
      final forYou = home.where((i) => i.id.startsWith('ongaku_for_you:'));
      expect(forYou.map((i) => i.title), ['Reco One', 'Reco Two']);
      expect(forYou.first.extras?[_groupTitle], isNotEmpty);

      await browser.playFromMediaId(forYou.last.id);
      expect(host.played?.map((s) => s['ytid']), ['r1', 'r2']);
      expect(host.playedIndex, 1);
    });

    test('the library shuffle plays a song and turns shuffle on', () async {
      userLikedSongsList.value = [_song('a', 'Aoi Sora'), _song('b', 'Bao')];
      await browser.playFromMediaId('ongaku_shuffle:ongaku_all');
      expect(host.played, hasLength(2));
      expect(shuffles, [true]);
    });
  });

  group('lists', () {
    test('All Songs: Shuffle first, then A to Z under letters', () async {
      userLikedSongsList.value = [
        _song('b', 'Washi Dreams'),
        _song('a', 'Aoi Sora'),
      ];
      final items = await browser.children('ongaku_all');
      expect(items.map((i) => i.id), [
        'ongaku_shuffle:ongaku_all',
        'ongaku_all:0',
        'ongaku_all:1',
      ]);
      expect(items[1].title, 'Aoi Sora');
      expect(items[2].extras?[_groupTitle], 'W');

      await browser.playFromMediaId('ongaku_all:1');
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
      expect(second.first.id, 'ongaku_all:100');
      final last = await browser.children(pages[2].id);
      expect(last, hasLength(50));

      await browser.playFromMediaId(second.first.id);
      expect(host.played, hasLength(250));
      expect(host.playedIndex, 100);
    });

    test('a page asked by the car is a slice of the list', () async {
      userLikedSongsList.value = [
        for (var i = 0; i < 30; i++) _song('s$i', 'Song ${100 + i}'),
      ];
      final page = await browser.children('ongaku_all', {
        'android.media.browse.extra.PAGE': 1,
        'android.media.browse.extra.PAGE_SIZE': 20,
      });
      expect(page.map((i) => i.id), [
        for (var i = 20; i < 30; i++) 'ongaku_all:$i',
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
      expect(artists.every((a) => a.playable == false), isTrue);

      final kaze = await browser.children(artists.last.id);
      expect(kaze.first.id, 'ongaku_shuffle:${artists.last.id}');
      expect(kaze.skip(1).map((s) => s.title), ['One', 'Three']);

      await browser.playFromMediaId(kaze[2].id);
      expect(host.played?.map((s) => s['ytid']), ['a', 'c']);
      expect(host.playedIndex, 1);
    });

    test(
      'online artwork reaches the car through the content provider',
      () async {
        userLikedSongsList.value = [_song('a', 'Aoi Sora')];
        final items = await browser.children('ongaku_all');
        final art = items.last.artUri!;
        expect(art.scheme, 'content');
        expect(art.host, '$androidApplicationId.ongaku.art');
        expect(art.pathSegments.first, 'w');
        final encoded = art.pathSegments.last;
        expect(
          utf8.decode(base64Url.decode(base64Url.normalize(encoded))),
          'https://example.com/a.jpg',
        );
      },
    );
  });

  group('Radios', () {
    test('liked stations first, then the fixed ones without repeats', () async {
      final liked = radioStationsDB[3];
      userLikedRadioStations.value = [liked.id];
      final items = await browser.children('ongaku_radios');
      expect(items.first.id, 'ongaku_radio:${liked.id}');
      expect(items, hasLength(radioStationsDB.length));
      expect(items.where((i) => i.id == items.first.id), hasLength(1));
      expect(
        items.first.extras?[_groupTitle],
        isNot(items.last.extras?[_groupTitle]),
      );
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
      expect(items, hasLength(radioStationsDB.length + 1));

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

  group('voice', () {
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

    // Breeze 2.5: « Mets X sur Breeze » plays the unified search's best
    // song (lib/ongaku/routines/voice_best_result.dart).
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
      addTearDown(() {
        breezeVoiceSources = saved;
        offlineMode.value = true;
      });
      await browser.playFromSearch('harder better faster stronger sur Breeze');
      expect(host.played?.first['ytid'], 'y2');
      expect(host.playedIndex, 0);
    });

    test('an empty request resumes', () async {
      host.queue.add(_song('q', 'Queued'));
      await browser.playFromSearch('');
      expect(host.resumed, isTrue);
    });
  });

  test('search finds playlists and stations too', () async {
    userCustomPlaylists.value = [
      {
        'ytid': 'p1',
        'title': 'Capital Mix',
        'source': 'user-created',
        'list': [_song('x', 'Xylo')],
      },
    ];
    final results = await browser.search('capital');
    expect(results.first.id, 'playlist:user-created:p1');
    expect(results.any((i) => i.id == 'ongaku_radio:r_cap_london'), isTrue);
  });
}

Map<String, dynamic> _song(String id, String title, {String artist = 'X'}) => {
  'id': id,
  'ytid': id,
  'title': title,
  'artist': artist,
  'highResImage': 'https://example.com/$id.jpg',
  'lowResImage': 'https://example.com/$id-small.jpg',
  'isLive': false,
};

class _Host implements AndroidAutoHost {
  final List<Map> queue = [];
  List<Map>? played;
  int? playedIndex;
  bool resumed = false;

  @override
  List<Map> get browserQueue => queue;

  @override
  Stream<List<MediaItem>> get browserQueueStream => const Stream.empty();

  @override
  Map? latestResumableSong() => null;

  @override
  Map<String, dynamic>? normaliseResumableSong(Map song) {
    final ytid = song['ytid']?.toString();
    if (ytid == null || ytid.isEmpty) return null;
    return {...Map<String, dynamic>.from(song), 'id': ytid, 'ytid': ytid};
  }

  @override
  Future<void> playResumableSong(Map song) async {}

  @override
  String ensureBrowserQueueEntryId(Map song) => 'entry-1';

  @override
  void logBrowserError(
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {}

  @override
  Future<void> resumeAudio() async => resumed = true;

  @override
  Future<void> skipToQueueItem(int index) async {}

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
