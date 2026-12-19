// Breeze 3.1: « Utiliser un proxy » off means no proxy at all.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/l10n/reseau_strings.dart';
import 'package:musify/ongaku/reseau/proxy_switch.dart';
import 'package:musify/services/proxy_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class _CountingProxies implements BreezeProxyManifests {
  int calls = 0;
  StreamManifest? answer;

  @override
  Future<StreamManifest?> manifest(String songId) async {
    calls++;
    return answer;
  }
}

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('breeze_proxy_switch');
    Hive.init(dir.path);
    await Hive.openBox('settings');
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  group('switch off', () {
    test('a failed lookup is not retried through a proxy', () async {
      final proxies = _CountingProxies();
      final failure = Exception('blocked');
      await expectLater(
        breezeFetchStreamManifest(
          'dQw4w9WgXcQ',
          proxyOn: false,
          proxies: proxies,
          direct: (_) async => throw failure,
        ),
        throwsA(same(failure)),
      );
      expect(proxies.calls, 0);
    });

    test('a lookup that finds nothing is not retried either', () async {
      final proxies = _CountingProxies();
      final manifest = await breezeFetchStreamManifest(
        'dQw4w9WgXcQ',
        proxyOn: false,
        proxies: proxies,
        direct: (_) async => null,
      );
      expect(manifest, isNull);
      expect(proxies.calls, 0);
    });

    test('a working lookup goes direct', () async {
      final proxies = _CountingProxies();
      final found = StreamManifest(const []);
      final manifest = await breezeFetchStreamManifest(
        'dQw4w9WgXcQ',
        proxyOn: false,
        proxies: proxies,
        direct: (_) async => found,
      );
      expect(manifest, same(found));
      expect(proxies.calls, 0);
    });

    test('the proxy manager contacts no proxy list', () async {
      useProxy.value = false;
      var requests = 0;
      final manifest = await http.runWithClient(
        () => ProxyManager().getSongManifestViaProxy('dQw4w9WgXcQ'),
        () => MockClient((request) async {
          requests++;
          return http.Response('1.2.3.4:8080 FR-H S', 200);
        }),
      );
      expect(manifest, isNull);
      expect(requests, 0);
    });
  });

  group('switch on (unchanged)', () {
    test('the proxy manager looks the stream up', () async {
      final proxies = _CountingProxies()..answer = StreamManifest(const []);
      var direct = 0;
      final manifest = await breezeFetchStreamManifest(
        'dQw4w9WgXcQ',
        proxyOn: true,
        proxies: proxies,
        direct: (_) async {
          direct++;
          return null;
        },
      );
      expect(manifest, same(proxies.answer));
      expect(proxies.calls, 1);
      expect(direct, 0);
    });
  });

  test('the setting says what it does, proxies run by others', () {
    expect(
      ReseauStrings.forLanguage('fr').proxyDescription,
      contains('publics'),
    );
    expect(
      ReseauStrings.forLanguage('en').proxyDescription,
      contains('public'),
    );
  });
}
