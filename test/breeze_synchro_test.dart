import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/ongaku/synchro/synchro_logic.dart';
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/library_merge_service.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync/sync_merge.dart';

import 'local_sync/fixtures.dart';

/// A folder in memory, as the Storage Access Framework shows one.
class _Folder implements BackupFolder {
  final files = <String, Uint8List>{};
  final modified = <String, DateTime>{};
  var writes = 0;
  BackupFolderState current = BackupFolderState.ok;

  @override
  Future<BackupFolderState> state() async => current;

  @override
  Future<String?> label() async => 'Drive';

  @override
  Future<List<BackupFolderEntry>> list() async => [
    for (final e in files.entries)
      BackupFolderEntry(
        name: e.key,
        size: e.value.length,
        modified: modified[e.key],
      ),
  ];

  @override
  Future<void> write(String name, Stream<Uint8List> chunks) async {
    writes++;
    final out = BytesBuilder();
    await for (final c in chunks) {
      out.add(c);
    }
    files[name] = out.takeBytes();
    modified[name] = DateTime.now();
  }

  @override
  Future<bool> rename(String from, String to) async {
    files[to] = files.remove(from)!;
    modified[to] = DateTime.now();
    return true;
  }

  @override
  Future<void> copy(String from, String to) async => files[to] = files[from]!;

  @override
  Future<Uint8List> read(String name, {int? maxBytes}) async {
    final bytes = files[name]!;
    return maxBytes == null || bytes.length <= maxBytes
        ? bytes
        : Uint8List.sublistView(bytes, 0, maxBytes);
  }

  @override
  Future<void> delete(String name) async => files.remove(name);
}

void main() {
  late Directory directory;
  late _Folder folder;
  const profil = BreezeProfil(id: BreezeProfil.mainId, name: 'Maman');
  final key = profilSyncKey(profil.name);
  const otherTag = 'bbbbbbbbbbbb';

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_synchro');
    Hive.init(directory.path);
    for (final name in ['user', 'userNoBackup', 'settings', 'cache']) {
      await Hive.openBox(name);
    }
  });

  setUp(() async {
    LibraryMergeService.fault = null;
    listeningStatsService.reload();
    userLikedRadioStations.value = [];
    for (final name in ['user', 'userNoBackup', 'settings', 'cache']) {
      await Hive.box(name).clear();
    }
    await Hive.box('userNoBackup').put('localSyncDeviceId', 'a' * 32);
    folder = _Folder();
    BreezeSynchro.reset();
    BreezeSynchro.folderFor = (_) => folder;
    BreezeSynchro.profile = () => profil;
    BreezeSynchro.clock = DateTime.now;
    await BreezeSynchro.load();
    await BreezeSynchro.setEnabledQuietly('content://tree/drive');
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Uint8List remoteFile(
    Map<String, dynamic> library, {
    String device = otherTag,
    String? profile,
    DateTime? writtenAt,
  }) => SynchroFile(
    device: device,
    profile: profile ?? key,
    writtenAt: writtenAt ?? DateTime.now(),
    library: library,
  ).encode();

  List<String> liked() => [
    for (final s
        in Hive.box('user').get('likedSongs', defaultValue: []) as List)
      (s as Map)['ytid'] as String,
  ];

  test('names: one file per device and profile, others ignored', () {
    expect(
      synchroFileName('maman', 'aaaaaaaaaaaa'),
      'breeze-sync-maman-aaaaaaaaaaaa.json',
    );
    expect(
      synchroDeviceOf('breeze-sync-maman-aaaaaaaaaaaa.json', 'maman'),
      'aaaaaaaaaaaa',
    );
    expect(
      synchroDeviceOf('breeze-sync-lea-aaaaaaaaaaaa.json', 'maman'),
      isNull,
    );
    expect(
      synchroDeviceOf('breeze-sync-maman-aaaaaaaaaaaa.json.part', 'maman'),
      isNull,
    );
    expect(synchroDeviceOf('../breeze-sync-maman-a.json', 'maman'), isNull);
    expect(() => synchroFileName('../x', 'aaaaaaaaaaaa'), throwsArgumentError);
    expect(synchroDeviceTag('0123456789ABCDEF'), '0123456789ab');
  });

  test('due: every few minutes, a clock put back runs', () {
    final now = DateTime(2026, 12, 10, 12);
    expect(synchroDue(lastRun: null, now: now), isTrue);
    expect(
      synchroDue(lastRun: now.subtract(const Duration(minutes: 2)), now: now),
      isFalse,
    );
    expect(
      synchroDue(lastRun: now.subtract(const Duration(minutes: 6)), now: now),
      isTrue,
    );
    expect(
      synchroDue(lastRun: now.add(const Duration(hours: 3)), now: now),
      isTrue,
    );
  });

  test('hostile files are refused', () {
    const name = 'breeze-sync-maman-bbbbbbbbbbbb.json';
    Uint8List json(Object value) =>
        Uint8List.fromList(utf8.encode(jsonEncode(value)));
    void refused(
      Uint8List bytes,
      SynchroFileProblem problem, {
      String file = name,
    }) {
      expect(
        () => decodeSynchroFile(bytes, name: file, profile: 'maman'),
        throwsA(
          isA<SynchroFileException>().having((e) => e.problem, 'p', problem),
        ),
      );
    }

    refused(Uint8List.fromList([0xff, 0xfe, 1]), SynchroFileProblem.notJson);
    refused(json([1, 2]), SynchroFileProblem.notSynchro);
    refused(
      json({'format': 'breeze-sync', 'version': 99}),
      SynchroFileProblem.newer,
    );
    // Inside and name disagree: a copy is not another device.
    refused(
      json({
        'format': 'breeze-sync',
        'version': 1,
        'device': 'cccccccccccc',
        'profile': 'maman',
        'writtenAt': '2026-12-10T10:00:00Z',
        'library': {},
      }),
      SynchroFileProblem.mismatch,
    );
    refused(Uint8List(synchroMaxFileBytes + 1), SynchroFileProblem.tooLarge);
    // A clock far ahead is shown as now, nothing more.
    final now = DateTime(2026, 12, 10);
    final file = decodeSynchroFile(
      json({
        'format': 'breeze-sync',
        'version': 1,
        'device': 'bbbbbbbbbbbb',
        'profile': 'maman',
        'writtenAt': '2099-01-01T00:00:00Z',
        'library': {},
      }),
      name: name,
      profile: 'maman',
      now: now,
    );
    expect(file.writtenAt, now.toLocal());
  });

  test('two devices: each one gets the other one\'s favourites', () async {
    await Hive.box('user').put('likedSongs', [song('aaaaaaaaaaa')]);
    folder.files[synchroFileName(key, otherTag)] = remoteFile(
      payload(
        document({
          'likedSongs': [song('bbbbbbbbbbb')],
        }),
      ),
    );

    expect(await BreezeSynchro.run(), SynchroResult.done);
    expect(liked(), containsAll(['aaaaaaaaaaa', 'bbbbbbbbbbb']));
    final mine = synchroFileName(key, synchroDeviceTag('a' * 32));
    expect(folder.files.containsKey(mine), isTrue);
    expect(folder.files.keys.any((n) => n.endsWith('.part')), isFalse);
    final status = BreezeSynchro.config.value.statusOf(profil.id);
    expect(status.devices.single.tag, otherTag);
    expect(status.merged, 1);
    expect(status.ignored, 0);

    // Same library, same file: not written again (no needless upload).
    final writes = folder.writes;
    expect(await BreezeSynchro.run(), SynchroResult.done);
    expect(folder.writes, writes);
  });

  test('a deletion on another device comes as a tombstone', () async {
    await Hive.box('user')
        .put('likedSongs', [song('aaaaaaaaaaa'), song('ccccccccccc')]);
    await BreezeSynchro.run();
    final mine = synchroFileName(key, synchroDeviceTag('a' * 32));
    // The other device read this file, then unliked one song.
    final remote = decodeSynchroFile(
      folder.files[mine]!,
      name: mine,
      profile: key,
    );
    final doc = SyncDocument.fromMap(
      remote.library['document'] as Map<String, dynamic>,
    );
    final baseline = doc.materialize();
    doc.capture(
      {
        ...baseline,
        'likedSongs': [song('ccccccccccc')],
      },
      baseline,
      'device-b',
    );
    folder.files[synchroFileName(key, otherTag)] = remoteFile(payload(doc));

    await BreezeSynchro.run();
    expect(liked(), ['ccccccccccc']);
  });

  test('damaged, hostile and oversized files are left aside', () async {
    await Hive.box('user').put('likedSongs', [song('aaaaaaaaaaa')]);
    folder.files[synchroFileName(key, 'cccccccccccc')] = Uint8List.fromList(
      utf8.encode('{"format":"breeze-sync","version":1'),
    );
    // A record whose clock would win every conflict for good.
    folder.files[synchroFileName(key, 'dddddddddddd')] = remoteFile({
      'schemaVersion': 3,
      'categories': ['favourites'],
      'document': {'version': 3, 'clock': 1 << 60, 'records': {}},
    }, device: 'dddddddddddd');
    folder.files[synchroFileName(key, 'eeeeeeeeeeee')] = Uint8List(
      synchroMaxFileBytes + 1,
    );
    // The file of another profile is not this one's business.
    folder.files[synchroFileName('lea', otherTag)] = remoteFile(
      payload(
        document({
          'likedSongs': [song('eeeeeeeeeee')],
        }),
      ),
      profile: 'lea',
    );

    expect(await BreezeSynchro.run(), SynchroResult.done);
    expect(liked(), ['aaaaaaaaaaa']);
    final status = BreezeSynchro.config.value.statusOf(profil.id);
    expect(status.ignored, 3);
    expect(status.devices, isEmpty);
  });

  test('this device\'s file of a renamed profile goes, others stay', () async {
    final myTag = synchroDeviceTag('a' * 32);
    folder.files[synchroFileName('ancien', myTag)] = Uint8List(3);
    folder.files[synchroFileName('ancien', otherTag)] = Uint8List(3);
    await BreezeSynchro.run();
    expect(folder.files.containsKey(synchroFileName('ancien', myTag)), isFalse);
    expect(
      folder.files.containsKey(synchroFileName('ancien', otherTag)),
      isTrue,
    );
    expect(folder.files.containsKey(synchroFileName(key, myTag)), isTrue);
  });

  test('a folder gone is said, nothing breaks', () async {
    folder.current = BackupFolderState.missing;
    expect(await BreezeSynchro.run(), SynchroResult.unreachable);
    expect(BreezeSynchro.config.value.unreachable, isTrue);
  });

  test('settings survive a restart; damaged values are dropped', () {
    final config = SynchroConfig.fromJson({
      'enabled': true,
      'tree': 'file:///etc',
      'profiles': {
        'main': {
          'lastAt': 'x',
          'devices': [
            {'tag': 'zz', 'writtenAt': 'y'},
            {'tag': 'bbbbbbbbbbbb', 'writtenAt': '2026-12-10T10:00:00Z'},
          ],
          'merged': -4,
        },
      },
    });
    expect(config.tree, isNull);
    final status = config.statusOf('main');
    expect(status.lastAt, isNull);
    expect(status.devices.single.shortName, 'BBBB');
    expect(status.merged, 0);
  });
}
