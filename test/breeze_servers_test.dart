// Breeze 2.1: Jellyfin and Subsonic servers (requests, parsers, addresses,
// storage of secrets, stream addresses). No real network.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/serveurs/jellyfin_client.dart';
import 'package:musify/ongaku/serveurs/server_art_proxy.dart';
import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';
import 'package:musify/ongaku/serveurs/server_source.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/serveurs/subsonic_client.dart';

const _info = ServerClientInfo(
  deviceId: '0123456789abcdef0123456789abcdef',
  device: 'Pixel, "Fold"',
  version: '2.1',
);

const _jellyfinServer = MusicServer(
  id: 'aaaaaaaaaaaa',
  kind: ServerKind.jellyfin,
  address: 'http://192.168.1.20:8096',
  username: 'alice',
  name: 'Maison',
  userId: 'f00dbabe',
);

const _subsonicServer = MusicServer(
  id: 'bbbbbbbbbbbb',
  kind: ServerKind.subsonic,
  address: 'https://music.example.org/navidrome',
  username: 'joe',
);

// From the OpenSubsonic documentation (Child).
const _subsonicChild = {
  'id': '082f435a363c32c57d5edb6a678a28d4',
  'parent': 'e8a0685e3f3ec6f251649af2b58b8617',
  'isDir': false,
  'title': '"polar expedition"',
  'album': 'Live at The Casbah - 2005-04-29',
  'artist': 'The New Deal',
  'track': 4,
  'year': 2005,
  'coverArt': 'mf-082f435a363c32c57d5edb6a678a28d4_6410b3ce',
  'size': 19866778,
  'contentType': 'audio/flac',
  'suffix': 'flac',
  'duration': 178,
  'bitRate': 880,
  'albumId': 'e8a0685e3f3ec6f251649af2b58b8617',
  'artistId': '97e0398acf63f9fb930d7d4ce209a52b',
  'type': 'music',
  'isVideo': false,
};

// A Jellyfin BaseItemDto of an audio track (fields of the OpenAPI schema).
const _jellyfinAudio = {
  'Name': 'Clair de lune',
  'Id': '1c7b3e2f9a8d4c6b8e2f1a3b5c7d9e0f',
  'Type': 'Audio',
  'RunTimeTicks': 3020000000,
  'Album': 'Suite bergamasque',
  'AlbumId': '9f8e7d6c5b4a39281706f5e4d3c2b1a0',
  'AlbumPrimaryImageTag': 'abc123',
  'AlbumArtist': 'Claude Debussy',
  'Artists': ['Claude Debussy', 'Alexis Weissenberg'],
  'ImageTags': <String, String>{},
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _ok(Map<String, Object?> body) => {
  'subsonic-response': {'status': 'ok', 'version': '1.16.1', ...body},
};

Future<List<InternetAddress>> _noLookup(String host) async => const [];

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_servers');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  group('Jellyfin requests', () {
    test('the Authorization header names the client and its token', () {
      expect(
        jellyfinAuthHeader(_info),
        'MediaBrowser Client="Breeze", Device="Pixel%2C%20%22Fold%22", '
        'DeviceId="0123456789abcdef0123456789abcdef", Version="2.1"',
      );
      expect(
        jellyfinAuthHeader(_info, token: 'tok'),
        endsWith(', Token="tok"'),
      );
    });

    test('login posts the password once and keeps the token', () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/System/Info/Public') {
          return _json({
            'LocalAddress': 'http://192.168.1.20:8096',
            'ServerName': 'Maison',
            'Version': '10.11.0',
            'ProductName': 'Jellyfin Server',
            'Id': 'e1b2',
          });
        }
        final body = jsonDecode(request.body) as Map;
        if (body['Pw'] != 'secret') return http.Response('', 401);
        return _json({
          'User': {'Name': 'alice', 'Id': 'f00dbabe'},
          'AccessToken': 'tok-123',
          'ServerId': 'e1b2',
        });
      });
      final login = await jellyfinLogin(
        ServerHttp(client: client, lookup: _noLookup),
        _info,
        Uri.parse('http://192.168.1.20:8096'),
        username: 'alice',
        password: 'secret',
      );
      expect(login.token, 'tok-123');
      expect(login.userId, 'f00dbabe');
      expect(login.name, 'Maison');
      final post = requests.last;
      expect(post.method, 'POST');
      expect(post.url.path, '/Users/AuthenticateByName');
      expect(post.headers['Authorization'], startsWith('MediaBrowser Client='));
      expect(post.headers['Authorization'], isNot(contains('Token=')));
      expect(jsonDecode(post.body), {'Username': 'alice', 'Pw': 'secret'});

      await expectLater(
        jellyfinLogin(
          ServerHttp(client: client, lookup: _noLookup),
          _info,
          Uri.parse('http://192.168.1.20:8096'),
          username: 'alice',
          password: 'wrong',
        ),
        throwsA(
          isA<ServerException>().having(
            (e) => e.failure,
            'failure',
            ServerFailure.wrongPassword,
          ),
        ),
      );
    });

    test('a web page is not a Jellyfin server', () {
      expect(parseJellyfinPublicInfo({'hello': 'world'}), isNull);
      expect(parseJellyfinPublicInfo('<html>'), isNull);
    });

    test('audio items become song maps of the server', () {
      final song = jellyfinSong(_jellyfinServer, _jellyfinAudio)!;
      expect(
        song['ytid'],
        'src:jellyfin:aaaaaaaaaaaa:1c7b3e2f9a8d4c6b8e2f1a3b5c7d9e0f',
      );
      expect(song['source'], 'jellyfin');
      expect(song['title'], 'Clair de lune');
      expect(song['artist'], 'Claude Debussy, Alexis Weissenberg');
      expect(song['album'], 'Suite bergamasque');
      expect(song['duration'], 302);
      expect(
        song['image'],
        'http://192.168.1.20:8096/Items/9f8e7d6c5b4a39281706f5e4d3c2b1a0/'
        'Images/Primary?fillWidth=500&fillHeight=500&quality=90&tag=abc123',
      );
      // Pictures need no token.
      expect('${song['image']}${song['lowResImage']}', isNot(contains('Key')));
      expect(
        jellyfinSong(_jellyfinServer, {'Id': '../x', 'Name': 'a'}),
        isNull,
      );
      expect(
        jellyfinSong(_jellyfinServer, {..._jellyfinAudio, 'Type': 'Video'}),
        isNull,
      );
    });

    test('albums, artists and list answers', () {
      final album = jellyfinAlbum(_jellyfinServer, {
        'Id': 'a1',
        'Name': 'Kind of Blue',
        'AlbumArtist': 'Miles Davis',
        'AlbumArtists': [
          {'Id': 'ar1', 'Name': 'Miles Davis'},
        ],
        'ProductionYear': 1959,
        'ImageTags': {'Primary': 't1'},
      })!;
      expect(album.artistId, 'ar1');
      expect(album.year, 1959);
      expect(album.image, contains('/Items/a1/Images/Primary'));
      expect(
        jellyfinItems({
          'Items': [1, {}, 'x'],
        }).length,
        1,
      );
      expect(jellyfinItems(null), isEmpty);
    });

    test('stream address: original on Wi-Fi, MP3 at a rate on mobile', () {
      final base = Uri.parse('https://example.org/jellyfin');
      final original = jellyfinStreamUri(
        base,
        'item1',
        token: 'tok',
        userId: 'u1',
        deviceId: 'd1',
      );
      expect(original.path, '/jellyfin/Audio/item1/universal');
      expect(original.queryParameters['ApiKey'], 'tok');
      expect(original.queryParameters['Container'], contains('flac'));
      expect(original.queryParameters['MaxStreamingBitrate'], '999999999');
      expect(original.queryParameters, isNot(contains('api_key')));
      final mobile = jellyfinStreamUri(
        base,
        'item1',
        token: 'tok',
        userId: 'u1',
        deviceId: 'd1',
        maxKbps: 96,
      );
      expect(mobile.queryParameters['MaxStreamingBitrate'], '96000');
      expect(mobile.queryParameters['AudioCodec'], 'mp3');
      expect(mobile.queryParameters['TranscodingContainer'], 'mp3');
    });
  });

  group('Subsonic requests', () {
    test('token = md5(password + salt), the documentation example', () {
      expect(
        subsonicToken('sesame', 'c19b2d'),
        '26719a1196d2a940705a59634eb18eab',
      );
      final params = subsonicAuthParams('joe', 'sesame', salt: 'c19b2d');
      expect(params, {
        'u': 'joe',
        't': '26719a1196d2a940705a59634eb18eab',
        's': 'c19b2d',
        'v': subsonicApiVersion,
        'c': 'Breeze',
        'f': 'json',
      });
      expect(params.values, isNot(contains('sesame')));
      final a = subsonicAuthParams('joe', 'sesame');
      final b = subsonicAuthParams('joe', 'sesame');
      expect(a['s'], hasLength(12));
      expect(a['s'], isNot(b['s']));
      expect(a['t'], subsonicToken('sesame', a['s']!));
    });

    test('answers and errors', () {
      expect(
        parseSubsonic(ServerResponse.text(200, jsonEncode(_ok({}))))['status'],
        'ok',
      );
      ServerFailure failure(int code) {
        try {
          parseSubsonic(
            ServerResponse.text(
              200,
              jsonEncode({
                'subsonic-response': {
                  'status': 'failed',
                  'version': '1.16.1',
                  'error': {'code': code, 'message': 'x'},
                },
              }),
            ),
          );
        } on ServerException catch (e) {
          return e.failure;
        }
        fail('no error');
      }

      expect(failure(40), ServerFailure.wrongPassword);
      expect(failure(41), ServerFailure.tokenRefused);
      expect(failure(30), ServerFailure.notServer);
      expect(
        () => parseSubsonic(ServerResponse.text(200, '<html></html>')),
        throwsA(isA<ServerException>()),
      );
      expect(
        looksLikeSubsonic(
          ServerResponse.text(
            200,
            '{"subsonic-response":{"status":"failed","error":{"code":10}}}',
          ),
        ),
        isTrue,
      );
    });

    test('songs (OpenSubsonic sample) keep a cover address without login', () {
      final song = subsonicSong(
        _subsonicServer,
        _subsonicChild,
        (id, size) => 'http://127.0.0.1:41397/art/k/bbbbbbbbbbbb/$id/$size',
      )!;
      expect(
        song['ytid'],
        'src:subsonic:bbbbbbbbbbbb:082f435a363c32c57d5edb6a678a28d4',
      );
      expect(song['title'], '"polar expedition"');
      expect(song['artist'], 'The New Deal');
      expect(song['duration'], 178);
      expect(song['image'], startsWith('http://127.0.0.1:41397/art/'));
      expect(jsonEncode(song), isNot(contains('t=')));
      expect(subsonicList({'id': '1'}), hasLength(1));
      expect(subsonicList([1, {}]), hasLength(1));
    });

    test('catalog: artists, album songs, search, stream address', () async {
      final asked = <Uri>[];
      final client = MockClient((request) async {
        asked.add(request.url);
        final q = request.url.queryParameters;
        expect(q['u'], 'joe');
        expect(q['t'], subsonicToken('sesame', q['s']!));
        expect(q, isNot(contains('p')));
        return switch (request.url.pathSegments.last) {
          'getArtists.view' => _json(
            _ok({
              'artists': {
                'index': [
                  {
                    'name': 'A',
                    'artist': [
                      {'id': 'ar1', 'name': 'ABBA', 'albumCount': 3},
                    ],
                  },
                  {
                    'name': 'B',
                    'artist': {'id': 'ar2', 'name': 'Bach'},
                  },
                ],
              },
            }),
          ),
          'getAlbum.view' => _json(
            _ok({
              'album': {
                'id': 'al1',
                'name': 'Live',
                'song': [_subsonicChild],
              },
            }),
          ),
          'search3.view' => _json(
            _ok({
              'searchResult3': {
                'song': [_subsonicChild],
              },
            }),
          ),
          _ => _json(_ok({})),
        };
      });
      final catalog = SubsonicCatalog(
        server: _subsonicServer,
        password: 'sesame',
        http: ServerHttp(client: client, lookup: _noLookup),
        cover: (id, size) => null,
      );
      final artists = await catalog.artists();
      expect([for (final a in artists) a.name], ['ABBA', 'Bach']);
      expect(await catalog.artists(offset: 1, limit: 5), hasLength(1));
      expect(
        asked.where((u) => u.path.endsWith('getArtists.view')),
        hasLength(1),
      );
      expect(await catalog.albumSongs('al1'), hasLength(1));
      expect(await catalog.searchSongs('polar'), hasLength(1));
      expect(asked.last.path, '/navidrome/rest/search3.view');

      final original = catalog.streamUri('s1');
      expect(original.path, '/navidrome/rest/stream.view');
      expect(original.queryParameters['format'], 'raw');
      expect(original.queryParameters['c'], 'Breeze');
      final mobile = catalog.streamUri('s1', maxKbps: 160);
      expect(mobile.queryParameters['maxBitRate'], '160');
      expect(mobile.queryParameters, isNot(contains('format')));
    });
  });

  group('addresses and the home network', () {
    test('typed addresses', () {
      String? n(String text) {
        final uri = normalizeServerAddress(text);
        return uri == null ? null : serverAddressText(uri);
      }

      expect(n('192.168.1.20:8096'), 'http://192.168.1.20:8096');
      expect(n('nas:4533'), 'http://nas:4533');
      expect(n('music.example.org'), 'https://music.example.org');
      expect(
        n('https://example.org/jellyfin/web/index.html#!/home'),
        'https://example.org/jellyfin',
      );
      expect(n('http://nas.local:4533/app/'), 'http://nas.local:4533');
      expect(n('https://x.org/rest/'), 'https://x.org');
      expect(n('https://user:pw@x.org'), isNull);
      expect(n('ftp://x.org'), isNull);
      expect(n(''), isNull);
      expect(n('a b'), isNull);
    });

    test('plain HTTP only towards the home network', () async {
      Future<List<InternetAddress>> lookup(String host) async => switch (host) {
        'music.home.example' => [InternetAddress('192.168.1.5')],
        'tail.ts.net' => [InternetAddress('100.101.102.103')],
        _ => [InternetAddress('93.184.216.34')],
      };
      Future<bool> allowed(String url) =>
          serverHttpAllowed(Uri.parse(url), lookup: lookup);

      expect(await allowed('https://93.184.216.34'), isTrue);
      expect(await allowed('http://192.168.1.20:8096'), isTrue);
      expect(await allowed('http://10.0.0.2'), isTrue);
      expect(await allowed('http://172.20.0.2'), isTrue);
      expect(await allowed('http://[fd12::1]:4533'), isTrue);
      expect(await allowed('http://nas'), isTrue);
      expect(await allowed('http://nas.local'), isTrue);
      expect(await allowed('http://music.home.example'), isTrue);
      expect(await allowed('http://tail.ts.net'), isTrue);
      expect(await allowed('http://172.32.0.1'), isFalse);
      expect(await allowed('http://8.8.8.8'), isFalse);
      expect(await allowed('http://music.example.com'), isFalse);
      expect(await allowed('file:///etc/passwd'), isFalse);
    });

    test('HTTP client: redirects, size, failures', () async {
      Future<ServerFailure?> fail(http.Client client, String url) async {
        try {
          await ServerHttp(
            client: client,
            lookup: _noLookup,
            maxBytes: 100,
          ).get(Uri.parse(url));
          return null;
        } on ServerException catch (e) {
          return e.failure;
        }
      }

      final elsewhere = MockClient(
        (_) async => http.Response(
          '',
          302,
          headers: {'location': 'https://evil.example/steal'},
        ),
      );
      expect(await fail(elsewhere, 'https://x.org/a'), ServerFailure.notServer);
      final downgrade = MockClient(
        (_) async =>
            http.Response('', 301, headers: {'location': 'http://x.org/a'}),
      );
      expect(await fail(downgrade, 'https://x.org/a'), ServerFailure.insecure);
      final big = MockClient((_) async => http.Response('x' * 500, 200));
      expect(await fail(big, 'https://x.org/a'), ServerFailure.notServer);
      final refused = MockClient(
        (_) async => throw const SocketException('refused'),
      );
      expect(await fail(refused, 'https://x.org/a'), ServerFailure.unreachable);
      final badCert = MockClient(
        (_) async =>
            throw const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      );
      expect(await fail(badCert, 'https://x.org/a'), ServerFailure.certificate);
      var sent = false;
      final public = MockClient((_) async {
        sent = true;
        return http.Response('{}', 200);
      });
      expect(
        await fail(public, 'http://93.184.216.34/a'),
        ServerFailure.insecure,
      );
      expect(sent, isFalse);
      final sameHost = MockClient((request) async {
        if (request.url.path == '/a') {
          return http.Response('', 302, headers: {'location': '/b'});
        }
        return http.Response('{"ok":1}', 200);
      });
      expect(await fail(sameHost, 'https://x.org/a'), isNull);
    });
  });

  group('settings model', () {
    test('no address, user name or secret in logs', () {
      expect('$_jellyfinServer', 'MusicServer(jellyfin, aaaaaaaaaaaa)');
      expect('$_jellyfinServer', isNot(contains('192.168')));
      expect('$_jellyfinServer', isNot(contains('alice')));
      expect('${const ServerSecret('hunter2')}', isNot(contains('hunter2')));
      expect(
        '${const ServerException(ServerFailure.wrongPassword)}',
        'ServerException(wrongPassword)',
      );
    });

    test('stored form holds no secret and is checked when read', () {
      final json = _jellyfinServer.toJson();
      expect(json.keys, isNot(contains('token')));
      expect(json.keys, isNot(contains('password')));
      expect(MusicServer.fromJson(json), _jellyfinServer);
      expect(MusicServer.fromJson({...json, 'address': 'file:///x'}), isNull);
      expect(MusicServer.fromJson({...json, 'id': '../x'}), isNull);
      expect(MusicServer.fromJson({...json, 'kind': 'plex'}), isNull);
      expect(
        serverIdFor(ServerKind.subsonic, 'https://X.org', 'Joe'),
        serverIdFor(ServerKind.subsonic, 'https://x.org', 'joe'),
      );
      expect(
        serverIdFor(ServerKind.subsonic, 'https://x.org', 'joe'),
        matches(serverIdPattern),
      );
    });

    test('song ids', () {
      expect(splitServerItem('aaaaaaaaaaaa:abc-1'), ('aaaaaaaaaaaa', 'abc-1'));
      expect(splitServerItem('aaaaaaaaaaaa:../x'), isNull);
      expect(splitServerItem('nope:abc'), isNull);
      expect(splitServerItem('aaaaaaaaaaaa:'), isNull);
    });

    test('the app backup never holds the secrets box', () {
      expect(ondeaBackupBoxes, isNot(contains('userNoBackup')));
      expect(
        File('android/app/src/main/res/xml/data_extraction_rules.xml')
            .readAsStringSync(),
        contains('usernobackup.hive'),
      );
    });
  });

  group('store and source', () {
    late ServerStore store;
    late List<Uri> asked;

    setUp(() async {
      await Hive.box('settings').clear();
      await Hive.box('userNoBackup').clear();
      asked = [];
      final client = MockClient((request) async {
        asked.add(request.url);
        final last = request.url.pathSegments.last;
        if (last == 'ping.view') {
          final q = request.url.queryParameters;
          if (q['t'] == null) {
            return _json({
              'subsonic-response': {
                'status': 'failed',
                'error': {'code': 10},
              },
            });
          }
          if (q['t'] != subsonicToken('sesame', q['s']!)) {
            return _json({
              'subsonic-response': {
                'status': 'failed',
                'error': {'code': 40, 'message': 'Wrong username or password'},
              },
            });
          }
          return _json(_ok({'type': 'navidrome', 'openSubsonic': true}));
        }
        return http.Response('not found', 404);
      });
      store = ServerStore(
        http: () => ServerHttp(client: client, lookup: _noLookup),
        offline: () => false,
      );
    });

    test('connect: detects Subsonic, keeps the password apart', () async {
      final server = await store.connect(
        address: 'https://music.example.org',
        username: 'joe',
        password: 'sesame',
      );
      expect(server.kind, ServerKind.subsonic);
      expect(store.servers.value, [server]);
      expect(store.statusOf(server.id), ServerStatus.online);
      final settings = jsonEncode(Hive.box('settings').toMap());
      expect(settings, contains('music.example.org'));
      expect(settings, isNot(contains('sesame')));
      expect(store.secretOf(server.id)?.value, 'sesame');
      expect(asked.every((u) => !u.queryParameters.containsKey('p')), isTrue);

      // Read back from storage.
      final again = ServerStore()..load();
      expect(again.servers.value, [server]);

      await store.remove(server);
      expect(store.servers.value, isEmpty);
      expect(store.secretOf(server.id), isNull);
    });

    test('connect: wrong password, public plain HTTP, offline', () async {
      Future<ServerFailure?> failure(Future<Object?> f) async {
        try {
          await f;
          return null;
        } on ServerException catch (e) {
          return e.failure;
        }
      }

      expect(
        await failure(
          store.connect(
            kind: ServerKind.subsonic,
            address: 'https://music.example.org',
            username: 'joe',
            password: 'nope',
          ),
        ),
        ServerFailure.wrongPassword,
      );
      expect(
        await failure(
          store.connect(
            address: 'http://93.184.216.34',
            username: 'joe',
            password: 'sesame',
          ),
        ),
        ServerFailure.insecure,
      );
      final offline = ServerStore(offline: () => true);
      expect(
        await failure(
          offline.connect(
            address: 'https://music.example.org',
            username: 'joe',
            password: 'sesame',
          ),
        ),
        ServerFailure.offline,
      );
      expect(store.servers.value, isEmpty);
    });

    test('stream address of a liked song, quality and offline', () async {
      final server = await store.connect(
        address: 'https://music.example.org',
        username: 'joe',
        password: 'sesame',
      );
      var offline = false;
      int? kbps;
      final source = ServerSource(
        ServerKind.subsonic,
        store: store,
        maxKbps: () => kbps,
        offline: () => offline,
      );
      final url = await source.streamUrl('${server.id}:song-1');
      expect(url, isNotNull);
      final uri = Uri.parse(url!);
      expect(uri.path, '/rest/stream.view');
      expect(uri.queryParameters['id'], 'song-1');
      expect(uri.queryParameters['format'], 'raw');
      kbps = 96;
      final mobile = Uri.parse(
        (await source.streamUrl('${server.id}:song-1'))!,
      );
      expect(mobile.queryParameters['maxBitRate'], '96');
      expect(await source.streamUrl('cccccccccccc:song-1'), isNull);
      expect(
        await ServerSource(
          ServerKind.jellyfin,
          store: store,
        ).streamUrl('${server.id}:song-1'),
        isNull,
      );
      offline = true;
      expect(await source.streamUrl('${server.id}:song-1'), isNull);
    });

    test('mobile data follows the quality setting', () {
      expect(serverStreamKbps(metered: false, quality: 'low'), isNull);
      expect(serverStreamKbps(metered: true, quality: 'low'), 96);
      expect(serverStreamKbps(metered: true, quality: 'medium'), 160);
      expect(serverStreamKbps(metered: true, quality: 'high'), 320);
    });

    test('cover proxy serves covers of the server, nothing else', () async {
      final server = await store.connect(
        address: 'https://music.example.org',
        username: 'joe',
        password: 'sesame',
      );
      final covers = MockClient((request) async {
        final q = request.url.queryParameters;
        if (request.url.pathSegments.last != 'getCoverArt.view' ||
            q['t'] != subsonicToken('sesame', q['s']!)) {
          return http.Response('no', 404);
        }
        return http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'image/jpeg'},
        );
      });
      final proxyStore = ServerStore(
        http: () => ServerHttp(client: covers, lookup: _noLookup),
        offline: () => false,
      )..load();
      final proxy = ServerArtProxy(proxyStore);
      await proxy.start();
      final client = HttpClient();
      try {
        Future<(int, List<int>)> fetch(String url) async {
          final request = await client.getUrl(Uri.parse(url));
          final response = await request.close();
          final bytes = await response.fold<List<int>>(
            [],
            (all, chunk) => all..addAll(chunk),
          );
          return (response.statusCode, bytes);
        }

        final ok = await fetch(proxyStore.coverUrl(server.id, 'al-1', 300));
        expect(ok.$1, 200);
        expect(ok.$2, [1, 2, 3]);
        final wrongKey = await fetch(
          'http://127.0.0.1:$serverArtPort/art/000000000000000000000000/'
          '${server.id}/al-1/300',
        );
        expect(wrongKey.$1, 404);
        final unknown = await fetch(
          proxyStore.coverUrl('cccccccccccc', 'al-1', 300),
        );
        expect(unknown.$1, 404);
      } finally {
        client.close(force: true);
        await proxy.stop();
      }
    });

    test('cover proxy paths', () {
      const key = 'abcdefabcdefabcdefabcdef';
      expect(parseArtPath('/art/$key/bbbbbbbbbbbb/al-1_x/500', key), (
        serverId: 'bbbbbbbbbbbb',
        coverId: 'al-1_x',
        size: 500,
      ));
      expect(parseArtPath('/art/wrong/bbbbbbbbbbbb/al-1/500', key), isNull);
      expect(parseArtPath('/art/$key/bbbbbbbbbbbb/..%2Fx/500', key), isNull);
      expect(parseArtPath('/art/$key/bbbbbbbbbbbb/al-1/99999', key), isNull);
      expect(parseArtPath('/rest/$key/bbbbbbbbbbbb/al-1/500', key), isNull);
      expect(
        store.coverUrl('bbbbbbbbbbbb', 'al-1', 500),
        startsWith('http://127.0.0.1:$serverArtPort/art/'),
      );
    });
  });
}
