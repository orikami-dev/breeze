// Breeze 3.1: a link opened from outside (any app or page can) does
// nothing by itself. `musify://ensemble/join?…` and shared playlist links
// show a question first; until « Rejoindre » or « Ajouter » nothing is
// joined, looked up or added, and « Annuler » leaves everything as it was.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart' show handleIncomingLink;
import 'package:musify/ongaku/ensemble/collab_store.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/ensemble_routes.dart';
import 'package:musify/ongaku/ensemble/link_confirm.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/playlists_manager.dart';

const _key = 'KKKKKKKKKKKKKKKKKKKKKK';
const _join =
    'musify://ensemble/join?h=192.168.1.20&p=40000&k=$_key&n=Fold%20de%20Camille';

String _playlist(String title, List<String> ids) =>
    base64Url.encode(utf8.encode(jsonEncode({'title': title, 'list': ids})));

void main() {
  late Directory dir;
  final navigator = GlobalKey<NavigatorState>();
  final joined = <EnsembleJoinTarget>[];
  final received = <Uri>[];

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('breeze_link_confirm');
    Hive.init(dir.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    breezeLinkContext = () => navigator.currentContext;
    breezeLinkJoin = (target) async => joined.add(target);
    breezeLinkCollab = (uri) async {
      received.add(uri);
      return (title: 'Été', added: 2);
    };
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() {
    joined.clear();
    received.clear();
    userCustomPlaylists.value = [];
    CollabStore.ids.value = {};
  });

  Future<List<String>> app(
    WidgetTester tester, {
    double text = 1,
    Size size = const Size(344, 740),
    String language = 'fr',
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final problems = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) =>
        problems.add(details.exceptionAsString().split('\n').first);
    addTearDown(() => FlutterError.onError = previous);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: getOngakuTheme(getOngakuColorScheme(null, null)),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: const Scaffold(body: Center(child: Text('Breeze'))),
      ),
    );
    await tester.pump();
    return problems;
  }

  final question = find.byKey(const ValueKey('breeze-link-ask'));
  final yes = find.byKey(const ValueKey('breeze-link-yes'));
  final no = find.byKey(const ValueKey('breeze-link-no'));

  group('join link', () {
    testWidgets('asks first: nothing is joined until « Rejoindre »', (
      tester,
    ) async {
      await app(tester);
      expect(breezeEnsembleLink(Uri.parse(_join)), isTrue);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      expect(find.text('Rejoindre l\'écoute de Fold de Camille ?'), findsOne);
      // The host's address, and that it is a phone of the local network.
      expect(find.textContaining('réseau local (192.168.1.20)'), findsOne);
      expect(joined, isEmpty);
      expect(BreezeEnsemble.instance.role.value, EnsembleRole.none);
      expect(BreezeEnsemble.instance.guestSession, isNull);

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(joined.single.host, '192.168.1.20');
      expect(joined.single.port, 40000);
      expect(joined.single.key, _key);
    });

    testWidgets('« Annuler », or a tap beside, changes nothing', (
      tester,
    ) async {
      await app(tester);
      breezeEnsembleLink(Uri.parse(_join));
      await tester.pumpAndSettle();
      await tester.tap(no);
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(joined, isEmpty);

      breezeEnsembleLink(Uri.parse(_join));
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(joined, isEmpty);
      expect(BreezeEnsemble.instance.role.value, EnsembleRole.none);
    });

    testWidgets('one question at a time; a link without a name; a bad link', (
      tester,
    ) async {
      await app(tester);
      // A page that opens the link again and again.
      for (var i = 0; i < 5; i++) {
        breezeEnsembleLink(
          Uri.parse('musify://ensemble/join?h=192.168.1.2$i&p=40000'),
        );
      }
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      expect(find.text('Rejoindre cette écoute ?'), findsOneWidget);
      expect(find.textContaining('192.168.1.20'), findsOneWidget);
      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(joined.single.host, '192.168.1.20');
      expect(joined.single.key, isNull);

      // Not a local address: no question, nothing joined.
      joined.clear();
      expect(
        breezeEnsembleLink(
          Uri.parse('musify://ensemble/join?h=8.8.8.8&p=40000&n=Fold'),
        ),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(joined, isEmpty);
    });

    testWidgets('a name made to mislead is cleaned and cut', (tester) async {
      await app(tester);
      final name = Uri.encodeQueryComponent('\u202EMaman\u0000 ${'x' * 200}');
      breezeEnsembleLink(
        Uri.parse('musify://ensemble/join?h=192.168.1.20&p=40000&n=$name'),
      );
      await tester.pumpAndSettle();
      final title = tester
          .widgetList<Text>(
            find.descendant(of: question, matching: find.byType(Text)),
          )
          .map((t) => t.data ?? '')
          .firstWhere((t) => t.startsWith('Rejoindre'));
      expect(title, isNot(contains('\u202E')));
      expect(title.runes.length, lessThan(100));
      await tester.tap(no);
      await tester.pumpAndSettle();
    });

    testWidgets('fits the cover screen with large text, French and English', (
      tester,
    ) async {
      for (final language in ['fr', 'en']) {
        for (final text in [1.3, 2.0]) {
          final problems = await app(tester, text: text, language: language);
          breezeEnsembleLink(
            Uri.parse(
              'musify://ensemble/join?h=192.168.100.200&p=40000&n='
              '${Uri.encodeQueryComponent('Galaxy Z Fold de Marie-Christine')}',
            ),
          );
          await tester.pumpAndSettle();
          expect(question, findsOneWidget);
          expect(problems, isEmpty, reason: '$language $text: $problems');
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(no);
          await tester.tap(no);
          await tester.pumpAndSettle();
        }
      }
      expect(joined, isEmpty);
    });
  });

  group('shared playlist link (?collab=1)', () {
    final link = Uri.parse(
      'musify://playlist/custom/'
      '${_playlist('Été', ['dQw4w9WgXcQ', 'aaaaaaaaaaa'])}?collab=1',
    );

    testWidgets('asks first, with the name and the number of songs', (
      tester,
    ) async {
      await app(tester);
      expect(breezeEnsembleLink(link), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Ajouter la playlist « Été » ?'), findsOneWidget);
      expect(find.text('2 titres'), findsOneWidget);
      expect(received, isEmpty);
      expect(userCustomPlaylists.value, isEmpty);
      expect(CollabStore.ids.value, isEmpty);

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(received.single, link);
    });

    testWidgets('« Annuler » changes nothing', (tester) async {
      await app(tester);
      breezeEnsembleLink(link);
      await tester.pumpAndSettle();
      await tester.tap(no);
      await tester.pumpAndSettle();
      expect(received, isEmpty);
      expect(userCustomPlaylists.value, isEmpty);
      expect(CollabStore.ids.value, isEmpty);
    });

    testWidgets('says when it goes into a playlist shared here', (
      tester,
    ) async {
      userCustomPlaylists.value = [
        {
          'ytid': 'customId-1',
          'title': 'été',
          'source': 'user-created',
          'list': <Map>[],
        },
      ];
      CollabStore.ids.value = {'customId-1'};
      final problems = await app(tester, text: 2);
      breezeEnsembleLink(link);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Fusion avec votre playlist partagée.'),
        findsOneWidget,
      );
      expect(problems, isEmpty, reason: '$problems');
      await tester.ensureVisible(no);
      await tester.tap(no);
      await tester.pumpAndSettle();
      expect((userCustomPlaylists.value.single['list'] as List), isEmpty);
      expect(received, isEmpty);
    });
  });

  group('playlist link (musify://playlist/custom/…)', () {
    final encoded = _playlist('Route 66', ['dQw4w9WgXcQ']);

    testWidgets('handleIncomingLink asks; « Annuler » adds nothing', (
      tester,
    ) async {
      await app(tester);
      handleIncomingLink(Uri.parse('musify://playlist/custom/$encoded'));
      await tester.pumpAndSettle();
      expect(find.text('Ajouter la playlist « Route 66 » ?'), findsOneWidget);
      expect(find.text('1 titre'), findsOneWidget);
      expect(userCustomPlaylists.value, isEmpty);
      await tester.tap(no);
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(userCustomPlaylists.value, isEmpty);
      expect(Hive.box('user').get('customPlaylists'), isNull);
    });

    testWidgets('the answer decides; a link that cannot be read asks '
        'nothing', (tester) async {
      await app(tester);
      var answer = breezeConfirmPlaylistLink(encoded);
      await tester.pumpAndSettle();
      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(await answer, isTrue);

      answer = breezeConfirmPlaylistLink(encoded);
      await tester.pumpAndSettle();
      await tester.tap(no);
      await tester.pumpAndSettle();
      expect(await answer, isFalse);

      // The caller then says the link cannot be opened, and adds nothing.
      expect(await breezeConfirmPlaylistLink('not-a-playlist'), isTrue);
      await tester.pump();
      expect(question, findsNothing);
      expect(breezeSharedPlaylistSummary('not-a-playlist'), isNull);
      expect(breezeSharedPlaylistSummary(encoded), (
        title: 'Route 66',
        songs: 1,
      ));
    });
  });
}
