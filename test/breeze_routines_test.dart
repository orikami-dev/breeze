// Breeze 2.5 « Commandes vocales et routines »: the breeze:// links (valid,
// hostile, oversized, unknown), what the app does with them, the playlist
// shortcuts, the Android declarations, and the page in French (130 % text,
// 344 dp cover screen). Captures (skipped in a normal run):
//
//   flutter test test/breeze_routines_test.dart \
//     --plain-name 'Breeze 2.5, routines captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/routines-shots
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/android/auto_voice_search.dart';
import 'package:musify/ongaku/android/widget_shortcuts.dart';
import 'package:musify/ongaku/l10n/routines_strings.dart';
import 'package:musify/ongaku/routines/routine_links.dart';
import 'package:musify/ongaku/routines/routine_runner.dart';
import 'package:musify/ongaku/routines/routine_shortcuts.dart';
import 'package:musify/ongaku/routines/routines_page.dart';
import 'package:musify/ongaku/routines/voice_best_result.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:xml/xml.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/routines-shots',
);
const _android = 'http://schemas.android.com/apk/res/android';

class _Calls {
  final shortcuts = <BreezeWidgetShortcut>[];
  final playlists = <String>[];
  final controls = <BreezeControl>[];
  final sleeps = <Duration>[];
  final searches = <(String, Map<String, dynamic>)>[];

  BreezeLinkActions get actions => BreezeLinkActions(
    shortcut: (s) async => shortcuts.add(s),
    playPlaylist: (ref) async {
      playlists.add(ref);
      return true;
    },
    control: (c) async => controls.add(c),
    sleep: (d) async => sleeps.add(d),
    search: (q, e) async => searches.add((q, e)),
  );

  int get total =>
      shortcuts.length +
      playlists.length +
      controls.length +
      sleeps.length +
      searches.length;
}

Map<String, Object> _playlist(String id, String title, List<String> songs) => {
  'ytid': id,
  'title': title,
  'list': [
    for (final s in songs) {'ytid': s, 'title': s},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('links', () {
    test('every listed link reads back as itself', () {
      for (final link in breezeListedLinks) {
        expect(parseBreezeLink(link.uri), link, reason: link.uri);
      }
      expect(breezeListedLinks.map((l) => l.uri), [
        'breeze://play/favorites',
        'breeze://play/mix',
        'breeze://play/offline',
        'breeze://control/play',
        'breeze://control/pause',
        'breeze://control/next',
        'breeze://control/previous',
        'breeze://sleep/30',
      ]);
    });

    test('a playlist by name or id, encoded or not', () {
      expect(
        parseBreezeLink('breeze://play/playlist/Road%20Trip%20%C3%A9t%C3%A9'),
        const BreezePlaylistLink('Road Trip été'),
      );
      expect(
        parseBreezeLink('breeze://play/playlist/Road Trip'),
        const BreezePlaylistLink('Road Trip'),
      );
      expect(
        parseBreezeLink('breeze://play/playlist/PLx_12-ab'),
        const BreezePlaylistLink('PLx_12-ab'),
      );
      const odd = BreezePlaylistLink('Rock & Roll / 80s ?#');
      expect(parseBreezeLink(odd.uri), odd);
      // A query or a fragment is ignored.
      expect(
        parseBreezeLink('breeze://control/pause?x=1#y'),
        const BreezeControlLink(BreezeControl.pause),
      );
      expect(
        parseBreezeLink('  breeze://play/mix/  '),
        const BreezePlayLink(BreezePlayTarget.mix),
      );
    });

    test('sleep minutes are checked and capped', () {
      expect(parseBreezeLink('breeze://sleep/1'), const BreezeSleepLink(1));
      expect(parseBreezeLink('breeze://sleep/90'), const BreezeSleepLink(90));
      expect(
        parseBreezeLink('breeze://sleep/600'),
        const BreezeSleepLink(breezeSleepMaxMinutes),
      );
      expect(
        parseBreezeLink('breeze://sleep/9999'),
        const BreezeSleepLink(breezeSleepMaxMinutes),
      );
      for (final bad in [
        'breeze://sleep/0',
        'breeze://sleep/-5',
        'breeze://sleep/99999',
        'breeze://sleep/12abc',
        'breeze://sleep/1e3',
        'breeze://sleep/0x10',
        'breeze://sleep/',
        'breeze://sleep/30/30',
        'breeze://sleep/３０',
      ]) {
        expect(parseBreezeLink(bad), isNull, reason: bad);
      }
    });

    test('hostile, unknown and oversized links are ignored', () {
      for (final bad in <String?>[
        null,
        '',
        'breeze:',
        'breeze://',
        'breeze://play',
        'breeze://play/',
        'breeze://play/everything',
        'breeze://play/favorites/now',
        'breeze://play/playlist',
        'breeze://play/playlist/',
        'breeze://play/playlist/%20%20',
        'breeze://play/playlist/a/b',
        'breeze://play/playlist/%E0%A4%A',
        'breeze://play/playlist/%00evil',
        'breeze://play/playlist/line%0Abreak',
        'breeze://control/stop',
        'breeze://control/delete',
        'breeze://control',
        'breeze://settings/reset',
        'breeze://download/all',
        'breeze://user:secret@play/favorites',
        'breeze://play:8080/favorites',
        'https://play/favorites',
        'http://breeze/play/favorites',
        'javascript:alert(1)//breeze://play/mix',
        'intent://play/mix#Intent;scheme=breeze;end',
        'file:///sdcard/breeze/play/mix',
        'breeze://play/..%2F..%2Fmix',
        'breeze://play/favorites\u0000',
        'breeze://play/fav\norites',
        'musify://playlist/custom/x',
      ]) {
        expect(parseBreezeLink(bad), isNull, reason: '$bad');
      }
      final long = 'breeze://play/playlist/${'a' * 300}';
      expect(parseBreezeLink(long), isNull);
      expect(
        parseBreezeLink(
          'breeze://play/playlist/${'a' * (breezeLinkMaxRef + 1)}',
        ),
        isNull,
      );
      expect(
        parseBreezeLink('breeze://play/playlist/${'a' * breezeLinkMaxRef}'),
        isA<BreezePlaylistLink>(),
      );
    });

    test('« play from search »: query and known extras only, cut short', () {
      final request = parseBreezeSearch(
        jsonEncode({
          'query': '  Daft Punk sur Breeze ',
          'extras': {
            'android.intent.extra.focus': 'vnd.android.cursor.item/artist',
            'android.intent.extra.artist': 'Daft Punk',
            'android.intent.extra.album': 42,
            'evil': 'x',
          },
          'other': 'ignored',
        }),
      )!;
      expect(request.query, 'Daft Punk sur Breeze');
      expect(request.extras, {
        'android.intent.extra.focus': 'vnd.android.cursor.item/artist',
        'android.intent.extra.artist': 'Daft Punk',
      });
      // The app's voice search reads it as the car does.
      final query = VoiceQuery.parse(request.query, request.extras);
      expect(query.text, 'daft punk');
      expect(query.focus, VoiceFocus.artist);
      expect(query.artist, 'daft punk');

      expect(
        parseBreezeSearch(jsonEncode({'query': 'x' * 500}))!.query.length,
        breezeSearchMaxLength,
      );
      expect(parseBreezeSearch(jsonEncode({}))!.query, '');
      for (final bad in [null, '', 'not json', '[1,2]', '"text"', 'x' * 5000]) {
        expect(parseBreezeSearch(bad), isNull, reason: '$bad');
      }
      expect(
        parseBreezeSearch(jsonEncode({'query': 'a\u0000b\nc'}))!.query,
        'a b c',
      );
    });

    test('the playlist a link names: id first, then the name', () {
      final playlists = <Map>[
        _playlist('PL1', 'Été 2024', ['a']),
        _playlist('Road Trip', 'Autre', ['b']),
        _playlist('PL3', 'Road Trip', ['c']),
      ];
      expect(breezeFindPlaylist(playlists, 'PL1')!['ytid'], 'PL1');
      expect(breezeFindPlaylist(playlists, 'ete 2024!')!['ytid'], 'PL1');
      expect(breezeFindPlaylist(playlists, 'Road Trip')!['ytid'], 'Road Trip');
      expect(breezeFindPlaylist(playlists, 'road   trip')!['ytid'], 'PL3');
      expect(breezeFindPlaylist(playlists, 'Jazz'), isNull);
      expect(breezeFindPlaylist(playlists, '  '), isNull);
    });
  });

  group('what the app does', () {
    late _Calls calls;
    late BreezeLinkActions saved;

    setUp(() {
      calls = _Calls();
      saved = breezeLinkActions;
      breezeLinkActions = calls.actions;
    });

    tearDown(() => breezeLinkActions = saved);

    test('links left by BreezeLinks.kt reach the player', () async {
      expect(await breezeRunLaunchLink('link:breeze://play/favorites'), isTrue);
      expect(await breezeRunLaunchLink('link:breeze://play/mix'), isTrue);
      expect(await breezeRunLaunchLink('link:breeze://play/offline'), isTrue);
      expect(calls.shortcuts, [
        BreezeWidgetShortcut.favorites,
        BreezeWidgetShortcut.dailyMix,
        BreezeWidgetShortcut.offlineRadio,
      ]);
      await breezeRunLaunchLink('link:breeze://play/playlist/Road%20Trip');
      expect(calls.playlists, ['Road Trip']);
      await breezeRunLaunchLink('link:breeze://control/next');
      expect(calls.controls, [BreezeControl.next]);
      await breezeRunLaunchLink('link:breeze://sleep/45');
      await breezeRunLaunchLink('link:breeze://sleep/5000');
      expect(calls.sleeps, [
        const Duration(minutes: 45),
        const Duration(minutes: breezeSleepMaxMinutes),
      ]);
    });

    test('« play from search » goes to the voice search', () async {
      final action =
          'search:${jsonEncode({
            'query': 'la playlist road trip',
            'extras': {'android.intent.extra.playlist': 'road trip'},
          })}';
      expect(await breezeRunLaunchLink(action), isTrue);
      expect(calls.searches.single.$1, 'la playlist road trip');
      expect(calls.searches.single.$2, {
        'android.intent.extra.playlist': 'road trip',
      });
      // An empty request still resumes (the voice search's own rule).
      await breezeRunLaunchLink('search:{}');
      expect(calls.searches.last.$1, '');
    });

    test('other launch actions are left to the widget code; bad links do '
        'nothing', () async {
      expect(await breezeRunLaunchLink('play'), isFalse);
      expect(await breezeRunLaunchLink('mix'), isFalse);
      expect(await breezeRunLaunchLink('favorites'), isFalse);
      for (final bad in [
        'link:',
        'link:breeze://control/stop',
        'link:https://example.com',
        'link:breeze://sleep/0',
        'search:not json',
        'search:[]',
      ]) {
        expect(await breezeRunLaunchLink(bad), isTrue, reason: bad);
      }
      expect(calls.total, 0);
    });

    test('a failing action is caught', () async {
      breezeLinkActions = BreezeLinkActions(
        shortcut: (_) => throw StateError('no player'),
        playPlaylist: (_) async => false,
        control: (_) async {},
        sleep: (_) async {},
        search: (_, __) async {},
      );
      expect(await breezeRunLaunchLink('link:breeze://play/mix'), isTrue);
    });
  });

  group('« Mets X sur Breeze »: the unified search', () {
    Map<String, String> song(String id, String title, String artist) => {
      'ytid': id,
      'title': title,
      'artist': artist,
    };
    late List<String> asked;
    OndeaSearchSources sources({
      List<Map> online = const [],
      List<Map> phone = const [],
      List<Map>? servers,
      bool failOnline = false,
    }) => OndeaSearchSources(
      songs: (q) async {
        asked.add('songs:$q');
        if (failOnline) throw const SocketException('offline');
        return online;
      },
      artists: (_) async => const [],
      albums: (_) async => const [],
      playlists: (_) async => const [],
      radios: (_, {online = true}) async => const [],
      phone: (_) => phone,
      suggestions: (_) async => const [],
      servers: servers == null
          ? null
          : (q) async {
              asked.add('servers:$q');
              return servers;
            },
      serversAvailable: () => servers != null,
    );

    setUp(() => asked = []);

    test('the exact song of the library plays without asking online', () async {
      final library = [
        song('l1', 'Get Lucky', 'Daft Punk'),
        song('l2', 'Lose Yourself to Dance', 'Daft Punk'),
      ];
      final songs = await breezeVoiceSongs(
        'get lucky',
        library: library,
        online: true,
        sources: sources(online: [song('y1', 'Get Lucky (Remix)', 'X')]),
      );
      expect(songs.first['ytid'], 'l1');
      expect(asked, isEmpty);
    });

    test('online songs when they match better; the best first', () async {
      final songs = await breezeVoiceSongs(
        'one more time',
        library: [song('l1', 'One', 'Metallica')],
        online: true,
        sources: sources(
          online: [
            song('y1', 'One More Time', 'Daft Punk'),
            song('y2', 'Aerodynamic', 'Daft Punk'),
            song('y1', 'One More Time', 'Daft Punk'),
          ],
        ),
      );
      expect(songs.map((s) => s['ytid']), ['y1', 'y2']);
      expect(asked, ['songs:one more time']);
    });

    test(
      '"artist title" matches; servers and files of the phone count',
      () async {
        final songs = await breezeVoiceSongs(
          'daft punk around the world',
          library: const [],
          online: true,
          sources: sources(
            online: [song('y1', 'Around the World (Live)', 'Daft Punk')],
            servers: [song('s1', 'Around the World', 'Daft Punk')],
          ),
        );
        expect(songs.first['ytid'], 's1');
        expect(asked, contains('servers:daft punk around the world'));

        final phone = await breezeVoiceSongs(
          'kaze',
          library: const [],
          online: false,
          sources: sources(phone: [song('p1', 'Kaze', 'Ame')]),
        );
        expect(phone.single['ytid'], 'p1');
      },
    );

    test(
      'offline or failing sources: the library only, never a throw',
      () async {
        final library = [song('l1', 'Yume no Kaze', 'Ame')];
        expect(
          (await breezeVoiceSongs(
            'kaze',
            library: library,
            online: false,
            sources: sources(online: [song('y1', 'Kaze', 'X')]),
          )).single['ytid'],
          'l1',
        );
        expect(asked, isEmpty);
        expect(
          (await breezeVoiceSongs(
            'kaze',
            library: library,
            online: true,
            sources: sources(failOnline: true),
          )).single['ytid'],
          'l1',
        );
        expect(
          await breezeVoiceSongs(
            'nothing here',
            library: library,
            online: true,
            sources: sources(),
          ),
          isEmpty,
        );
        expect(
          await breezeVoiceSongs('  ', library: library, online: true),
          isEmpty,
        );
      },
    );

    test('no good match: the online order, capped', () async {
      final songs = await breezeVoiceSongs(
        'chill',
        library: const [],
        online: true,
        sources: sources(
          online: [for (var i = 0; i < 80; i++) song('y$i', 'Song $i', 'X')],
        ),
      );
      expect(songs.first['ytid'], 'y0');
      expect(songs, hasLength(breezeVoiceMaxSongs));
    });
  });

  group('playlist shortcuts', () {
    final recent = [
      for (final id in ['c1', 'c2', 'b1', 'c3', 'a1']) {'ytid': id},
    ];
    final custom = [
      _playlist('A', 'Alpha', ['a1']),
      _playlist('B', 'Bravo', ['b1']),
      _playlist('C', 'Une playlist au nom vraiment très long', ['c1', 'c2']),
      _playlist('D', 'Delta', ['zz']),
      _playlist('E', 'Echo', ['c3']),
      _playlist('F', '   ', ['c1']),
    ];

    test('the playlists heard most, four at most, short labels', () {
      final specs = breezePlaylistShortcuts(
        recent: recent,
        customPlaylists: custom,
        likedPlaylists: const [],
      );
      expect(specs, hasLength(breezeMaxPlaylistShortcuts));
      expect(specs.first.label, 'Une playlist au nom vrai…');
      expect(specs.first.label.length, lessThanOrEqualTo(25));
      expect(specs.map((s) => s.uri).toList(), [
        'breeze://play/playlist/C',
        'breeze://play/playlist/B',
        'breeze://play/playlist/E',
        'breeze://play/playlist/A',
      ]);
      for (final spec in specs) {
        expect(spec.id, matches(RegExp(r'^breeze_pl_[0-9a-f]{16}$')));
        expect(parseBreezeLink(spec.uri), isA<BreezePlaylistLink>());
      }
      // Stable: the same playlist keeps its id (a pinned shortcut works).
      final again = breezePlaylistShortcuts(
        recent: recent.reversed.toList(),
        customPlaylists: custom,
        likedPlaylists: const [],
      );
      final byUri = {for (final s in again) s.uri: s.id};
      for (final spec in specs) {
        if (byUri.containsKey(spec.uri)) expect(byUri[spec.uri], spec.id);
      }
      expect(
        breezePlaylistShortcuts(
          recent: const [],
          customPlaylists: const [],
          likedPlaylists: const [],
        ),
        isEmpty,
      );
    });

    test('sent to Android only when they change', () async {
      final sent = <Object?>[];
      final channel = breezeRoutinesChannel;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            sent.add(call.arguments);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        breezeResetRoutineShortcuts();
      });
      breezeResetRoutineShortcuts();
      await breezePublishRoutineShortcuts();
      await breezePublishRoutineShortcuts();
      expect(sent, hasLength(1));
      expect(sent.single, isA<List>());
    });
  });

  group('Android declarations', () {
    XmlDocument xml(String path) =>
        XmlDocument.parse(File(path).readAsStringSync());

    test('the link activity: exported for links and « play from search » '
        'only, never from a web page', () {
      final manifest = xml(
        'packages/ongaku_android/android/src/main/AndroidManifest.xml',
      );
      final activity = manifest
          .findAllElements('activity')
          .singleWhere(
            (a) =>
                a.getAttribute('name', namespace: _android) ==
                'dev.orikami.breeze.platform.BreezeLinkActivity',
          );
      String? attr(String name) =>
          activity.getAttribute(name, namespace: _android);
      expect(attr('exported'), 'true');
      expect(attr('theme'), '@android:style/Theme.NoDisplay');
      expect(attr('noHistory'), 'true');
      expect(attr('excludeFromRecents'), 'true');
      expect(activity.findAllElements('meta-data'), isEmpty);
      final filters = activity.findElements('intent-filter').toList();
      expect(filters, hasLength(2));
      final actions = [
        for (final f in filters)
          f
              .findElements('action')
              .single
              .getAttribute('name', namespace: _android),
      ];
      expect(actions, [
        'android.intent.action.VIEW',
        'android.media.action.MEDIA_PLAY_FROM_SEARCH',
      ]);
      final categories = {
        for (final c in activity.findAllElements('category'))
          c.getAttribute('name', namespace: _android),
      };
      expect(categories, {'android.intent.category.DEFAULT'});
      final data = filters.first.findElements('data').toList();
      expect(
        {
          for (final d in data)
            if (d.getAttribute('scheme', namespace: _android) != null)
              d.getAttribute('scheme', namespace: _android),
        },
        {'breeze'},
      );
      expect(
        {
          for (final d in data)
            if (d.getAttribute('host', namespace: _android) != null)
              d.getAttribute('host', namespace: _android),
        },
        {'play', 'control', 'sleep'},
      );
      // No new permission comes with it: only those of the floating lyrics
      // (2.4), the music alarm and the audio devices (2.5).
      expect(
        manifest
            .findAllElements('uses-permission')
            .map((p) => p.getAttribute('name', namespace: _android))
            .toSet(),
        {
          'android.permission.SYSTEM_ALERT_WINDOW',
          'android.permission.USE_EXACT_ALARM',
          'android.permission.SCHEDULE_EXACT_ALARM',
          'android.permission.RECEIVE_BOOT_COMPLETED',
          'android.permission.USE_FULL_SCREEN_INTENT',
          'android.permission.FOREGROUND_SERVICE',
          'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK',
          'android.permission.WAKE_LOCK',
          'android.permission.POST_NOTIFICATIONS',
          'android.permission.BLUETOOTH_CONNECT',
          'android.permission.BLUETOOTH',
        },
      );
    });

    test('the native side knows the same commands and extras', () {
      final kotlin = File(
        'packages/ongaku_android/android/src/main/kotlin/dev/orikami/breeze/'
        'platform/BreezeLinks.kt',
      ).readAsStringSync();
      for (final command in BreezeControl.values) {
        expect(kotlin, contains('"${command.segment}"'));
      }
      for (final host in ['play', 'control', 'sleep']) {
        expect(kotlin, contains('"$host" ->'));
      }
      expect(kotlin, contains('"$breezeLinkActionPrefix"'));
      expect(kotlin, contains('"$breezeSearchActionPrefix"'));
      expect(kotlin, contains('MAX_LINK = $breezeLinkMaxLength'));
      for (final name in [
        'FOCUS',
        'ARTIST',
        'ALBUM',
        'TITLE',
        'PLAYLIST',
        'GENRE',
      ]) {
        expect(kotlin, contains('MediaStore.EXTRA_MEDIA_$name'));
        expect(
          breezeSearchExtraKeys,
          contains('android.intent.extra.${name.toLowerCase()}'),
        );
      }
      // Only this app's own shortcuts are replaced.
      expect(kotlin, isNot(contains('setDynamicShortcuts')));
      expect(kotlin, isNot(contains('removeAllDynamicShortcuts')));
    });

    test('the four fixed app shortcuts open known links', () {
      final shortcuts = xml('android/app/src/main/res/xml/shortcuts.xml');
      final items = shortcuts.findAllElements('shortcut').toList();
      expect(items, hasLength(4));
      // The share sheet's target is still there.
      expect(shortcuts.findAllElements('share-target'), hasLength(1));
      final strings = xml(
        'packages/ongaku_android/android/src/main/res/values-fr/'
        'ongaku_android_strings.xml',
      );
      final fr = {
        for (final s in strings.findAllElements('string'))
          s.getAttribute('name'): s.innerText,
      };
      final labels = <String?>[];
      final uris = <String?>[];
      for (final item in items) {
        String? attr(String name) =>
            item.getAttribute(name, namespace: _android);
        final intent = item.findElements('intent').single;
        expect(
          intent.getAttribute('action', namespace: _android),
          'android.intent.action.VIEW',
        );
        final uri = intent.getAttribute('data', namespace: _android);
        expect(parseBreezeLink(uri), isNotNull, reason: uri);
        uris.add(uri);
        labels.add(
          fr[attr('shortcutShortLabel')!.replaceFirst('@string/', '')],
        );
        final icon = attr('icon')!.replaceFirst('@drawable/', '');
        for (final dir in ['drawable', 'drawable-anydpi-v26']) {
          expect(
            File('android/app/src/main/res/$dir/$icon.xml').existsSync(),
            isTrue,
            reason: '$dir/$icon',
          );
        }
      }
      expect(labels, ['Favoris', 'Mix du jour', 'Hors ligne', 'Reprendre']);
      expect(uris, [
        'breeze://play/favorites',
        'breeze://play/mix',
        'breeze://play/offline',
        'breeze://control/play',
      ]);
    });
  });

  group('the page', () {
    Future<void> show(
      WidgetTester tester, {
      Size size = const Size(390, 844),
      double text = 1,
      bool dark = true,
    }) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        _App(key: UniqueKey(), dark: dark, home: const BreezeRoutinesPage()),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists the links with « Copier », copies one', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await show(tester);
      expect(find.text('Routines'), findsOneWidget);
      expect(find.text('breeze://play/favorites'), findsOneWidget);
      expect(find.text('Favoris, lecture aléatoire'), findsOneWidget);
      await tester.tap(find.text('Copier').first);
      await tester.pumpAndSettle();
      expect(copied, ['breeze://play/favorites']);
      expect(find.text('Lien copié'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Modes et routines'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('breeze://play/playlist/Nom'), findsOneWidget);
      expect(find.textContaining('Assistant Google'), findsOneWidget);
      expect(find.textContaining('Tasker'), findsOneWidget);
      expect(find.text('Copier'), findsWidgets);
    });

    for (final (name, size, text) in [
      ('phone at 130 %', const Size(390, 844), 1.3),
      ('cover screen at 130 %', const Size(344, 882), 1.3),
      ('phone at 200 %', const Size(390, 844), 2.0),
    ]) {
      testWidgets('no overflow: $name', (tester) async {
        await show(tester, size: size, text: text);
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    test('every link has a French label', () {
      final fr = RoutinesStrings.forLanguage('fr');
      final labels = {
        for (final link in [
          ...breezeListedLinks,
          const BreezePlaylistLink('x'),
        ])
          fr.label(link),
      };
      expect(labels, hasLength(breezeListedLinks.length + 1));
      expect(fr.label(const BreezeSleepLink(30)), 'Minuteur de 30 min');
      expect(fr.title, 'Commandes vocales et routines');
      expect(fr.copy, 'Copier');
    });

    testWidgets('Breeze 2.5, routines captures', (tester) async {
      Directory(_outDir).createSync(recursive: true);
      for (final dark in [true, false]) {
        for (final (device, size) in [
          ('phone', const Size(390, 844)),
          ('fold', const Size(884, 1104)),
        ]) {
          await show(tester, size: size, dark: dark);
          await _capture(tester, 'routines-$device-${dark ? 'dark' : 'light'}');
          if (device == 'phone') {
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -3000),
            );
            await tester.pumpAndSettle();
            await _capture(
              tester,
              'routines-bas-$device-${dark ? 'dark' : 'light'}',
            );
          }
        }
      }
    }, skip: !_shots);
  });

  late Directory hiveDir;

  setUpAll(() async {
    if (_shots) await _loadFonts();
    hiveDir = await Directory.systemTemp.createTemp('breeze_routines');
    Hive.init(hiveDir.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });
}

class _App extends StatelessWidget {
  const _App({super.key, required this.home, this.dark = true});

  final Widget home;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    themes.brightness = dark ? Brightness.dark : Brightness.light;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    );
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.pump();
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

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
