import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/io_service.dart';

void main() {
  test('Android backup rules exclude the actual Hive identity files', () async {
    final root = await Directory.systemTemp.createTemp('sync_backup_rules_');
    try {
      Hive.init(root.path);
      final box = await Hive.openBox('userNoBackup');
      final filename = box.path!.split(Platform.pathSeparator).last;
      expect(filename, 'usernobackup.hive');
      final lockName = filename.replaceFirst('.hive', '.lock');
      await box.close();
      // Ondéa: Hive lives in a folder of the documents directory
      // (applicationDirPath in lib/main.dart), app_flutter on Android.
      final main = await File('lib/main.dart').readAsString();
      final folder = RegExp(
        r"applicationDirPath = '\$(?:\{\(await getApplicationDocumentsDirectory\(\)\)\.path\}|documents)/(\w+)'",
      ).firstMatch(main)?.group(1);
      expect(folder, isNotNull, reason: 'applicationDirPath in lib/main.dart');
      for (final entry in {
        'backup_rules.xml': 1,
        'data_extraction_rules.xml': 2,
      }.entries) {
        final xml = await File('android/app/src/main/res/xml/${entry.key}')
            .readAsString();
        // Ondéa: downloads go with their list (userNoBackup), and their
        // size would push the whole backup over Android's limit.
        for (final dir in [FilePaths.tracksDir, FilePaths.artworksDir]) {
          final rule = 'path="app_flutter/$folder/$dir"';
          expect(rule.allMatches(xml).length, entry.value, reason: entry.key);
        }
        for (final name in [filename, lockName]) {
          final rule = 'path="app_flutter/$folder/$name"';
          expect(rule.allMatches(xml).length, entry.value, reason: entry.key);
        }
      }
    } finally {
      await Hive.close();
      await root.delete(recursive: true);
    }
  });
}
