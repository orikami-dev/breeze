// « Importer depuis l'ancienne app »: Breeze 2.3 (dev.orikami.breeze) is a
// new app for Android; the library of Breeze 2.2 (com.orikami.breeze) or
// of Ongaku comes over through the old app's backup file.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/backup_page.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/bibliotheque/ongaku_import.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/services/listening_stats_service.dart';

const _tasteBox = 'ondea_reco';

/// Lets the page's file checks (real input and output) finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('which old app is offered', () {
    test('the previous Breeze first, then Ongaku, else none', () {
      expect(previousAndroidApplicationId, 'com.orikami.breeze');
      expect(formerAndroidApplicationId, 'com.orikami.ongaku');
      expect(androidApplicationId, isNot(previousAndroidApplicationId));

      expect(
        ondeaChooseFormerApp(['com.orikami.ongaku', 'com.orikami.breeze']),
        OndeaFormerApp.breeze,
      );
      expect(
        ondeaChooseFormerApp(['com.orikami.breeze']),
        OndeaFormerApp.breeze,
      );
      expect(
        ondeaChooseFormerApp(['com.orikami.ongaku']),
        OndeaFormerApp.ongaku,
      );
      expect(ondeaChooseFormerApp(const []), isNull);
      // This app itself, or any other, is never offered.
      expect(
        ondeaChooseFormerApp(['dev.orikami.breeze', 'com.spotify.music']),
        isNull,
      );
    });

    test('lookup failures mean no offer', () async {
      final saved = ondeaInstalledFormerPackages;
      addTearDown(() => ondeaInstalledFormerPackages = saved);

      ondeaInstalledFormerPackages = () async => {'com.orikami.ongaku'};
      expect(await ondeaInstalledFormerApp(), OndeaFormerApp.ongaku);

      ondeaInstalledFormerPackages = () async => throw StateError('channel');
      expect(await ondeaInstalledFormerApp(), isNull);
    });
  });

  group('a Breeze 2.2 backup into a fresh 2.3', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('ondea_former_app');
      ondeaBackupDirectory = () async => Directory('${root.path}/support');
      registerOndeaBackupBox(_tasteBox);
    });

    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    /// The old app's library, exported from its own Sauvegarde page.
    Future<Uint8List> exportFromOldApp() async {
      Hive.init('${root.path}/old');
      final user = await Hive.openBox('user');
      final settings = await Hive.openBox('settings');
      final device = await Hive.openBox('userNoBackup');
      final taste = await Hive.openBox(_tasteBox);
      await user.putAll({
        'likedSongs': [
          {'ytid': 'liked1', 'title': 'Liked'},
          {'ytid': 'liked2', 'title': 'Liked too'},
        ],
        'customPlaylists': [
          {
            'ytid': 'p1',
            'title': 'Mine',
            'list': [
              {'ytid': 'liked1'},
            ],
          },
        ],
        'playlists': ['PLyoutube'],
        ListeningStatsService.storageKey: {
          'currentMonthKey': '2026-12',
          'currentMonth': {'totalSeconds': 900, 'songs': {}},
          'history': {},
        },
      });
      await settings.putAll({
        'ongakuPalette': 'sakura',
        'ongakuCrossfadeMode': 'manual',
        'ondeaDownloadRoot': '/storage/old-card/Breeze',
        'breezeOngakuImportOffered': true,
      });
      await taste.put('signals', [
        {'artist': 'A', 'weight': 3},
      ]);
      await device.put('offlineSongs', [
        {'ytid': 'downloaded'},
      ]);
      final bytes = await createOndeaBackup();
      await Hive.close();
      return bytes;
    }

    test('likes, playlists, stats, settings and taste come over', () async {
      final file = await exportFromOldApp();

      // The new app's first start: empty boxes, its own device settings.
      Hive.init('${root.path}/new');
      final user = await Hive.openBox('user');
      final settings = await Hive.openBox('settings');
      final device = await Hive.openBox('userNoBackup');
      await Hive.openBox(_tasteBox);
      await settings.put('ondeaDownloadRoot', '/storage/new-phone/Breeze');
      expect(user.isEmpty, isTrue);

      final backup = await readOndeaBackup(file);
      expect(backup.summary.likedSongs, 2);
      expect(backup.summary.playlists, 2);
      expect(backup.summary.hasStats, isTrue);
      expect(backup.summary.hasSettings, isTrue);

      // An empty library has nothing to undo: the import must not fail.
      await restoreOndeaBackup(backup);
      expect(await ondeaUndoAvailableSince(), isNull);

      expect(user.get('likedSongs'), hasLength(2));
      expect(user.get('customPlaylists'), hasLength(1));
      expect(user.get('playlists'), ['PLyoutube']);
      expect(
        (user.get(ListeningStatsService.storageKey) as Map)['currentMonth'],
        {'totalSeconds': 900, 'songs': {}},
      );
      expect(settings.get('ongakuPalette'), 'sakura');
      expect(settings.get('ongakuCrossfadeMode'), 'manual');
      expect(Hive.box(_tasteBox).get('signals'), [
        {'artist': 'A', 'weight': 3},
      ]);
      // This phone's downloads folder stays; downloads do not come over.
      expect(settings.get('ondeaDownloadRoot'), '/storage/new-phone/Breeze');
      expect(device.get('offlineSongs'), isNull);
    });
  });

  group('page', () {
    late Directory root;
    final saved = ondeaInstalledFormerPackages;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('ondea_former_app_page');
      Hive.init('${root.path}/hive');
      ondeaBackupDirectory = () async => Directory('${root.path}/support');
      await Hive.openBox('settings');
      await Hive.openBox('userNoBackup');
      await Hive.openBox('user');
    });

    tearDown(() async {
      ondeaInstalledFormerPackages = saved;
      await Hive.close();
      await root.delete(recursive: true);
    });

    Widget app({String language = 'en'}) => MaterialApp(
      locale: Locale(language),
      supportedLocales: const [Locale('en'), Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const OndeaBackupPage(fromFormerApp: true),
    );

    testWidgets('previous Breeze installed: its steps and Open', (
      tester,
    ) async {
      ondeaInstalledFormerPackages = () async => {
        'com.orikami.breeze',
        'com.orikami.ongaku',
      };
      await tester.pumpWidget(app());
      await _settle(tester);

      expect(find.text('FROM THE OLD APP'), findsOneWidget);
      expect(find.textContaining('Export Library. Then'), findsOneWidget);
      expect(find.text('Downloads are not carried over.'), findsOneWidget);
      expect(find.text('Open Old App'), findsOneWidget);
      expect(find.text('Choose the File…'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only Ongaku: the .hive steps', (tester) async {
      ondeaInstalledFormerPackages = () async => {'com.orikami.ongaku'};
      await tester.pumpWidget(app());
      await _settle(tester);

      expect(find.textContaining('In Ongaku'), findsOneWidget);
      expect(find.text('Choose the Files…'), findsOneWidget);
      expect(find.text('Open Old App'), findsOneWidget);
    });

    testWidgets('no old app, in French: no Open button', (tester) async {
      ondeaInstalledFormerPackages = () async => const {};
      await tester.pumpWidget(app(language: 'fr'));
      await _settle(tester);

      expect(find.text('DEPUIS L\'ANCIENNE APP'), findsOneWidget);
      expect(
        find.text('Les téléchargements ne sont pas transférés.'),
        findsOneWidget,
      );
      expect(find.text('Ouvrir l\'ancienne app'), findsNothing);
      expect(find.text('Choisir le fichier…'), findsOneWidget);
    });

    testWidgets('settings row', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Builder(builder: ondeaFormerAppImportSettingsEntry),
          ),
        ),
      );
      expect(find.text('Import from Old App'), findsOneWidget);
      expect(find.text('Your Breeze or Ongaku library.'), findsOneWidget);
    });
  });
}
