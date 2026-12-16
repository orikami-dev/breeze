import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/models/radio_model.dart';
import 'package:musify/ongaku/android/android_bridge.dart';
import 'package:musify/ongaku/android/auto_voice_search.dart';
import 'package:musify/ongaku/android/car_art.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/services/ongaku_notification.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_android_test');
    Hive.init(directory.path);
    for (final box in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(box);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  group('voice requests', () {
    VoicePlan? plan(
      String query, {
      Map<String, dynamic>? extras,
      List<Map> playlists = const [],
      List<Map> library = const [],
      List<RadioStation> radios = const [],
    }) => resolveVoicePlan(
      VoiceQuery.parse(query, extras),
      playlists: playlists,
      library: library,
      radios: radios,
    );

    final library = <Map>[
      {'ytid': 'a', 'title': 'Get Lucky', 'artist': 'Daft Punk'},
      {'ytid': 'b', 'title': 'Instant Crush', 'artist': 'Daft Punk'},
      {'ytid': 'c', 'title': 'Tadow', 'artist': 'Masego'},
      {
        'ytid': 'l1',
        'title': 'Intro',
        'artist': 'Local Band',
        'album': 'Garage Tapes',
        'audioPath': '/music/02.mp3',
      },
      {
        'ytid': 'l2',
        'title': 'Opening',
        'artist': 'Local Band',
        'album': 'Garage Tapes',
        'audioPath': '/music/01.mp3',
      },
    ];
    final playlists = <Map>[
      {'ytid': 'p1', 'title': 'Été 2026', 'source': 'user-created'},
      {
        'ytid': 'al1',
        'title': 'Random Access Memories',
        'source': 'youtube',
        'isAlbum': true,
      },
    ];

    test('text is normalised and the app name dropped', () {
      expect(normalizeVoice("L'Été, c'est COOL !"), 'l ete c est cool');
      expect(stripAppName('daft punk sur ondea'), 'daft punk');
      expect(stripAppName('daft punk on ongaku'), 'daft punk');
      expect(VoiceQuery.parse('Daft Punk sur Breeze').text, 'daft punk');
    });

    test('liked songs in French and English', () {
      for (final query in [
        'mes titres aimés',
        'Mes favoris sur Breeze',
        'my liked songs',
        'joue mes coups de cœur',
      ]) {
        expect(plan(query), isA<VoiceLikedSongs>(), reason: query);
      }
    });

    test('playlists by name, with or without the word', () {
      final named = plan('la playlist été 2026', playlists: playlists);
      expect((named! as VoicePlaylist).playlist['ytid'], 'p1');
      final plain = plan('ete 2026', playlists: playlists);
      expect((plain! as VoicePlaylist).playlist['ytid'], 'p1');
      final focus = plan(
        'été',
        playlists: playlists,
        extras: {
          'android.intent.extra.focus': 'vnd.android.cursor.item/playlist',
          'android.intent.extra.playlist': 'Été 2026',
        },
      );
      expect((focus! as VoicePlaylist).playlist['ytid'], 'p1');
    });

    test('albums: liked albums, then local album tags in file order', () {
      final liked = plan(
        "l'album random access memories",
        playlists: playlists,
      );
      expect((liked! as VoicePlaylist).playlist['ytid'], 'al1');
      final local = plan(
        'garage tapes',
        library: library,
        extras: {
          'android.intent.extra.focus': 'vnd.android.cursor.item/album',
          'android.intent.extra.album': 'Garage Tapes',
        },
      );
      expect((local! as VoiceSongs).songs.map((s) => s['ytid']), ['l2', 'l1']);
    });

    test('artists from the library, shuffled', () {
      final byName = plan('daft punk', library: library)! as VoiceSongs;
      expect(byName.shuffle, isTrue);
      expect(byName.songs.map((s) => s['ytid']), ['a', 'b']);
      final byWords = plan('des chansons de masego', library: library);
      expect((byWords! as VoiceSongs).songs.single['ytid'], 'c');
    });

    test('an unknown artist or a song goes to the song search', () {
      final unknown = plan(
        'stromae',
        library: library,
        extras: {
          'android.intent.extra.focus': 'vnd.android.cursor.item/artist',
          'android.intent.extra.artist': 'Stromae',
        },
      );
      expect((unknown! as VoiceSearch).query, 'stromae');
      final song = plan(
        'get lucky',
        library: library,
        extras: {
          'android.intent.extra.focus': 'vnd.android.cursor.item/audio',
          'android.intent.extra.title': 'Get Lucky',
          'android.intent.extra.artist': 'Daft Punk',
        },
      );
      expect((song! as VoiceSearch).query, 'get lucky daft punk');
    });

    test('a song title containing a playlist name stays a song', () {
      final result = plan(
        'summer of 69',
        playlists: [
          {'ytid': 'p2', 'title': 'Summer', 'source': 'user-created'},
        ],
      );
      expect(result, isA<VoiceSearch>());
    });

    test('radio stations by name', () {
      const fip = RadioStation(
        id: 'fip',
        name: 'FIP',
        image: '',
        streamUrl: 'https://example.com/fip',
      );
      expect((plan('la radio fip', radios: [fip])! as VoiceRadio).station, fip);
      expect((plan('fip', radios: [fip])! as VoiceRadio).station, fip);
    });

    test('an empty request resumes', () {
      expect(plan(''), isNull);
      expect(plan('sur Breeze'), isNull);
    });
  });

  group('car artwork', () {
    String decode(Uri uri) =>
        utf8.decode(base64Url.decode(base64Url.normalize(uri.pathSegments[1])));

    test('online covers and files become content URIs', () {
      final web = carArtUri(Uri.parse('https://i.ytimg.com/vi/x/maxres.jpg'))!;
      expect(web.scheme, 'content');
      expect(web.host, '$androidApplicationId.ongaku.art');
      expect(web.pathSegments.first, 'w');
      expect(decode(web), 'https://i.ytimg.com/vi/x/maxres.jpg');

      final file = carArtUri(Uri.file('/data/user/0/app/artworks/a b.jpg'))!;
      expect(file.pathSegments.first, 'f');
      expect(decode(file), '/data/user/0/app/artworks/a b.jpg');

      final plain = carArtUri(Uri.parse('http://example.com/a.png'))!;
      expect(decode(plain), 'https://example.com/a.png');
    });

    test('resources and content URIs are kept, the rest dropped', () {
      final resource = Uri.parse('android.resource://pkg/drawable/x');
      expect(carArtUri(resource), resource);
      expect(carArtUri(null), isNull);
      expect(carArtUri(Uri.parse('relative/path.jpg')), isNull);
    });

    test('F-Droid and installed package names', () {
      expect(
        carArtUri(Uri.parse('https://a.b/c.jpg'), fdroid: true)!.host,
        '$androidApplicationId.fdroid.ongaku.art',
      );
      androidPackageName = 'com.example.debug';
      addTearDown(() => androidPackageName = null);
      expect(
        carArtUri(Uri.parse('https://a.b/c.jpg'))!.host,
        'com.example.debug.ongaku.art',
      );
    });
  });

  group('media buttons', () {
    test('collapsed notification keeps previous, play and next', () {
      // audio_service only puts the standard buttons in the notification:
      // indexes count among those three.
      expect(ongakuCompactActionIndices, [0, 1, 2]);
    });

    test('like, shuffle and repeat are custom actions with icons', () {
      shuffleNotifier.value = false;
      repeatNotifier.value = AudioServiceRepeatMode.one;
      final controls = ongakuControls(playing: true, hasMultipleTracks: true);
      final custom = controls.where((c) => c.customAction != null).toList();
      expect(custom.map((c) => c.customAction!.name), [
        ongakuLikeAction,
        ongakuShuffleAction,
        ongakuRepeatAction,
        'ongakuCrossfade',
      ]);
      expect(custom[0].androidIcon, 'drawable/ic_breeze_action_like_off');
      expect(custom[1].androidIcon, 'drawable/ic_breeze_action_shuffle_off');
      expect(custom[2].androidIcon, 'drawable/ic_breeze_action_repeat_one');
      final standard = controls.where((c) => c.customAction == null);
      expect(standard.map((c) => c.action), [
        MediaAction.skipToPrevious,
        MediaAction.pause,
        MediaAction.skipToNext,
      ]);
    });

    test('the like button follows the current song', () {
      userLikedSongsList.value = [
        {'ytid': 'liked', 'title': 'Liked'},
      ];
      final controls = ongakuControls(
        playing: false,
        hasMultipleTracks: false,
        currentSong: {'ytid': 'liked'},
      );
      expect(controls.first.androidIcon, 'drawable/ic_breeze_action_like');
    });

    test('repeat cycles off, all, one', () {
      expect(
        nextRepeatMode(AudioServiceRepeatMode.none),
        AudioServiceRepeatMode.all,
      );
      expect(
        nextRepeatMode(AudioServiceRepeatMode.all),
        AudioServiceRepeatMode.one,
      );
      expect(
        nextRepeatMode(AudioServiceRepeatMode.one),
        AudioServiceRepeatMode.none,
      );
    });
  });

  test('resume in the car is off by default and remembered', () {
    expect(resumeOnCarConnect.value, isFalse);
    setResumeOnCarConnect(true);
    expect(Hive.box('settings').get('ondeaResumeOnCar'), isTrue);
    setResumeOnCarConnect(false);
  });
}
