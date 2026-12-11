import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_data.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';

/// Breeze 3.0 « Profils » and backups: a `.breeze` file holds the whole
/// family; one made before 3.0 still imports, into the profile in use.
void main() {
  late Directory root;
  final engine = ProfilsEngine();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('breeze_profils_backup');
    Hive.init('${root.path}/hive');
    ondeaBackupDirectory = () async => Directory('${root.path}/support');
    for (final name in {
      ...profilLibraryBoxes,
      'settings',
      'userNoBackup',
      'cache',
      ProfilsEngine.registryBox,
    }) {
      await Hive.openBox(name);
    }
    registerOndeaBackupBox(ProfilsEngine.registryBox);
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  List<String> liked() => [
    for (final s
        in Hive.box('user').get('likedSongs', defaultValue: []) as List)
      (s as Map)['ytid'] as String,
  ];

  test('a backup holds every profile and brings them all back', () async {
    await engine.recover();
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'aaaaaaaaaaa'},
    ]);
    final lea = (await engine.add(name: 'Léa'))!;
    await engine.switchTo(lea.id);
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'bbbbbbbbbbb'},
    ]);
    await engine.switchTo(BreezeProfil.mainId);
    final bytes = await createOndeaBackup();

    // Everything changes after the backup.
    await engine.switchTo(lea.id);
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'zzzzzzzzzzz'},
    ]);
    await engine.switchTo(BreezeProfil.mainId);
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'yyyyyyyyyyy'},
    ]);

    await restoreOndeaBackup(await readOndeaBackup(bytes));
    await engine.recover();
    expect(liked(), ['aaaaaaaaaaa']);
    await engine.switchTo(lea.id);
    expect(liked(), ['bbbbbbbbbbb']);
  });

  test('a backup made before 3.0 goes into the profile in use only', () async {
    await engine.recover();
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'ccccccccccc'},
    ]);
    // An old backup: `user` and `settings` only.
    final old = encodeOndeaBackup({
      'user': await _boxFile('user'),
      'settings': await _boxFile('settings'),
    }, createdAt: DateTime(2026, 6, 2));

    await Hive.box('user').put('likedSongs', [
      {'ytid': 'aaaaaaaaaaa'},
    ]);
    final lea = (await engine.add(name: 'Léa'))!;
    await engine.switchTo(lea.id);
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'bbbbbbbbbbb'},
    ]);

    await restoreOndeaBackup(await readOndeaBackup(old));
    final registry = await engine.recover();
    expect(registry.active, lea.id);
    expect(registry.profiles, hasLength(2));
    expect(liked(), ['ccccccccccc']);
    await engine.switchTo(BreezeProfil.mainId);
    expect(liked(), ['aaaaaaaaaaa']);
  });
}

Future<Uint8List> _boxFile(String name) async {
  final box = Hive.box(name);
  await box.flush();
  await box.compact();
  return File(box.path!).readAsBytes();
}
