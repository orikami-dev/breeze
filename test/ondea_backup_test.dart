import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/services/listening_stats_service.dart';

/// The Ongaku data saved in `user`, by the keys their modules use.
const _ongakuUserData = {
  'ongakuLocalSongs': [
    {'ytid': 'local:1', 'title': 'Local song', 'audioPath': '/music/a.mp3'},
  ],
  'ongakuLocalFolders': ['/music'],
  ListeningStatsService.storageKey: {
    'currentMonthKey': '2026-12',
    'currentMonth': {'totalSeconds': 600, 'songs': {}},
    'history': {},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ondea_backup_test');
    Hive.init('${root.path}/hive');
    ondeaBackupDirectory = () async => Directory('${root.path}/support');
    final user = await Hive.openBox('user');
    final settings = await Hive.openBox('settings');
    final device = await Hive.openBox('userNoBackup');
    await Hive.openBox('cache');
    await user.putAll({
      'likedSongs': [
        {'ytid': 'liked', 'title': 'Liked song'},
      ],
      'customPlaylists': [
        {'ytid': 'p1', 'title': 'Mine', 'list': []},
      ],
      'playlistFolders': [
        {'id': 'f1', 'name': 'Folder', 'playlists': []},
      ],
      ..._ongakuUserData,
    });
    await settings.putAll({
      'ongakuLibraryOrder': ['songs', 'playlists'],
      'ongakuHiddenLibraryCategories': ['albums'],
      'ondeaLibraryLayout': 'list',
      'localSyncEnabled': false,
    });
    // Through the modules themselves, so the real keys are used.
    setOngakuPalette(OngakuPalette.values.last);
    // (Set twice: the notifiers outlive each test's boxes.)
    soundEnabled.value = true;
    soundEnabled.value = false;
    crossfadeMode.value = CrossfadeMode.off;
    crossfadeMode.value = CrossfadeMode.manual;
    await device.put('offlineSongs', [
      {'ytid': 'downloaded'},
    ]);
    await Hive.box('cache').put('someCache', 'value');
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  test('a backup imports into a fresh, empty app (Breeze)', () async {
    final bytes = await createOndeaBackup();
    final backup = await readOndeaBackup(bytes);
    await Hive.box('user').clear();
    await Hive.box('settings').clear();

    await restoreOndeaBackup(backup);

    expect(Hive.box('user').get('likedSongs'), hasLength(1));
    expect(await ondeaUndoAvailableSince(), isNull);
  });

  test('a backup holds every Ongaku box and key', () async {
    final backup = await readOndeaBackup(await createOndeaBackup());
    final user = backup.contents['user']!;
    final settings = backup.contents['settings']!;

    for (final entry in _ongakuUserData.entries) {
      expect(user[entry.key], entry.value, reason: entry.key);
    }
    expect(settings['ongakuPalette'], OngakuPalette.values.last.name);
    expect(settings['ongakuSoundEnabled'], isFalse);
    expect(settings['ongakuCrossfadeMode'], 'manual');
    expect(settings['ongakuLibraryOrder'], ['songs', 'playlists']);
    expect(settings['ondeaLibraryLayout'], 'list');

    // Downloads, sync keys and caches belong to the device.
    expect(backup.contents.keys, unorderedEquals(['user', 'settings']));
    expect(ondeaBackupBoxes, isNot(contains('userNoBackup')));
    expect(ondeaBackupBoxes, isNot(contains('cache')));

    final summary = backup.summary;
    expect(summary.playlists, 1);
    expect(summary.folders, 1);
    expect(summary.likedSongs, 1);
    expect(summary.localSongs, 1);
    expect(summary.hasStats, isTrue);
    expect(summary.hasSettings, isTrue);
    expect(backup.createdAt, isNotNull);
    expect(backup.legacy, isFalse);
  });

  test('restore brings the library back and can be undone', () async {
    final file = await createOndeaBackup();
    final user = Hive.box('user');
    final settings = Hive.box('settings');

    // The library changes after the backup.
    await user.put('likedSongs', []);
    await user.delete('ongakuLocalSongs');
    await user.put('newKey', 'added later');
    await settings.put('ongakuPalette', 'other');
    await settings.put('localSyncEnabled', true);
    await settings.put('ongakuLastCrash', 'crash on this device');

    await restoreOndeaBackup(await readOndeaBackup(file));

    expect(user.get('likedSongs'), hasLength(1));
    expect(user.get('ongakuLocalSongs'), _ongakuUserData['ongakuLocalSongs']);
    expect(user.containsKey('newKey'), isFalse);
    expect(settings.get('ongakuPalette'), OngakuPalette.values.last.name);
    // This device's settings stay.
    expect(settings.get('localSyncEnabled'), isTrue);
    expect(settings.get('ongakuLastCrash'), 'crash on this device');
    expect(Hive.box('userNoBackup').get('offlineSongs'), hasLength(1));

    expect(await ondeaUndoAvailableSince(), isNotNull);
    await undoOndeaRestore();
    expect(user.get('likedSongs'), isEmpty);
    expect(user.containsKey('ongakuLocalSongs'), isFalse);
    expect(user.get('newKey'), 'added later');
    expect(settings.get('ongakuPalette'), 'other');
    expect(await ondeaUndoAvailableSince(), isNull);
  });

  test(
    'damaged or foreign files are refused before anything changes',
    () async {
      final file = await createOndeaBackup();
      final before = Map.of(Hive.box('user').toMap());

      Future<OndeaBackupError?> refusal(Uint8List bytes) async {
        try {
          await readOndeaBackup(bytes);
          return null;
        } on OndeaBackupException catch (e) {
          return e.error;
        }
      }

      final flipped = Uint8List.fromList(file)..last ^= 0xFF;
      expect(await refusal(flipped), OndeaBackupError.corrupt);
      expect(
        await refusal(Uint8List.sublistView(file, 0, file.length - 10)),
        OndeaBackupError.corrupt,
      );
      expect(
        await refusal(Uint8List.fromList([...file, 1, 2, 3])),
        OndeaBackupError.corrupt,
      );
      expect(
        await refusal(Uint8List.fromList(utf8.encode('{"likedSongs": []}'))),
        OndeaBackupError.notBackup,
      );
      expect(
        await refusal(Uint8List.fromList(utf8.encode('ONDEA-BACKUP\n'))),
        OndeaBackupError.corrupt,
      );

      // A box that is valid for its checksum but not a Hive file.
      final garbage = Uint8List.fromList(List.generate(64, (i) => i * 7));
      expect(
        await refusal(
          encodeOndeaBackup({'user': garbage}, createdAt: DateTime(2026)),
        ),
        OndeaBackupError.corrupt,
      );
      expect(
        await refusal(
          encodeOndeaBackup({'user': Uint8List(0)}, createdAt: DateTime(2026)),
        ),
        OndeaBackupError.noLibrary,
      );

      // A newer format.
      final header = utf8.encode(
        jsonEncode({'format': 'ondea-backup', 'version': 99, 'boxes': []}),
      );
      final newer = BytesBuilder()
        ..add(ascii.encode('ONDEA-BACKUP\n'))
        ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
        ..add(header);
      expect(await refusal(newer.takeBytes()), OndeaBackupError.newer);

      expect(Hive.box('user').toMap(), before);
      expect(await ondeaUndoAvailableSince(), isNull);
    },
  );

  test("Musify's user.hive and settings.hive import too", () async {
    await Hive.box('user').flush();
    await Hive.box('settings').flush();
    final userBytes = await File(Hive.box('user').path!).readAsBytes();
    final settingsBytes = await File(Hive.box('settings').path!).readAsBytes();

    final backup = await readMusifyBackup({
      'user.hive': userBytes,
      'settings.hive': settingsBytes,
    });
    expect(backup.legacy, isTrue);
    expect(backup.contents['user']!['likedSongs'], hasLength(1));
    expect(backup.contents['settings']!['ongakuCrossfadeMode'], 'manual');

    final userOnly = await readMusifyBackup({'user_2025.hive': userBytes});
    expect(userOnly.contents.keys, ['user']);

    // Ongaku's files saved twice, renamed by the phone (Breeze import).
    final renamed = await readMusifyBackup({
      'user (1).hive': userBytes,
      'Settings-2.hive': settingsBytes,
      'usernobackup.hive': settingsBytes,
    });
    expect(renamed.contents.keys.toSet(), {'user', 'settings'});
    expect(renamed.contents['user']!['likedSongs'], hasLength(1));

    await expectLater(
      readMusifyBackup({'settings.hive': settingsBytes}),
      throwsA(
        isA<OndeaBackupException>().having(
          (e) => e.error,
          'error',
          OndeaBackupError.notBackup,
        ),
      ),
    );
  });

  test('last backup date stays on the device', () async {
    expect(ondeaLastBackupAt(), isNull);
    await markOndeaBackupDone(DateTime(2026, 12, 7, 10));
    expect(ondeaLastBackupAt(), DateTime(2026, 12, 7, 10));
    expect(Hive.box('user').containsKey('ondeaLastBackupAt'), isFalse);
    expect(
      ondeaBackupFileName(DateTime(2026, 3, 4)),
      endsWith('-backup-2026-03-04.breeze'),
    );
  });

  test('backups are .breeze files; .ondea files still import', () async {
    final name = ondeaBackupFileName(DateTime(2026, 12, 10));
    expect(name, 'breeze-backup-2026-12-10.breeze');
    expect(name.endsWith('.$ondeaBackupExtension'), isTrue);
    expect(ondeaBackupImportExtensions, containsAll(['breeze', 'ondea']));
    expect(ondeaBackupImportExtensions, contains('hive'));

    final bytes = await createOndeaBackup();
    // The same file, as named by 2.3, by Breeze 2.0–2.2 and by a phone
    // that saved it twice.
    for (final picked in [
      'breeze-backup-2026-12-10.breeze',
      'breeze-backup-2026-11-02.ondea',
      'breeze-backup-2026-11-02 (1).ondea',
      'Backup',
    ]) {
      final backup = await readPickedOndeaBackup({picked: bytes});
      expect(backup.legacy, isFalse, reason: picked);
      expect(
        backup.contents['user']!['likedSongs'],
        hasLength(1),
        reason: picked,
      );
    }

    // Ongaku's pair of .hive files, as today.
    await Hive.box('user').flush();
    await Hive.box('settings').flush();
    final pair = await readPickedOndeaBackup({
      'user.hive': await File(Hive.box('user').path!).readAsBytes(),
      'settings (1).hive': await File(Hive.box('settings').path!).readAsBytes(),
    });
    expect(pair.legacy, isTrue);
    expect(pair.contents.keys.toSet(), {'user', 'settings'});

    await expectLater(
      readPickedOndeaBackup({
        'notes.breeze': Uint8List.fromList([1, 2, 3]),
      }),
      throwsA(isA<OndeaBackupException>()),
    );
  });

  test('an import made before 2.3 can still be undone', () async {
    final before = await createOndeaBackup();
    final support = Directory('${root.path}/support');
    await support.create(recursive: true);
    await File('${support.path}/before-import.ondea').writeAsBytes(before);
    expect(await ondeaUndoAvailableSince(), isNotNull);
    await Hive.box('user').put('likedSongs', []);
    await undoOndeaRestore();
    expect(Hive.box('user').get('likedSongs'), hasLength(1));
  });

  test("other features' boxes can join the backup", () async {
    expect(() => registerOndeaBackupBox('cache'), throwsArgumentError);
    expect(() => registerOndeaBackupBox('../x'), throwsArgumentError);
    registerOndeaBackupBox('radio_favourites');
    final radios = await Hive.openBox('radio_favourites');
    await radios.put('fip', {'name': 'FIP'});

    final backup = await readOndeaBackup(await createOndeaBackup());
    expect(backup.contents['radio_favourites'], {
      'fip': {'name': 'FIP'},
    });
  });
}
