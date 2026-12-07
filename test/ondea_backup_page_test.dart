import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/backup_page.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';

/// Lets the page's file checks (real input and output) finish.
Future<void> _settleFiles(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ondea_backup_page');
    Hive.init('${root.path}/hive');
    ondeaBackupDirectory = () async => Directory('${root.path}/support');
    await Hive.openBox('settings');
    await Hive.openBox('userNoBackup');
    final user = await Hive.openBox('user');
    await user.put('likedSongs', [
      {'ytid': 'a'},
    ]);
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  testWidgets('first visit: no backup yet, nothing to undo', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OndeaBackupPage()));
    await _settleFiles(tester);

    expect(find.text('Backup'), findsOneWidget);
    expect(find.text('No backup yet'), findsOneWidget);
    expect(
      find.text('Your last backup is more than a month old.'),
      findsOneWidget,
    );
    expect(find.text('Export Library'), findsOneWidget);
    expect(find.text('Send a Backup…'), findsOneWidget);
    expect(find.text('Import a Backup…'), findsOneWidget);
    expect(find.text('Go back to the library before the import'), findsNothing);
  });

  testWidgets('after a backup and an import', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await markOndeaBackupDone(DateTime.now());
      final backup = await readOndeaBackup(await createOndeaBackup());
      await restoreOndeaBackup(backup);
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Builder(builder: ondeaBackupSettingsEntry)),
      ),
    );
    expect(find.text('Backup and Restore'), findsOneWidget);
    expect(find.textContaining('Last backup: '), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: OndeaBackupPage()));
    await _settleFiles(tester);
    expect(find.text('No backup yet'), findsNothing);
    expect(
      find.text('Your last backup is more than a month old.'),
      findsNothing,
    );
    expect(
      find.text('Go back to the library before the import'),
      findsOneWidget,
    );
  });

  testWidgets('settings row before any backup', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const Scaffold(body: Builder(builder: ondeaBackupSettingsEntry)),
        // Large text must not break the row.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
      ),
    );
    expect(find.text('Never backed up'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
