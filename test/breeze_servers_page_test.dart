// Breeze 2.1: Settings > Sources > Serveurs, and Library > Serveurs, against
// a fake Jellyfin server.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/serveurs/servers_library_pages.dart';
import 'package:musify/ongaku/serveurs/servers_settings_page.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

Future<List<InternetAddress>> _noLookup(String host) async => const [];

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// A Jellyfin server at 192.168.1.20 whose user alice has password
/// « secret ».
MockClient _jellyfin(List<http.Request> requests) =>
    MockClient((request) async {
      requests.add(request);
      switch (request.url.path) {
        case '/System/Info/Public':
          return _json({
            'ServerName': 'Maison',
            'Version': '10.11.0',
            'ProductName': 'Jellyfin Server',
            'Id': 'e1b2',
          });
        case '/Users/AuthenticateByName':
          final body = jsonDecode(request.body) as Map;
          if (body['Pw'] != 'secret') return http.Response('', 401);
          return _json({
            'User': {'Name': 'alice', 'Id': 'f00dbabe'},
            'AccessToken': 'tok-123',
          });
        case '/System/Info':
          return _json({'ServerName': 'Maison'});
        case '/Items':
          return _json({
            'Items': [
              {
                'Id': 'a1',
                'Name': 'Kind of Blue',
                'AlbumArtist': 'Miles Davis',
                'Type': 'MusicAlbum',
              },
            ],
            'TotalRecordCount': 1,
          });
      }
      return http.Response('', 404);
    });

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('fr'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_servers_page');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  late List<http.Request> requests;
  late ServerStore store;

  setUp(() async {
    await Hive.box('settings').clear();
    await Hive.box('userNoBackup').clear();
    offlineMode.value = false;
    requests = [];
    store = ServerStore(
      http: () => ServerHttp(client: _jellyfin(requests), lookup: _noLookup),
      offline: () => false,
    );
  });

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(page));
    await tester.pump();
  }

  // The fake HTTP answers need the real event loop: let it run a little
  // between frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('add a Jellyfin server: wrong password, then connected', (
    tester,
  ) async {
    await pumpPage(tester, ServersPage(store: store));
    expect(find.text('Serveurs'), findsOneWidget);
    expect(find.text('Aucun serveur'), findsOneWidget);

    await tester.tap(find.text('Ajouter un serveur'));
    await settle(tester);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Jellyfin'), findsOneWidget);
    expect(find.text('Navidrome'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('server-address')),
      '192.168.1.20:8096',
    );
    await tester.pump();
    // Plain HTTP on the home network: said once, under the address.
    expect(
      find.text('http : la connexion n\'est pas chiffrée.'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const ValueKey('server-user')), 'alice');
    await tester.enterText(
      find.byKey(const ValueKey('server-password')),
      'nope',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('server-connect')));
    await settle(tester);
    expect(find.text('Utilisateur ou mot de passe incorrect.'), findsOneWidget);
    expect(store.servers.value, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('server-password')),
      'secret',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('server-connect')));
    await settle(tester);

    // Back on the list: the server, with its state.
    expect(store.servers.value, hasLength(1));
    final server = store.servers.value.single;
    expect(server.kind, ServerKind.jellyfin);
    expect(server.address, 'http://192.168.1.20:8096');
    expect(find.text('Maison'), findsOneWidget);
    expect(find.textContaining('Jellyfin · alice'), findsOneWidget);
    // The password went once, to the login; the token is what is kept.
    expect(store.secretOf(server.id)?.value, 'tok-123');
    expect(jsonEncode(Hive.box('settings').toMap()), isNot(contains('secret')));
    expect(
      jsonEncode(Hive.box('settings').toMap()),
      isNot(contains('tok-123')),
    );

    // Remove it.
    await tester.tap(find.text('Maison'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('server-remove')));
    await settle(tester);
    expect(find.text('Supprimer ce serveur ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await settle(tester);
    expect(store.servers.value, isEmpty);
    expect(store.secretOf(server.id), isNull);
    expect(find.text('Aucun serveur'), findsOneWidget);
  });

  testWidgets('library: categories and recent albums, nothing offline', (
    tester,
  ) async {
    await tester.runAsync(
      () => store.connect(
        address: 'http://192.168.1.20:8096',
        username: 'alice',
        password: 'secret',
      ),
    );
    await pumpPage(tester, ServersLibraryPage(store: store));
    await settle(tester);
    expect(find.text('Artistes'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Genres'), findsOneWidget);
    expect(find.text('Ajoutés récemment'), findsOneWidget);
    expect(find.text('Kind of Blue'), findsOneWidget);

    offlineMode.value = true;
    await settle(tester);
    expect(find.text('Hors ligne'), findsOneWidget);
    expect(find.text('Artistes'), findsNothing);
    offlineMode.value = false;
    await settle(tester);
  });

  testWidgets('library: an unreachable server says so', (tester) async {
    await tester.runAsync(
      () => store.connect(
        address: 'http://192.168.1.20:8096',
        username: 'alice',
        password: 'secret',
      ),
    );
    final down = ServerStore(
      http: () => ServerHttp(
        client: MockClient((_) async => throw const SocketException('down')),
        lookup: _noLookup,
      ),
      offline: () => false,
    )..load();
    await pumpPage(tester, ServersLibraryPage(store: down));
    await settle(tester);
    expect(find.text('Injoignable'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text('Artistes'), findsNothing);
  });
}
