import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_logic.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_service.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';

/// A folder in memory, with the failures a real one can have.
class FakeFolder implements BackupFolder {
  final files = <String, Uint8List>{};
  BackupFolderState folderState = BackupFolderState.ok;
  bool canRename = true;
  bool cutWrites = false;
  bool failWrites = false;
  final deleted = <String>[];
  int chunksWritten = 0;

  @override
  Future<BackupFolderState> state() async => folderState;

  @override
  Future<String?> label() async => 'Drive';

  @override
  Future<List<BackupFolderEntry>> list() async {
    _check();
    return [
      for (final e in files.entries)
        BackupFolderEntry(name: e.key, size: e.value.length),
    ];
  }

  void _check() {
    if (folderState != BackupFolderState.ok) throw StateError('gone');
  }

  @override
  Future<void> write(String name, Stream<Uint8List> chunks) async {
    _check();
    if (failWrites) throw StateError('disk full');
    final out = BytesBuilder();
    await for (final chunk in chunks) {
      chunksWritten++;
      out.add(chunk);
    }
    final bytes = out.takeBytes();
    files[name] = cutWrites
        ? Uint8List.sublistView(bytes, 0, bytes.length ~/ 2)
        : bytes;
  }

  @override
  Future<bool> rename(String from, String to) async {
    _check();
    if (!canRename) return false;
    files[to] = files.remove(from)!;
    return true;
  }

  @override
  Future<void> copy(String from, String to) async {
    _check();
    files[to] = Uint8List.fromList(files[from]!);
  }

  @override
  Future<Uint8List> read(String name, {int? maxBytes}) async {
    _check();
    final bytes = files[name]!;
    return maxBytes == null || maxBytes >= bytes.length
        ? bytes
        : Uint8List.sublistView(bytes, 0, maxBytes);
  }

  @override
  Future<void> delete(String name) async {
    _check();
    deleted.add(name);
    files.remove(name);
  }
}

Uint8List _backup({int size = 1000}) => encodeOndeaBackup({
  'user': Uint8List(size),
  'settings': Uint8List(10),
}, createdAt: DateTime(2026, 12, 2));

void main() {
  group('due', () {
    final last = DateTime(2026, 12, 1, 20);
    bool due(DateTime? last, DateTime now, [AutoBackupFrequency? f]) =>
        autoBackupDue(
          last: last,
          now: now,
          frequency: f ?? AutoBackupFrequency.weekly,
        );

    test('first run is due', () {
      expect(due(null, DateTime(2026, 12, 2)), isTrue);
    });

    test(
      'weekly: not after 3 days, due after a week, a few hours early ok',
      () {
        expect(due(last, last.add(const Duration(days: 3))), isFalse);
        expect(due(last, DateTime(2026, 12, 8, 9)), isTrue);
        expect(due(last, DateTime(2026, 12, 7, 20)), isFalse);
      },
    );

    test('daily and monthly', () {
      const d = AutoBackupFrequency.daily;
      expect(due(last, last.add(const Duration(hours: 12)), d), isFalse);
      expect(due(last, last.add(const Duration(hours: 21)), d), isTrue);
      const m = AutoBackupFrequency.monthly;
      expect(due(last, last.add(const Duration(days: 20)), m), isFalse);
      expect(due(last, last.add(const Duration(days: 30)), m), isTrue);
    });

    test('clock moved back: small change waits, a big one gives one', () {
      expect(due(last, last.subtract(const Duration(hours: 3))), isFalse);
      expect(due(last, last.subtract(const Duration(days: 40))), isTrue);
    });

    test('several missed periods give one backup', () {
      final now = last.add(const Duration(days: 60));
      expect(due(last, now), isTrue);
      // After that backup, the next is a week later, not right away.
      expect(due(now, now.add(const Duration(minutes: 5))), isFalse);
    });
  });

  group('own files and retention', () {
    String at(int day) => autoBackupFileName(DateTime(2026, 11, day, 21, 5));

    test('names', () {
      expect(at(3), 'breeze-auto-2026-11-03-2105.breeze');
      expect(autoBackupDateOf(at(3)), DateTime(2026, 11, 3, 21, 5));
      expect(autoBackupDateOf('${at(3)}.part'), isNotNull);
      expect(autoBackupDateOf('breeze-auto-2026-02-31-2105.breeze'), isNull);
      expect(autoBackupDateOf('breeze-backup-2026-11-03.breeze'), isNull);
      expect(autoBackupDateOf('my breeze-auto-2026-11-03-2105.breeze'), isNull);
    });

    test('only files with the pattern AND in the manifest are the app\'s', () {
      expect(isOwnAutoBackup(at(3), {at(3)}), isTrue);
      expect(isOwnAutoBackup(at(3), {}), isFalse);
      expect(isOwnAutoBackup('notes.txt', {'notes.txt'}), isFalse);
    });

    test('keeps the newest, deletes older own ones and stale .part', () {
      final names = [
        for (var d = 1; d <= 6; d++) at(d),
        '${at(7)}.part',
        'breeze-auto-2026-10-01-1200.breeze', // another phone's
        'photo.jpg',
      ];
      final written = {for (var d = 1; d <= 7; d++) at(d), '${at(7)}.part'};
      final delete = autoBackupsToDelete(
        names: [...names, at(8)],
        written: {...written, at(8)},
        keep: 4,
        justWritten: at(8),
      );
      expect(delete.toSet(), {'${at(7)}.part', at(1), at(2), at(3)});
    });

    test('the file just written is never deleted, even with keep 1', () {
      final delete = autoBackupsToDelete(
        names: [at(1), at(2)],
        written: {at(1), at(2)},
        keep: 1,
        justWritten: at(1),
      );
      expect(delete, [at(2)]);
    });
  });

  group('check of a written file', () {
    test('whole file reads, a cut one does not', () {
      final bytes = _backup();
      final head = Uint8List.sublistView(bytes, 0, 900);
      expect(
        autoBackupLooksWhole(
          head,
          size: bytes.length,
          expectedSize: bytes.length,
        ),
        isTrue,
      );
      expect(
        autoBackupLooksWhole(head, size: 500, expectedSize: bytes.length),
        isFalse,
      );
      expect(
        autoBackupLooksWhole(Uint8List(200), size: 1, expectedSize: 1),
        isFalse,
      );
    });

    test('sizes for people', () {
      expect(autoBackupSizeLabel(2500000, french: true), '2,4 Mo');
      expect(autoBackupSizeLabel(2500000, french: false), '2.4 MB');
      expect(autoBackupSizeLabel(512, french: true), '512 o');
    });
  });

  group('service', () {
    late Directory dir;
    late FakeFolder folder;
    late DateTime now;
    var notifications = 0;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('breeze_auto_backup');
      Hive.init(dir.path);
      await BreezeAutoBackup.resetForTests();
      folder = FakeFolder();
      now = DateTime(2026, 12, 10, 21);
      notifications = 0;
      BreezeAutoBackup.clock = () => now;
      BreezeAutoBackup.folderFor = (_) => folder;
      BreezeAutoBackup.backupBytes = (_) async => _backup();
      BreezeAutoBackup.notifyUnreachable = () async => notifications++;
      await BreezeAutoBackup.setFolder('content://tree/drive', label: 'Drive');
    });

    tearDown(() async {
      await BreezeAutoBackup.resetForTests();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('writes, renames, records, then is not due again', () async {
      expect(await BreezeAutoBackup.maybeRun(), AutoBackupResult.done);
      final name = autoBackupFileName(now);
      expect(folder.files.keys, [name]);
      final c = BreezeAutoBackup.config.value;
      expect(c.lastAt, now);
      expect(c.lastSize, folder.files[name]!.length);
      expect(c.written, [name]);
      expect(ondeaLastBackupAt(), isNotNull);
      // The file is a real backup, read back like an import.
      expect(isOndeaBackup(folder.files[name]!), isTrue);

      now = now.add(const Duration(days: 2));
      expect(await BreezeAutoBackup.maybeRun(), AutoBackupResult.notDue);
    });

    test('the settings survive a restart and stay out of backups', () async {
      await BreezeAutoBackup.setFrequency(AutoBackupFrequency.daily);
      await BreezeAutoBackup.setKeep(8);
      await BreezeAutoBackup.resetForTests();
      await BreezeAutoBackup.load();
      final c = BreezeAutoBackup.config.value;
      expect(c.enabled, isTrue);
      expect(c.tree, 'content://tree/drive');
      expect(c.frequency, AutoBackupFrequency.daily);
      expect(c.keep, 8);
      expect(Hive.box('userNoBackup').containsKey('breezeAutoBackup'), isTrue);
      expect(ondeaBackupBoxes, isNot(contains('userNoBackup')));
    });

    test('a folder without rename gets a copy', () async {
      folder.canRename = false;
      expect(await BreezeAutoBackup.run(), AutoBackupResult.done);
      expect(folder.files.keys, [autoBackupFileName(now)]);
    });

    test('a cut write never replaces the good ones', () async {
      final old = autoBackupFileName(DateTime(2026, 12, 1, 20));
      folder.files[old] = _backup();
      await BreezeAutoBackup.setKeep(1);
      BreezeAutoBackup.config.value = BreezeAutoBackup.config.value.copyWith(
        written: [old],
      );
      folder.cutWrites = true;
      expect(await BreezeAutoBackup.run(), AutoBackupResult.failed);
      expect(folder.files.keys, [old]);
      expect(BreezeAutoBackup.config.value.lastAt, isNull);
    });

    test('rotation keeps 4 and leaves the user\'s files', () async {
      for (var d = 1; d <= 5; d++) {
        now = DateTime(2026, 11, d * 7, 21);
        expect(await BreezeAutoBackup.maybeRun(), AutoBackupResult.done);
      }
      folder.files['breeze-auto-2026-01-01-1200.breeze'] = _backup();
      folder.files['notes.txt'] = Uint8List(3);
      now = DateTime(2026, 12, 20, 21);
      expect(await BreezeAutoBackup.maybeRun(), AutoBackupResult.done);
      final own = folder.files.keys
          .where((n) => n.startsWith('breeze-auto-2026-1') && n != '')
          .where((n) => !n.startsWith('breeze-auto-2026-01'))
          .toList();
      expect(own, hasLength(4));
      expect(folder.files, contains('breeze-auto-2026-01-01-1200.breeze'));
      expect(folder.files, contains('notes.txt'));
      expect(BreezeAutoBackup.config.value.written, hasLength(4));
    });

    test(
      'unreachable: one notice, one notification, switch stays on',
      () async {
        folder.folderState = BackupFolderState.denied;
        expect(await BreezeAutoBackup.run(), AutoBackupResult.unreachable);
        now = now.add(const Duration(days: 1));
        expect(await BreezeAutoBackup.run(), AutoBackupResult.unreachable);
        expect(notifications, 1);
        expect(BreezeAutoBackup.config.value.unreachable, isTrue);
        expect(BreezeAutoBackup.config.value.enabled, isTrue);

        // Back (folder chosen again): the notice goes, next loss notifies.
        folder.folderState = BackupFolderState.ok;
        await BreezeAutoBackup.refreshState();
        expect(BreezeAutoBackup.config.value.unreachable, isFalse);
        expect(await BreezeAutoBackup.run(), AutoBackupResult.done);
      },
    );

    test('folder lost in the middle of a write', () async {
      folder.failWrites = true;
      expect(await BreezeAutoBackup.run(), AutoBackupResult.failed);
      folder.failWrites = false;
      // Tried again later, not at once.
      expect(await BreezeAutoBackup.maybeRun(), AutoBackupResult.notDue);
      now = now.add(const Duration(hours: 2));
      expect(await BreezeAutoBackup.maybeRun(), AutoBackupResult.done);
    });

    test('found lists the automatic backups, newest first', () async {
      folder.files['breeze-auto-2026-11-01-1000.breeze'] = _backup();
      folder.files['breeze-auto-2026-12-01-1000.breeze'] = _backup();
      folder.files['breeze-auto-2026-12-02-1000.breeze.part'] = _backup();
      folder.files['other.breeze'] = _backup();
      final found = await BreezeAutoBackup.found();
      expect(found.map((e) => e.name), [
        'breeze-auto-2026-12-01-1000.breeze',
        'breeze-auto-2026-11-01-1000.breeze',
      ]);
      final bytes = await BreezeAutoBackup.readFound(found.first.name);
      expect(isOndeaBackup(bytes), isTrue);
    });

    test('a large library is written in many small pieces, quickly', () async {
      // About 20 MB, far more than a real library.
      final big = _backup(size: 20 * 1024 * 1024);
      BreezeAutoBackup.backupBytes = (_) async => big;
      final watch = Stopwatch()..start();
      expect(await BreezeAutoBackup.run(), AutoBackupResult.done);
      watch.stop();
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      // The channel side splits a chunk into 256 KB calls.
      expect(ChannelBackupFolder.chunkBytes, 256 * 1024);
    });

    test('the export of a large library leaves the UI thread free', () async {
      final user = await Hive.openBox('user');
      await Hive.openBox('settings');
      await user.put('likedSongs', [
        for (var i = 0; i < 20000; i++)
          {
            'ytid': 'id$i',
            'title': 'Un titre assez long numéro $i',
            'artist': 'Artiste $i',
            'image': 'https://i.ytimg.com/vi/id$i/hqdefault.jpg',
          },
      ]);
      // The event loop must keep ticking (a frame is 16 ms).
      var longest = Duration.zero;
      var last = DateTime.now();
      final ticker = Timer.periodic(const Duration(milliseconds: 4), (_) {
        final t = DateTime.now();
        if (t.difference(last) > longest) longest = t.difference(last);
        last = t;
      });
      final watch = Stopwatch()..start();
      final bytes = await BreezeAutoBackup.defaultBackupBytes(now);
      watch.stop();
      ticker.cancel();
      expect(bytes.length, greaterThan(1000000));
      expect((await readOndeaBackup(bytes)).summary.likedSongs, 20000);
      // ignore: avoid_print
      print(
        'Large library: ${bytes.length} bytes in ${watch.elapsedMilliseconds}'
        ' ms, longest pause of the UI thread ${longest.inMilliseconds} ms',
      );
      expect(longest, lessThan(const Duration(milliseconds: 400)));
    });
  });
}
