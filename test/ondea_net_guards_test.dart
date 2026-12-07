import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/services/playlist_sharing.dart';

void main() {
  const hostileLinks = [
    'http://example.org/a.jpg',
    'file:///data/data/com.orikami.ongaku/files/hive.hive',
    '/data/user/0/com.orikami.ongaku/app_flutter/user.hive',
    'content://com.android.externalstorage.documents/x',
    'intent://x#Intent;scheme=https;end',
    'javascript:alert(1)',
    'data:image/png;base64,AAAA',
    'https://user:pass@example.org/a.jpg',
    'https:///a.jpg',
    'https://example.org/a b.jpg',
    '',
  ];

  test('only https addresses with a host pass', () {
    expect(ondeaHttpsUri('https://example.org/a.jpg')?.host, 'example.org');
    expect(ondeaHttpsUri(' https://example.org/a.jpg '), isNotNull);
    for (final link in hostileLinks) {
      expect(ondeaHttpsUri(link), isNull, reason: link);
      expect(ondeaSafeCoverUrl(link), isNull, reason: link);
    }
    expect(ondeaHttpsUri(42), isNull);
    expect(ondeaSafeCoverUrl(null), isNull);
  });

  group('shared playlist link', () {
    test("Musify's own link still works", () {
      final encoded = PlaylistSharingService.encodePlaylist({
        'title': 'Road trip',
        'image': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
        'list': [
          {'ytid': 'dQw4w9WgXcQ'},
          {'ytid': '-_abcDEF012'},
        ],
      });
      final decoded = json.decode(utf8.decode(base64Url.decode(encoded)));
      expect(ondeaSafeSharedPlaylist(decoded), {
        'title': 'Road trip',
        'image': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
        'source': 'user-created',
        'list': ['dQw4w9WgXcQ', '-_abcDEF012'],
      });
    });

    test('only a name, an https cover and video ids are kept', () {
      final playlist = ondeaSafeSharedPlaylist({
        'title': '\u202Eevil\u0000 name ',
        'image': 'file:///data/data/com.orikami.ongaku/files/user.hive',
        'ytid': 'customId-1-2',
        'source': 'youtube',
        'isAlbum': true,
        'list': [
          'dQw4w9WgXcQ',
          '../../files',
          'dQw4w9WgXcQ',
          42,
          {'ytid': 'x'},
          'a/b/c/d/e/f',
          'tooLongForAnId',
        ],
      })!;
      expect(playlist.keys, unorderedEquals(['title', 'source', 'list']));
      expect(playlist['title'], 'evil name');
      expect(playlist['source'], 'user-created');
      expect(playlist['list'], ['dQw4w9WgXcQ']);
    });

    test('a link that is not a playlist is refused', () {
      for (final decoded in [
        null,
        'text',
        [1, 2],
        {'list': <String>[]},
        {'title': 42, 'list': <String>[]},
        {'title': '  ', 'list': <String>[]},
        {'title': 'x', 'list': 'dQw4w9WgXcQ'},
      ]) {
        expect(ondeaSafeSharedPlaylist(decoded), isNull, reason: '$decoded');
      }
    });

    test('a huge link is cut down', () {
      final playlist = ondeaSafeSharedPlaylist({
        'title': 'x' * 5000,
        'list': [
          for (var i = 0; i < 5000; i++) 'a${i.toString().padLeft(10, '0')}',
        ],
      })!;
      expect(
        (playlist['title'] as String).length,
        ondeaSharedPlaylistMaxTitle,
      );
      expect(
        (playlist['list'] as List).length,
        ondeaSharedPlaylistMaxSongs,
      );
    });

    test('a hostile link gives no playlist', () async {
      final encoded = base64Url.encode(
        utf8.encode(json.encode({'title': 7, 'list': []})),
      );
      expect(
        await PlaylistSharingService.decodeAndExpandPlaylist(encoded),
        isNull,
      );
    });
  });

  group('playlist import requests', () {
    const short = Duration(milliseconds: 50);
    final uri = Uri.parse('https://api.deezer.com/playlist/1');

    test('a server that never answers is given up', () async {
      final never = Completer<http.StreamedResponse>();
      final client = timeLimitedImportClient(
        MockClient.streaming((request, _) => never.future),
        timeout: short,
      );
      await expectLater(client.get(uri), throwsA(isA<TimeoutException>()));
    });

    test('an answer that stops halfway is given up', () async {
      final body = StreamController<List<int>>()..add(utf8.encode('{"da'));
      addTearDown(body.close);
      final client = timeLimitedImportClient(
        MockClient.streaming(
          (request, _) async => http.StreamedResponse(body.stream, 200),
        ),
        timeout: short,
      );
      await expectLater(client.get(uri), throwsA(isA<TimeoutException>()));
    });

    test('a normal answer goes through unchanged', () async {
      final client = timeLimitedImportClient(
        MockClient((request) async => http.Response('{"title":"x"}', 200)),
        timeout: short,
      );
      final response = await client.get(uri);
      expect((response.statusCode, response.body), (200, '{"title":"x"}'));
    });
  });

  test('lyrics with an absurd offset still read', () {
    final lyrics = parseLrc(
      '[offset:99999999999999999999]\n[00:01.00]one\n[00:02.50]two',
    )!;
    expect(lyrics.lines.map((l) => l.text), ['one', 'two']);
    expect(lyrics.lines.first.time, const Duration(seconds: 1));
    expect(
      parseLrc('[offset:+500]\n[00:01.00]one')!.lines.first.time,
      const Duration(milliseconds: 500),
    );
  });
}
