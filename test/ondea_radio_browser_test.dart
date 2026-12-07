// Radio Browser client: JSON validation, mirror fallback, cache and click
// reports, all against fake answers (no network).

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_cache.dart';
import 'package:musify/ongaku/radio/radio_station.dart';

const _uuidA = '96062a7b-0601-11e8-ae97-52543be04c81';
const _uuidB = '9617a958-0601-11e8-ae97-52543be04c81';
const _uuidC = 'a1b2c3d4-0000-4000-8000-000000000001';

Map<String, Object?> _station({
  String uuid = _uuidA,
  Object? name = 'FIP',
  Object? url = 'http://icecast.radiofrance.fr/fip-hifi.aac',
  Object? urlResolved = 'https://icecast.radiofrance.fr/fip-hifi.aac',
  Object? favicon = 'https://www.radiofrance.fr/fip.png',
  Object? tags = 'jazz,eclectic,Jazz,  world ',
  Object? countryCode = 'FR',
  Object? bitrate = 192,
  Object? lastCheckOk = 1,
}) => {
  'changeuuid': '00000000-0000-0000-0000-000000000000',
  'stationuuid': uuid,
  'name': name,
  'url': url,
  'url_resolved': urlResolved,
  'homepage': 'https://www.radiofrance.fr/fip',
  'favicon': favicon,
  'tags': tags,
  'country': 'France',
  'countrycode': countryCode,
  'language': 'french,english',
  'votes': 4321,
  'codec': 'AAC',
  'bitrate': bitrate,
  'hls': 0,
  'lastcheckok': lastCheckOk,
  'clickcount': 987,
};

http.Response _json(Object body, {int status = 200}) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

RadioBrowserClient _client(
  Future<http.Response> Function(http.Request request) handler, {
  List<String> discovered = const [],
  RadioCache? cache,
  DateTime Function()? clock,
}) => RadioBrowserClient(
  client: MockClient(handler),
  discoverHosts: () async => discovered,
  cache: cache,
  random: Random(1),
  clock: clock,
  requestTimeout: const Duration(milliseconds: 200),
);

void main() {
  group('station validation', () {
    test('reads a well formed station, HTTPS stream first', () {
      final station = WorldStation.fromRadioBrowser(_station())!;
      expect(station.id, 'rb_$_uuidA');
      expect(station.uuid, _uuidA);
      expect(station.name, 'FIP');
      expect(station.streamUrl, 'https://icecast.radiofrance.fr/fip-hifi.aac');
      expect(station.isPlainHttp, isFalse);
      expect(station.favicon, 'https://www.radiofrance.fr/fip.png');
      expect(station.tags, ['jazz', 'eclectic', 'world']);
      expect(station.genre, 'Jazz');
      expect(station.countryCode, 'FR');
      expect(station.language, 'french');
      expect(station.codec, 'AAC');
      expect(station.bitrate, 192);
      expect(station.votes, 4321);
      expect(station.clickCount, 987);
    });

    test('prefers the HTTPS address even when it is not the resolved one', () {
      final station = WorldStation.fromRadioBrowser(
        _station(
          url: 'https://stream.example.org/live.mp3',
          urlResolved: 'http://10.0.0.1:8000/live.mp3',
        ),
      )!;
      expect(station.streamUrl, 'https://stream.example.org/live.mp3');
    });

    test('keeps a plain HTTP stream when there is nothing else', () {
      final station = WorldStation.fromRadioBrowser(
        _station(
          url: 'http://radio.example.org:8000/stream',
          urlResolved: 'http://radio.example.org:8000/stream',
        ),
      )!;
      expect(station.streamUrl, 'http://radio.example.org:8000/stream');
      expect(station.isPlainHttp, isTrue);
    });

    test('never plays a playlist file, HLS is fine', () {
      expect(
        WorldStation.fromRadioBrowser(
          _station(
            url: 'https://example.org/listen.pls',
            urlResolved: 'https://example.org/listen.m3u',
          ),
        ),
        isNull,
      );
      expect(
        WorldStation.fromRadioBrowser(
          _station(url: '', urlResolved: 'https://example.org/live.m3u8'),
        )?.streamUrl,
        'https://example.org/live.m3u8',
      );
    });

    test('rejects malformed stations', () {
      expect(WorldStation.fromRadioBrowser('station'), isNull);
      expect(WorldStation.fromRadioBrowser(_station(uuid: 'nope')), isNull);
      expect(WorldStation.fromRadioBrowser(_station(name: '  ')), isNull);
      expect(WorldStation.fromRadioBrowser(_station(name: 42)), isNull);
      expect(WorldStation.fromRadioBrowser(_station(lastCheckOk: 0)), isNull);
      for (final bad in [
        'ftp://example.org/stream',
        'javascript:alert(1)',
        'https://user:secret@example.org/stream',
        '//example.org/stream',
        'https://exa mple.org/stream',
        42,
        null,
      ]) {
        expect(
          WorldStation.fromRadioBrowser(_station(url: bad, urlResolved: bad)),
          isNull,
          reason: '$bad',
        );
      }
    });

    test('cleans text and drops unsafe fields', () {
      final station = WorldStation.fromRadioBrowser(
        _station(
          name: '  Radio\u0000 \u202Eevil\n  Name  ',
          favicon: 'http://example.org/logo.png',
          countryCode: 'France',
          bitrate: -5,
          tags: List.filled(3, 'x'),
        ),
      )!;
      expect(station.name, 'Radio evil Name');
      expect(station.favicon, isNull, reason: 'logos must be HTTPS');
      expect(station.countryCode, isNull);
      expect(station.bitrate, 0);
      expect(station.tags, isEmpty, reason: 'tags must be a string');

      final long = WorldStation.fromRadioBrowser(
        _station(name: 'a' * 500, bitrate: '320', tags: 'a,b,c,d,e,f,g,h,i,j'),
      )!;
      expect(long.name.length, 120);
      expect(long.bitrate, 320);
      expect(long.tags.length, 8);
    });

    test('a list answer must be an array; bad entries and duplicates go', () {
      expect(() => parseStationList({'stations': []}), throwsFormatException);
      final list = parseStationList([
        _station(),
        _station(uuid: _uuidB), // same name and country: a duplicate
        _station(uuid: _uuidC, name: 'TSF Jazz'),
        {'stationuuid': _uuidB},
        'junk',
      ]);
      expect(list.map((s) => s.name), ['FIP', 'TSF Jazz']);
    });

    test('cache form round trips and is validated again', () {
      final station = WorldStation.fromRadioBrowser(_station())!;
      final back = WorldStation.fromJson(
        jsonDecode(jsonEncode(station.toJson())),
      )!;
      expect(back.id, station.id);
      expect(back.streamUrl, station.streamUrl);
      expect(back.tags, station.tags);
      expect(back.bitrate, station.bitrate);
      expect(
        WorldStation.fromJson({...station.toJson(), 'uuid': _uuidB}),
        isNull,
        reason: 'id and uuid must agree',
      );
      expect(
        WorldStation.fromJson({...station.toJson(), 'url': 'file:///etc'}),
        isNull,
      );
    });

    test('countries and flags', () {
      expect(countryFlag('FR'), '\u{1F1EB}\u{1F1F7}');
      expect(countryFlag('france'), '');
      expect(
        RadioCountry.fromRadioBrowser({
          'name': 'Japan',
          'iso_3166_1': 'JP',
          'stationcount': 120,
        })?.code,
        'JP',
      );
      expect(
        RadioCountry.fromRadioBrowser({'name': 'X', 'iso_3166_1': 'XYZ'}),
        isNull,
      );
    });
  });

  group('servers', () {
    test('discovered names are checked, known servers follow', () async {
      final client = _client(
        (_) async => _json([]),
        discovered: ['DE1.api.radio-browser.info', 'evil.example.com'],
      );
      final hosts = await client.hosts();
      expect(hosts.first, 'de1.api.radio-browser.info');
      expect(hosts, isNot(contains('evil.example.com')));
      expect(hosts.toSet(), {
        ...radioBrowserFallbackHosts,
        radioBrowserRoundRobinHost,
      });
      expect(hosts.last, radioBrowserRoundRobinHost);
    });

    test('a failing server is skipped, the good one is kept', () async {
      final asked = <String>[];
      final client = _client(
        (request) async {
          asked.add(request.url.host);
          expect(request.url.scheme, 'https');
          expect(request.headers['User-Agent'], 'Ondea/2.0');
          return switch (request.url.host) {
            'de1.api.radio-browser.info' => http.Response('oops', 503),
            'de2.api.radio-browser.info' => http.Response('<html>', 200),
            _ => _json([_station()]),
          };
        },
        discovered: [
          'de1.api.radio-browser.info',
          'de2.api.radio-browser.info',
        ],
      );
      // Discovered servers are shuffled: put the two bad ones first.
      final hosts = await client.hosts();
      hosts
        ..removeWhere((h) => h.startsWith('de1') || h.startsWith('de2'))
        ..insertAll(0, [
          'de1.api.radio-browser.info',
          'de2.api.radio-browser.info',
        ]);

      final stations = await client.top(limit: 10);
      expect(stations.single.name, 'FIP');
      expect(asked.take(2), [
        'de1.api.radio-browser.info',
        'de2.api.radio-browser.info',
      ]);
      final good = asked.last;
      expect(client.currentHost, good);

      asked.clear();
      await client.search('fip');
      expect(asked, [good], reason: 'the server that answered goes first');
    });

    test('a server that hangs times out', () async {
      final client = _client((request) async {
        if (request.url.host == 'de1.api.radio-browser.info') {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        return _json([_station()]);
      }, discovered: ['de1.api.radio-browser.info']);
      (await client.hosts())
        ..remove('de1.api.radio-browser.info')
        ..insert(0, 'de1.api.radio-browser.info');
      final watch = Stopwatch()..start();
      expect(await client.byCountry('fr'), hasLength(1));
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('gives up after a few servers', () async {
      var calls = 0;
      final client = _client((_) async {
        calls++;
        throw http.ClientException('offline');
      });
      await expectLater(
        client.byTag('jazz'),
        throwsA(isA<RadioBrowserException>()),
      );
      expect(calls, client.maxAttempts);
    });

    test('query parameters', () async {
      final urls = <Uri>[];
      final client = _client((request) async {
        urls.add(request.url);
        return _json([]);
      });
      await client.byCountry('fr', limit: 20);
      await client.byTag(' Hip Hop ', countryCode: 'be');
      await client.search('rock & roll');
      await client.byUuids([_uuidB, 'bad', _uuidA.toUpperCase()]);
      expect(urls[0].path, '/json/stations/bycountrycodeexact/FR');
      expect(urls[0].queryParameters, {
        'order': 'clickcount',
        'reverse': 'true',
        'hidebroken': 'true',
        'limit': '20',
      });
      expect(urls[1].queryParameters['tag'], 'hip hop');
      expect(urls[1].queryParameters['tagExact'], 'true');
      expect(urls[1].queryParameters['countrycode'], 'BE');
      expect(urls[2].queryParameters['name'], 'rock & roll');
      expect(urls[3].queryParameters['uuids'], '$_uuidA,$_uuidB');
      expect(await client.byCountry('France'), isEmpty);
      expect(urls, hasLength(4), reason: 'an invalid code asks nothing');
    });
  });

  group('cache', () {
    test(
      'fresh answers come from the cache, stale ones when offline',
      () async {
        var now = DateTime(2026, 12, 7, 12);
        var online = true;
        var calls = 0;
        final client = _client(
          (_) async {
            calls++;
            if (!online) throw http.ClientException('offline');
            return _json([_station()]);
          },
          cache: MemoryRadioCache(),
          clock: () => now,
        );

        expect(await client.byCountry('FR'), hasLength(1));
        expect(calls, 1);
        expect(await client.byCountry('FR'), hasLength(1));
        expect(calls, 1, reason: 'served from the cache');

        now = now.add(const Duration(days: 2));
        online = false;
        expect(
          (await client.byCountry('FR')).single.name,
          'FIP',
          reason: 'old answer shown without network',
        );
        expect(calls, greaterThan(1));

        await expectLater(
          client.byCountry('JP'),
          throwsA(isA<RadioBrowserException>()),
          reason: 'nothing cached for this one',
        );
      },
    );

    test('a tampered cache entry is validated again', () async {
      final cache = MemoryRadioCache();
      final client = _client(
        (_) async => throw http.ClientException('offline'),
        cache: cache,
      );
      await cache.write(
        '/json/stations/search?hidebroken=true&limit=60&order=clickcount&reverse=true',
        [
          {
            'id': 'rb_$_uuidA',
            'uuid': _uuidA,
            'name': 'ok',
            'url': 'https://a.example/s',
          },
          {'id': 'x', 'name': 'bad', 'url': 'javascript:1'},
        ],
        DateTime.now(),
      );
      expect((await client.top()).map((s) => s.name), ['ok']);
    });

    test('countries are sorted and deduplicated', () async {
      final client = _client(
        (_) async => _json([
          {'name': 'Germany', 'iso_3166_1': 'DE', 'stationcount': 3000},
          {'name': 'France', 'iso_3166_1': 'FR', 'stationcount': 2000},
          {
            'name': 'The French Republic',
            'iso_3166_1': 'FR',
            'stationcount': 3,
          },
          {'name': 'Nowhere', 'iso_3166_1': 'ZZZ', 'stationcount': 3},
        ]),
        cache: MemoryRadioCache(),
      );
      final countries = await client.countries();
      expect(countries.map((c) => c.code), ['FR', 'DE']);
      expect(countries.first.name, 'France');
    });
  });

  test('a click is reported for a valid uuid only', () async {
    final paths = <String>[];
    final client = _client((request) async {
      paths.add(request.url.path);
      return _json({'ok': true, 'message': 'retrieved station url'});
    });
    expect(await client.reportClick(_uuidA), isTrue);
    expect(await client.reportClick('../stations'), isFalse);
    expect(paths, ['/json/url/$_uuidA']);

    final failing = _client((_) async => http.Response('', 500));
    expect(await failing.reportClick(_uuidA), isFalse);
  });
}
