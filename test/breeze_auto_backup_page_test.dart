import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/bibliotheque/backup_page.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_section.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_service.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

import 'support/fake_backup_folder.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  late Directory root;
  late FakeFolder folder;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('breeze_auto_page');
    Hive.init('${root.path}/hive');
    ondeaBackupDirectory = () async => Directory('${root.path}/support');
    await Hive.openBox('settings');
    await Hive.openBox('userNoBackup');
    final user = await Hive.openBox('user');
    await user.put('likedSongs', [
      {'ytid': 'a'},
    ]);
    await BreezeAutoBackup.resetForTests();
    folder = FakeFolder();
    BreezeAutoBackup.folderFor = (_) => folder;
    BreezeAutoBackup.clock = () => DateTime(2026, 12, 10, 21, 5);
    BreezeAutoBackup.backupBytes = (now) async => encodeOndeaBackup({
      'user': Uint8List(2400000),
      'settings': Uint8List(10),
    }, createdAt: now);
    BreezeAutoBackup.memoryOnly = true;
    BreezeAutoBackup.markDone = (_) async {};
    breezeAutoBackupAvailable = () => true;
    breezePickBackupFolder = () async => 'content://tree/drive';
  });

  tearDown(() async {
    await BreezeAutoBackup.resetForTests();
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    double text = 1,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: getOngakuTheme(getOngakuColorScheme(null, null)),
        locale: const Locale('fr'),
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
        home: const OndeaBackupPage(),
      ),
    );
    await _settle(tester);
  }

  /// Lets the writes started by the page finish before the boxes close.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
  }

  testWidgets('off: one switch; on: folder picked, first backup made', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('Sauvegarde automatique'), findsWidgets);
    expect(
      find.text("Chaque semaine, quand l'app est ouverte ou joue."),
      findsOneWidget,
    );
    expect(find.text('Fréquence'), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('breeze-auto-switch')),
      200,
    );
    await tester.tap(find.byKey(const ValueKey('breeze-auto-switch')));
    await _settle(tester);

    expect(BreezeAutoBackup.config.value.enabled, isTrue);
    expect(find.text('Drive'), findsOneWidget);
    expect(find.text('Fréquence'), findsOneWidget);
    expect(find.text('4 sauvegardes'), findsOneWidget);
    expect(find.textContaining('2,3 Mo'), findsOneWidget);
    expect(folder.files, hasLength(1));
    // The import lists it.
    expect(find.byKey(const ValueKey('breeze-auto-found')), findsOneWidget);
    expect(find.text('1 dans le dossier'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('folder gone: a quiet notice, switch stays on', (tester) async {
    await tester.runAsync(
      () => BreezeAutoBackup.setFolder('content://tree/sd', label: 'Musique'),
    );
    folder.folderState = BackupFolderState.missing;
    await pumpPage(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('breeze-auto-unreachable')),
      200,
    );
    expect(find.text('Dossier inaccessible'), findsOneWidget);
    expect(find.text('Choisissez-le à nouveau, ou un autre.'), findsOneWidget);
    final toggle = tester.widget<Switch>(
      find.descendant(
        of: find.byKey(const ValueKey('breeze-auto-switch')),
        matching: find.byType(Switch),
      ),
    );
    expect(toggle.value, isTrue);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  for (final (name, size, text) in [
    ('130 % text', const Size(412, 915), 1.3),
    ('cover screen 344 dp', const Size(344, 882), 1.0),
    ('cover screen at 130 %', const Size(344, 882), 1.3),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      await tester.runAsync(
        () => BreezeAutoBackup.setFolder(
          'content://tree/drive',
          label: 'Sauvegardes Breeze sur Google Drive',
        ),
      );
      BreezeAutoBackup.config.value = BreezeAutoBackup.config.value.copyWith(
        lastAt: DateTime(2026, 12, 3, 21, 5),
        lastSize: 2400000,
      );
      await pumpPage(tester, size: size, text: text);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('breeze-auto-now')),
        200,
      );
      expect(find.text('Sauvegarder maintenant'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }
}
