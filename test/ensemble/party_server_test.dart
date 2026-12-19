import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/party_queue.dart';
import 'package:musify/ongaku/ensemble/party_server.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

const a = EnsembleSong(id: 'aaaaaaaaaaa', title: 'Alpha', artist: 'A');
const b = EnsembleSong(id: 'bbbbbbbbbbb', title: '<script>x</script>');

final bool _chrome = (() {
  try {
    return Process.runSync('which', ['google-chrome']).exitCode == 0;
  } catch (_) {
    return false;
  }
})();

void main() {
  late PartyQueue queue;
  late PartyServer server;
  late HttpClient client;
  final searches = <String>[];

  setUp(() async {
    queue = PartyQueue(perGuestLimit: 2);
    server = PartyServer(
      queue: queue,
      allowLoopback: true,
      hostName: () => 'Fold</script>',
      appLink: () => 'intent://ensemble/join?h=1#Intent;end',
      search: (q) async {
        searches.add(q);
        return [a, b, const EnsembleSong(id: 'local:/x.mp3', title: 'x')];
      },
      nowPlaying: () => (song: a, next: [b]),
      searchesPerMinute: 3,
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Future<(int, String, HttpHeaders)> get(
    String path, {
    String? host,
    String? lang,
  }) async {
    final request = await client.get('127.0.0.1', server.port!, path);
    if (host != null) request.headers.host = host;
    if (lang != null) request.headers.set('accept-language', lang);
    final response = await request.close();
    return (
      response.statusCode,
      await response.transform(utf8.decoder).join(),
      response.headers,
    );
  }

  Future<(int, Map?)> post(
    String path,
    Object body, {
    String type = 'application/json',
    Map<String, String> headers = const {},
  }) async {
    final request = await client.post('127.0.0.1', server.port!, path);
    request.headers.set('content-type', type);
    headers.forEach(request.headers.set);
    request.add(utf8.encode(body is String ? body : jsonEncode(body)));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    return (
      response.statusCode,
      text.isEmpty ? null : jsonDecode(text) as Map?,
    );
  }

  String base() => '/s/${server.token}/';

  test('serves the page in French, locked down, with safe settings', () async {
    final (status, html, headers) = await get(base(), lang: 'fr-FR,fr;q=0.9');
    expect(status, 200);
    expect(html, contains('<html lang="fr">'));
    expect(html, contains('La soirée de {host}'));
    // The host's name cannot close the script block.
    expect(html, isNot(contains('Fold</script>')));
    expect(html, contains(r'Fold\u003c/script\u003e'));
    final csp = headers.value('content-security-policy')!;
    expect(csp, contains("default-src 'none'"));
    expect(csp, contains('img-src https://i.ytimg.com'));
    expect(headers.value('referrer-policy'), 'no-referrer');
    expect(headers.value('cache-control'), 'no-store');
    final (_, english, _) = await get(base(), lang: 'en-GB');
    expect(english, contains('<html lang="en">'));
  });

  // Breeze 3.1: the page is plain HTTP, so the key that lets Breeze join
  // without asking is not in it. It rides after `#` in the QR code's
  // address, which the browser keeps, and the page's script puts it in
  // « Ouvrir dans Breeze ». Checked in a real browser when there is one.
  test(
    '« Ouvrir dans Breeze » takes the key after #, in the browser',
    () async {
      const key = 'KKKKKKKKKKKKKKKKKKKKKK';
      server.appLink = () => const EnsembleJoinTarget(
        host: '192.168.1.20',
        port: 40000,
        name: 'Fold',
      ).toIntentLink('dev.orikami.breeze');
      final (_, html, _) = await get(base());
      expect(html, isNot(contains(key)));
      expect(html, isNot(contains('k=K')));

      Future<EnsembleJoinTarget?> opened(String fragment) async {
        final profile = await Directory.systemTemp.createTemp('chrome');
        try {
          final run = await Process.run('google-chrome', [
            '--headless=new',
            '--no-sandbox',
            '--disable-gpu',
            '--user-data-dir=${profile.path}',
            // Nothing leaves the machine: no proxy, no name resolves, none
            // of the browser's own background requests.
            '--no-proxy-server',
            '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1',
            '--disable-background-networking',
            '--disable-component-update',
            '--disable-sync',
            '--no-first-run',
            '--virtual-time-budget=3000',
            '--dump-dom',
            'http://127.0.0.1:${server.port}${base()}$fragment',
          ]).timeout(const Duration(seconds: 40));
          final href = RegExp(
            r'id="app"[^>]*href="([^"]*)"|href="([^"]*)"[^>]*id="app"',
          ).firstMatch(run.stdout as String);
          expect(href, isNotNull, reason: 'the link is on the page');
          final link = (href!.group(1) ?? href.group(2))!.replaceAll(
            '&amp;',
            '&',
          );
          expect(
            link,
            endsWith('#Intent;scheme=musify;package=dev.orikami.breeze;end'),
          );
          // What Android hands to Breeze for this intent link.
          return EnsembleJoinTarget.parseAppLink(
            Uri.parse(
              link
                  .substring(0, link.indexOf('#Intent'))
                  .replaceFirst('intent://', 'musify://'),
            ),
          );
        } finally {
          await profile.delete(recursive: true);
        }
      }

      final withKey = (await opened('#k=$key'))!;
      expect(withKey.key, key);
      expect(withKey.host, '192.168.1.20');
      expect(withKey.port, 40000);
      expect(withKey.name, 'Fold');
      // No key, or something that is not one: the link asks the host.
      expect((await opened(''))!.key, isNull);
      expect((await opened('#k=short'))!.key, isNull);
      expect((await opened('#k=$key%22%3E%3Cb%3E'))!.key, isNull);
    },
    skip: _chrome ? false : 'google-chrome is not installed',
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('wrong tokens, paths and hosts are refused', () async {
    expect((await get('/')).$1, 404);
    expect((await get('/s/wrongtoken/')).$1, 404);
    expect((await get('${base()}../../etc/passwd')).$1, 404);
    expect((await get('${base()}api/files')).$1, 404);
    expect((await get(base(), host: 'evil.example:${server.port}')).$1, 421);
    expect((await get(base(), host: '127.0.0.1:1')).$1, 421);
  });

  test('an address that keeps guessing is shut out', () async {
    for (var i = 0; i < 20; i++) {
      await get('/s/guess$i/');
    }
    expect((await get(base())).$1, 403);
    server.renewToken();
    expect((await get(base())).$1, 200);
  });

  test('state, search and add', () async {
    final (_, stateText, _) = await get('${base()}api/state');
    final state = jsonDecode(stateText) as Map;
    expect(state['now']['title'], 'Alpha');
    expect(state['next'].single['title'], '<script>x</script>');
    expect(state['left'], 2);

    final (status, results, _) = await get('${base()}api/search?q=hello');
    expect(status, 200);
    final songs = (jsonDecode(results) as Map)['songs'] as List;
    // Songs that cannot be added are not offered.
    expect(songs.map((s) => s['id']), ['aaaaaaaaaaa', 'bbbbbbbbbbb']);
    expect(songs.first['image'], startsWith('https://i.ytimg.com/'));

    final (s1, r1) = await post('${base()}api/add', {'id': 'aaaaaaaaaaa'});
    expect(s1, 200);
    expect(r1!['result'], 'added');
    expect(r1['left'], 1);
    final (_, r2) = await post('${base()}api/add', {'id': 'aaaaaaaaaaa'});
    expect(r2!['result'], 'duplicate');
    // An id that this server did not offer.
    final (_, r3) = await post('${base()}api/add', {'id': 'ccccccccccc'});
    expect(r3!['result'], 'invalid');
    final (_, r4) = await post('${base()}api/add', {
      'id': 'bbbbbbbbbbb',
      'by': 'Léa${'x' * 100}',
    });
    expect(r4!['result'], 'added');
    expect(queue.items.last.by.length, 30);
    expect(queue.items.last.song.title, '<script>x</script>');
    final (_, r5) = await post('${base()}api/add', {'id': 'aaaaaaaaaaa'});
    expect(r5!['result'], 'duplicate');
    queue.setPaused(true);
    final (_, after, _) = await get('${base()}api/state');
    expect((jsonDecode(after) as Map)['paused'], isTrue);
  });

  test('adds must be small JSON from this page', () async {
    await get('${base()}api/search?q=x');
    expect(
      (await post('${base()}api/add', 'id=aaaaaaaaaaa', type: 'text/plain')).$1,
      415,
    );
    expect(
      (await post(
        '${base()}api/add',
        {'id': 'aaaaaaaaaaa'},
        headers: {'origin': 'http://evil.example'},
      )).$1,
      403,
    );
    expect((await post('${base()}api/add', {'id': 'a' * 5000})).$1, 413);
    expect((await post('${base()}api/add', '[1,2')).$1, 400);
    expect(queue.items, isEmpty);
  });

  test('searches are limited', () async {
    searches.clear();
    final statuses = <int>[];
    for (var i = 0; i < 5; i++) {
      statuses.add((await get('${base()}api/search?q=q$i')).$1);
    }
    expect(statuses.where((s) => s == 200).length, 3);
    expect(statuses.where((s) => s == 429).length, 2);
    expect(searches.length, 3);
    // Empty and long queries.
    expect((await get('${base()}api/search?q=%20')).$1, 200);
  });

  test('the server stops with the session', () async {
    final port = server.port!;
    await server.stop();
    expect(
      () => client.get('127.0.0.1', port, '/').then((r) => r.close()),
      throwsA(isA<SocketException>()),
    );
  });
}
