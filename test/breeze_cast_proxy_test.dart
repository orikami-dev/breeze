// Breeze 3.0 « Diffuser »: the phone's relay for the TV. Its key, what it
// answers (and refuses), byte ranges, and an expired stream address
// fetched again. Everything on 127.0.0.1, no outside network.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/cast/cast_proxy.dart';

Future<(int, Map<String, String>, List<int>)> _get(
  String url, {
  String method = 'GET',
  String? range,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse(url));
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    final response = await request.close();
    final body = <int>[];
    await response.forEach(body.addAll);
    final headers = <String, String>{};
    response.headers.forEach((k, v) => headers[k] = v.join(','));
    return (response.statusCode, headers, body);
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('helpers', () {
    test('byte ranges', () {
      expect(parseByteRange(null, 100), isNull);
      expect(parseByteRange('bytes=0-', 100), (0, 99));
      expect(parseByteRange('bytes=10-19', 100), (10, 19));
      expect(parseByteRange('bytes=90-200', 100), (90, 99));
      expect(parseByteRange('bytes=-10', 100), (90, 99));
      expect(parseByteRange('bytes=100-', 100), (-1, -1));
      expect(parseByteRange('bytes=20-10', 100), (-1, -1));
      expect(parseByteRange('bytes=-0', 100), (-1, -1));
      expect(parseByteRange('bytes=0-1,5-6', 100), isNull);
      expect(parseByteRange('lines=1-2', 100), isNull);
      expect(parseByteRange('bytes=${'9' * 20}-', 100), (-1, -1));
    });

    test('content types', () {
      expect(castContentTypeForPath('/a/b.MP3'), 'audio/mpeg');
      expect(castContentTypeForPath('/a/b.m4a'), 'audio/mp4');
      expect(castContentTypeForPath('/a/b.flac'), 'audio/flac');
      expect(castContentTypeForPath('/a/cover.jpg'), 'image/jpeg');
      expect(
        castContentTypeForUrl(
          Uri.parse(
            'https://rr1.googlevideo.com/videoplayback?mime=audio%2Fwebm',
          ),
        ),
        'audio/webm',
      );
      // A mime parameter that is not a plain audio type is ignored.
      expect(
        castContentTypeForUrl(
          Uri.parse('https://x.example/a.m4a?mime=text%2Fhtml%3Cscript'),
        ),
        'audio/mp4',
      );
    });

    test('expiry of a stream address', () {
      expect(
        castUrlExpiry(Uri.parse('https://x/v?expire=1700000000')),
        DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
      );
      expect(castUrlExpiry(Uri.parse('https://x/v')), isNull);
      expect(castUrlExpiry(Uri.parse('https://x/v?expire=abc')), isNull);
    });

    test('the phone address on the device network', () {
      expect(
        pickLocalAddress([
          '10.0.0.5',
          '192.168.1.20',
          '100.64.0.1',
        ], '192.168.1.40'),
        '192.168.1.20',
      );
      expect(pickLocalAddress(['10.0.0.5'], '192.168.1.40'), '10.0.0.5');
      expect(
        pickLocalAddress(['100.64.0.1', '8.8.8.8'], '192.168.1.40'),
        isNull,
      );
    });
  });

  group('relay', () {
    late Directory dir;
    late File song;
    late CastProxy proxy;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('cast-proxy');
      song = File('${dir.path}/song.mp3')
        ..writeAsBytesSync(List.generate(1000, (i) => i % 256));
      proxy = CastProxy();
      await proxy.start('127.0.0.1');
    });

    tearDown(() async {
      await proxy.stop();
      await dir.delete(recursive: true);
    });

    test('serves a registered file, whole and in ranges', () async {
      final url = proxy.register(CastFileSource(song.path, 'audio/mpeg'));
      expect(url, startsWith('http://127.0.0.1:'));
      expect(proxy.key, hasLength(32));
      final (status, headers, body) = await _get(url);
      expect(status, 200);
      expect(body, hasLength(1000));
      expect(headers['content-type'], 'audio/mpeg');
      expect(headers['accept-ranges'], 'bytes');
      expect(headers['transfermode.dlna.org'], 'Streaming');

      final part = await _get(url, range: 'bytes=10-19');
      expect(part.$1, 206);
      expect(part.$3, List.generate(10, (i) => 10 + i));
      expect(part.$2['content-range'], 'bytes 10-19/1000');

      final head = await _get(url, method: 'HEAD');
      expect(head.$1, 200);
      expect(head.$3, isEmpty);

      final bad = await _get(url, range: 'bytes=5000-');
      expect(bad.$1, 416);
    });

    test('refuses a wrong key, unknown items, other methods', () async {
      final url = proxy.register(CastFileSource(song.path, 'audio/mpeg'));
      final wrongKey = url.replaceFirst(proxy.key, 'a' * 32);
      expect((await _get(wrongKey)).$1, 404);
      expect((await _get(url.replaceFirst(RegExp(r'/\d+$'), '/99'))).$1, 404);
      expect((await _get('$url/../../etc/passwd')).$1, 404);
      expect((await _get(url.replaceFirst(RegExp(r'/\d+$'), '/x'))).$1, 404);
      expect((await _get(url, method: 'POST')).$1, 405);
      expect(proxy.lookup('/${proxy.key}/1'), isNotNull);
      expect(proxy.lookup('/${proxy.key.substring(1)}x/1'), isNull);
      expect(proxy.lookup('//1'), isNull);
    });

    test('a new session has a new key; old addresses die', () async {
      final url = proxy.register(CastFileSource(song.path, 'audio/mpeg'));
      final oldKey = proxy.key;
      await proxy.stop();
      await proxy.start('127.0.0.1');
      expect(proxy.key, isNot(oldKey));
      expect(proxy.lookup('/$oldKey/1'), isNull);
      expect(() => _get(url), throwsA(anything));
    });

    test('keeps only the last few items', () {
      final first = proxy.register(CastFileSource(song.path, 'audio/mpeg'));
      for (var i = 0; i < CastProxy.maxItems; i++) {
        proxy.register(CastFileSource(song.path, 'audio/mpeg'));
      }
      final id = first.split('/').last;
      expect(proxy.lookup('/${proxy.key}/$id'), isNull);
    });

    test(
      'relays a stream with its headers, and refreshes an expired one',
      () async {
        final upstream = await HttpServer.bind('127.0.0.1', 0);
        final seen = <String?>[];
        upstream.listen((request) async {
          seen.add(request.headers.value('x-client'));
          if (request.uri.path == '/old') {
            request.response.statusCode = 403;
          } else {
            final range = request.headers.value('range');
            request.response
              ..statusCode = range == null ? 200 : 206
              ..headers.set('content-type', 'text/plain');
            if (range != null) {
              request.response.headers.set('content-range', 'bytes 0-4/11');
            }
            request.response.write(range == null ? 'hello world' : 'hello');
          }
          await request.response.close();
        });
        var refreshed = 0;
        final url = proxy.register(
          CastRemoteSource(
            Uri.parse('http://127.0.0.1:${upstream.port}/old'),
            'audio/mp4',
            headers: const {'x-client': 'phone'},
            refresh: () async {
              refreshed++;
              return Uri.parse('http://127.0.0.1:${upstream.port}/new');
            },
          ),
        );
        final (status, headers, body) = await _get(url);
        expect(status, 200);
        expect(utf8.decode(body), 'hello world');
        // The type is the song's, not whatever the server said.
        expect(headers['content-type'], 'audio/mp4');
        expect(refreshed, 1);
        expect(seen, ['phone', 'phone']);

        final part = await _get(url, range: 'bytes=0-4');
        expect(part.$1, 206);
        expect(utf8.decode(part.$3), 'hello');
        expect(part.$2['content-range'], 'bytes 0-4/11');
        expect(refreshed, 1); // the fresh address is kept
        await upstream.close(force: true);
      },
    );

    test('an upstream error is a bad gateway, not its body', () async {
      final upstream = await HttpServer.bind('127.0.0.1', 0);
      upstream.listen((request) async {
        request.response
          ..statusCode = 500
          ..write('secret error page');
        await request.response.close();
      });
      final url = proxy.register(
        CastRemoteSource(
          Uri.parse('http://127.0.0.1:${upstream.port}/x'),
          'audio/mp4',
        ),
      );
      final (status, _, body) = await _get(url);
      expect(status, 502);
      expect(utf8.decode(body), isNot(contains('secret')));
      await upstream.close(force: true);
    });
  });
}
