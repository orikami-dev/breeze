import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_data.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';

/// Breeze 3.0 « Profils »: migration, switch, isolation, recovery, delete.
void main() {
  late Directory dir;
  late ProfilsEngine engine;

  Future<void> openAll() async {
    for (final name in {
      ...profilLibraryBoxes,
      'settings',
      'userNoBackup',
      'cache',
      ProfilsEngine.registryBox,
    }) {
      await Hive.openBox(name);
    }
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('breeze_profils_test');
    Hive.init(dir.path);
    await openAll();
    engine = ProfilsEngine();
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> fillLibrary() async {
    await Hive.box('user').putAll({
      'likedSongs': [
        {'ytid': 'aaaaaaaaaaa', 'title': 'A'},
      ],
      'customPlaylists': [
        {'title': 'Route', 'list': []},
      ],
      'recentlyPlayedSongs': [
        {'ytid': 'bbbbbbbbbbb'},
      ],
      'wrappedListeningStats': {'2026-12': 42},
    });
    await Hive.box('ondea_reco').put('taste', {'artist': 3});
    await Hive.box('ondea_resume').put('queue', {'songs': 1});
    await Hive.box('settings').putAll({
      'ongakuPalette': 'aurora',
      'ongakuCrossfadeSeconds': 8,
      'languageCode': 'fr',
      'ondeaDownloadRoot': '/sdcard',
    });
    await Hive.box('userNoBackup').putAll({
      'offlineSongs': [
        {'ytid': 'aaaaaaaaaaa', 'audioPath': '/x/aaaaaaaaaaa.m4a'},
      ],
      'ondeaScrobbleAccounts': {'lastfm': 'secret-token'},
      'localSyncDeviceId': 'device-1',
    });
  }

  test('first start: the library as it is becomes the first profile', () async {
    await fillLibrary();
    final before = Map.of(Hive.box('user').toMap());

    final registry = await engine.recover(firstName: 'Moi');

    expect(registry.active, BreezeProfil.mainId);
    expect(registry.profiles.single.name, 'Moi');
    expect(Hive.box('user').toMap(), before);
    expect(Hive.box('settings').get('ongakuPalette'), 'aurora');
    // Ids stay: a second start changes nothing.
    final again = await engine.recover(firstName: 'Me');
    expect(again.active, BreezeProfil.mainId);
    expect(again.profiles.single.name, 'Moi');
    expect(again.profiles.single.id, registry.profiles.single.id);
  });

  test('switch: each profile keeps its own data, nothing is lost', () async {
    await fillLibrary();
    await engine.recover();
    final mainUser = Map.of(Hive.box('user').toMap());
    final b = (await engine.add(name: 'Léa', color: 2, emoji: '🎧'))!;

    await engine.switchTo(b.id);
    expect((await engine.load()).active, b.id);
    // A new profile starts empty, with default personal settings.
    expect(Hive.box('user').isEmpty, isTrue);
    expect(Hive.box('ondea_reco').isEmpty, isTrue);
    expect(Hive.box('ondea_resume').isEmpty, isTrue);
    expect(Hive.box('settings').containsKey('ongakuPalette'), isFalse);
    expect(Hive.box('userNoBackup').containsKey('offlineSongs'), isFalse);
    expect(
      Hive.box('userNoBackup').containsKey('ondeaScrobbleAccounts'),
      isFalse,
    );
    // Device settings stay.
    expect(Hive.box('settings').get('languageCode'), 'fr');
    expect(Hive.box('settings').get('ondeaDownloadRoot'), '/sdcard');
    expect(Hive.box('userNoBackup').get('localSyncDeviceId'), 'device-1');

    // Léa's own library.
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'ccccccccccc'},
    ]);
    await Hive.box('settings').put('ongakuPalette', 'ocean');

    await engine.switchTo(BreezeProfil.mainId);
    expect(Hive.box('user').toMap(), mainUser);
    expect(Hive.box('settings').get('ongakuPalette'), 'aurora');
    expect(Hive.box('settings').get('ongakuCrossfadeSeconds'), 8);
    expect(Hive.box('ondea_reco').get('taste'), {'artist': 3});
    expect(Hive.box('userNoBackup').get('ondeaScrobbleAccounts'), {
      'lastfm': 'secret-token',
    });
    // The snapshot of the profile in use is dropped (no stale copy).
    expect(
      Hive.box(ProfilsEngine.registryBox)
          .containsKey(ProfilsEngine.libraryKey(BreezeProfil.mainId)),
      isFalse,
    );

    await engine.switchTo(b.id);
    expect(Hive.box('user').get('likedSongs'), [
      {'ytid': 'ccccccccccc'},
    ]);
    expect(Hive.box('settings').get('ongakuPalette'), 'ocean');
  });

  test('device-side keys never go into the backed-up box', () async {
    await fillLibrary();
    await engine.recover();
    final b = (await engine.add(name: 'B'))!;
    await engine.switchTo(b.id);
    final stored = Hive.box(ProfilsEngine.registryBox).toMap().toString();
    expect(stored.contains('secret-token'), isFalse);
    expect(stored.contains('offlineSongs'), isFalse);
    expect(
      Hive.box('userNoBackup')
          .get(ProfilsEngine.deviceKey(BreezeProfil.mainId)),
      isA<Map>(),
    );
  });

  for (final stage in ['saved', 'noted']) {
    test('a switch cut short ($stage) ends whole at the next start', () async {
      await fillLibrary();
      await engine.recover();
      final mainUser = Map.of(Hive.box('user').toMap());
      final b = (await engine.add(name: 'B'))!;

      await expectLater(
        engine.switchTo(
          b.id,
          fault: (s) async {
            if (s == stage) throw StateError('killed');
          },
        ),
        throwsStateError,
      );
      final registry = await engine.recover();
      if (stage == 'saved') {
        // Not noted yet: the profile in use stays, whole.
        expect(registry.active, BreezeProfil.mainId);
        expect(Hive.box('user').toMap(), mainUser);
        expect(
          Hive.box('userNoBackup')
              .containsKey(ProfilsEngine.deviceKey(BreezeProfil.mainId)),
          isFalse,
        );
      } else {
        expect(registry.active, b.id);
        expect(Hive.box('user').isEmpty, isTrue);
        await engine.switchTo(BreezeProfil.mainId);
        expect(Hive.box('user').toMap(), mainUser);
      }
      expect(
        Hive.box('userNoBackup').containsKey(ProfilsEngine.switchKey),
        isFalse,
      );
    });
  }

  test('a switch cut during the apply finishes at the next start', () async {
    await fillLibrary();
    await engine.recover();
    final b = (await engine.add(name: 'B'))!;
    await engine.switchTo(b.id);
    await Hive.box('user').put('likedSongs', [
      {'ytid': 'ddddddddddd'},
    ]);
    // Back to main, then cut after part of the boxes changed.
    final store = Hive.box(ProfilsEngine.registryBox);
    final device = Hive.box('userNoBackup');
    await store.put(
      ProfilsEngine.libraryKey(b.id),
      await engine.captureLibrary(),
    );
    await device.put(
      ProfilsEngine.deviceKey(b.id),
      await engine.captureDevice(),
    );
    await device.put(ProfilsEngine.switchKey, {
      'from': b.id,
      'to': BreezeProfil.mainId,
    });
    final mainSnapshot =
        store.get(ProfilsEngine.libraryKey(BreezeProfil.mainId)) as Map;
    // Only `user` was put back before the app stopped.
    await Hive.box('user')
        .putAll((mainSnapshot['boxes'] as Map)['user'] as Map);

    final registry = await engine.recover();
    expect(registry.active, BreezeProfil.mainId);
    expect(
      (Hive.box('user').get('likedSongs') as List).single['ytid'],
      'aaaaaaaaaaa',
    );
    expect(Hive.box('settings').get('ongakuPalette'), 'aurora');
    await engine.switchTo(b.id);
    expect(
      (Hive.box('user').get('likedSongs') as List).single['ytid'],
      'ddddddddddd',
    );
  });

  test(
    'delete: only another profile, files kept when another uses them',
    () async {
      await fillLibrary();
      await engine.recover();
      final b = (await engine.add(name: 'B'))!;
      final c = (await engine.add(name: 'C'))!;
      await engine.switchTo(b.id);
      await Hive.box('userNoBackup').put('offlineSongs', [
        {'ytid': 'aaaaaaaaaaa'},
        {'ytid': 'eeeeeeeeeee'},
      ]);
      await engine.switchTo(c.id);

      expect(await engine.delete(c.id), isNull, reason: 'profile in use');
      final freed = await engine.delete(b.id);
      // aaaa is main's too: only eeee can go.
      expect(freed, ['eeeeeeeeeee']);
      final registry = await engine.load();
      expect(registry.profiles.map((p) => p.id), [BreezeProfil.mainId, c.id]);
      expect(
        Hive.box('userNoBackup').containsKey(ProfilsEngine.deviceKey(b.id)),
        isFalse,
      );
      expect(
        Hive.box(ProfilsEngine.registryBox)
            .containsKey(ProfilsEngine.libraryKey(b.id)),
        isFalse,
      );
    },
  );

  test('downloads of other profiles are found, not downloaded twice', () async {
    await fillLibrary();
    await engine.recover();
    final b = (await engine.add(name: 'B'))!;
    await engine.switchTo(b.id);
    expect(await engine.downloadedByOthers(), {'aaaaaaaaaaa'});
    final entry = await engine.downloadElsewhere('aaaaaaaaaaa');
    expect(entry?['audioPath'], '/x/aaaaaaaaaaa.m4a');
    expect(await engine.downloadElsewhere('zzzzzzzzzzz'), isNull);
  });

  test('a backup import that changes the profile in use swaps the device '
      'keys', () async {
    await fillLibrary();
    await engine.recover();
    final b = (await engine.add(name: 'B'))!;
    await engine.switchTo(b.id);
    await Hive.box('userNoBackup').put('offlineSongs', [
      {'ytid': 'fffffffffff'},
    ]);
    // An import put a family backup made while main was in use.
    final registry = await engine.load();
    await Hive.box(ProfilsEngine.registryBox).put(
      ProfilsEngine.registryKey,
      registry.copyWith(active: BreezeProfil.mainId).toMap(),
    );
    await engine.recover();
    expect(
      (Hive.box('userNoBackup').get('offlineSongs') as List).single['ytid'],
      'aaaaaaaaaaa',
    );
    await engine.switchTo(b.id);
    expect(
      (Hive.box('userNoBackup').get('offlineSongs') as List).single['ytid'],
      'fffffffffff',
    );
  });

  test('hostile registry values are refused or cleaned', () async {
    expect(ProfilsRegistry.fromMap('x'), isNull);
    expect(ProfilsRegistry.fromMap({'profiles': []}), isNull);
    final registry = ProfilsRegistry.fromMap({
      'active': '../etc',
      'profiles': [
        {'id': 'main', 'name': '  Maman\u0000  ', 'color': 99, 'emoji': '<b>'},
        {'id': 'main', 'name': 'Twice'},
        {'id': 'BAD ID', 'name': 'x'},
        for (var i = 0; i < 20; i++) {'id': 'p$i', 'name': 'P$i'},
      ],
    })!;
    expect(registry.active, 'main');
    expect(registry.profiles.first.name, 'Maman');
    expect(registry.profiles.first.color, 0);
    expect(registry.profiles.first.emoji, '');
    expect(registry.profiles.length, BreezeProfil.maxCount);
  });

  test('a damaged snapshot value never reaches the app', () async {
    await fillLibrary();
    await engine.recover();
    final b = (await engine.add(name: 'B'))!;
    await Hive.box(ProfilsEngine.registryBox)
        .put(ProfilsEngine.libraryKey(b.id), {
          'boxes': {
            'user': {'likedSongs': 'not a list'},
          },
          'settings': {'languageCode': 'xx', 'ongakuPalette': 'ocean'},
        });
    await engine.switchTo(b.id);
    expect(Hive.box('settings').get('languageCode'), 'fr');
    expect(Hive.box('settings').get('ongakuPalette'), 'ocean');
    expect(Hive.box('user').containsKey('likedSongs'), isFalse);
  });

  test('names, sync keys and ids', () {
    expect(cleanProfilName('  Jean   Pierre  '), 'Jean Pierre');
    expect(cleanProfilName('x' * 60).length, BreezeProfil.maxName);
    expect(profilSyncKey('Maman '), profilSyncKey('maman'));
    expect(profilSyncKey('Léa'), 'lea');
    expect(profilSyncKey('🎧'), 'profil');
    final id = BreezeProfil.newId(['main']);
    expect(BreezeProfil.isValidId(id), isTrue);
    expect(const BreezeProfil(id: 'a', name: 'zoé').badge, 'Z');
    expect(const BreezeProfil(id: 'a', name: 'zoé', emoji: '🎧').badge, '🎧');
  });
}
