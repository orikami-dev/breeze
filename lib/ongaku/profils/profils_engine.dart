/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_data.dart';
import 'package:musify/ongaku/securite/backup_schema.dart';

/// Breeze 3.0 « Profils »: the list of profiles and the switch from one to
/// another, on Hive only (no Flutter): tests run it on real boxes.
///
/// Where things are:
/// * box `breeze_profils` (in backups, so a backup holds the whole
///   family): `registry` (the profiles and the one in use) and, for each
///   profile not in use, `library:<id>` (its boxes and settings);
/// * box `userNoBackup` (never in backups): `breezeProfil:<id>` (the
///   device-side keys of a profile not in use), `breezeProfilsLive` (whose
///   device-side keys are in place) and `breezeProfilsSwitch` (a switch
///   under way, finished at the next start if the app stopped during it).
///
/// A switch writes the profile in use into its snapshot first, then notes
/// the switch, then puts the next profile in place (new values first, then
/// the keys that are gone: idempotent), then marks it in use and drops its
/// snapshot. Cut anywhere, [recover] ends in one whole profile, never a
/// mix, never a loss.
class ProfilsEngine {
  ProfilsEngine({Future<Box> Function(String name)? open})
    : _openBox = open ?? _defaultOpen;

  static const registryBox = 'breeze_profils';
  static const deviceBox = 'userNoBackup';
  static const settingsBox = 'settings';
  static const registryKey = 'registry';
  static const switchKey = 'breezeProfilsSwitch';
  static const liveKey = 'breezeProfilsLive';
  static const _version = 1;

  static String libraryKey(String id) => 'library:$id';
  static String deviceKey(String id) => 'breezeProfil:$id';

  final Future<Box> Function(String name) _openBox;

  static Future<Box> _defaultOpen(String name) async =>
      Hive.isBoxOpen(name) ? Hive.box(name) : Hive.openBox(name);

  // ------------------------------------------------------------ registry

  /// The profiles and the one in use. The first time (an update to 3.0, or
  /// a new install), the library as it is becomes the first profile,
  /// named [firstName]: nothing moves, nothing is lost.
  Future<ProfilsRegistry> load({String firstName = 'Moi'}) async {
    final box = await _openBox(registryBox);
    final registry = ProfilsRegistry.fromMap(box.get(registryKey));
    if (registry != null) return registry;
    final first = ProfilsRegistry(
      active: BreezeProfil.mainId,
      profiles: [
        BreezeProfil(
          id: BreezeProfil.mainId,
          name: cleanProfilName(firstName).isEmpty
              ? 'Moi'
              : cleanProfilName(firstName),
          createdAt: DateTime.now(),
        ),
      ],
    );
    await box.put(registryKey, first.toMap());
    await box.flush();
    final device = await _openBox(deviceBox);
    await device.put(liveKey, first.active);
    await device.flush();
    return first;
  }

  Future<void> _saveRegistry(ProfilsRegistry registry) async {
    final box = await _openBox(registryBox);
    await box.put(registryKey, registry.toMap());
    await box.flush();
  }

  /// Adds a profile (empty library, default settings). Null when there are
  /// already [BreezeProfil.maxCount] or the name is empty.
  Future<BreezeProfil?> add({
    required String name,
    int color = 0,
    String emoji = '',
  }) async {
    final registry = await load();
    final clean = cleanProfilName(name);
    if (clean.isEmpty || registry.profiles.length >= BreezeProfil.maxCount) {
      return null;
    }
    final profil = BreezeProfil(
      id: BreezeProfil.newId(registry.profiles.map((p) => p.id)),
      name: clean,
      color: color.clamp(0, profilColors.length - 1),
      emoji: cleanProfilEmoji(emoji),
      createdAt: DateTime.now(),
    );
    await _saveRegistry(
      registry.copyWith(profiles: [...registry.profiles, profil]),
    );
    return profil;
  }

  /// Renames or recolours a profile. False when it does not exist or the
  /// name is empty.
  Future<bool> update(
    String id, {
    String? name,
    int? color,
    String? emoji,
  }) async {
    final registry = await load();
    final index = registry.profiles.indexWhere((p) => p.id == id);
    if (index < 0) return false;
    final clean = name == null ? null : cleanProfilName(name);
    if (clean != null && clean.isEmpty) return false;
    final profiles = [...registry.profiles];
    profiles[index] = profiles[index].copyWith(
      name: clean,
      color: color?.clamp(0, profilColors.length - 1),
      emoji: emoji == null ? null : cleanProfilEmoji(emoji),
    );
    await _saveRegistry(registry.copyWith(profiles: profiles));
    return true;
  }

  // ---------------------------------------------------------- snapshots

  /// The profile in use, as a snapshot: its boxes and personal settings.
  Future<Map<String, Object?>> captureLibrary() async {
    final boxes = <String, Object?>{};
    for (final name in profilLibraryBoxes) {
      final box = await _openBox(name);
      boxes[name] = Map<dynamic, dynamic>.of(box.toMap());
    }
    final settings = await _openBox(settingsBox);
    return {
      'boxes': boxes,
      'settings': {
        for (final key in profilSettingKeys)
          if (settings.containsKey(key)) key: settings.get(key),
      },
    };
  }

  /// The device-side keys of the profile in use.
  Future<Map<String, Object?>> captureDevice() async {
    final device = await _openBox(deviceBox);
    return {
      for (final key in profilDeviceKeys)
        if (device.containsKey(key)) key: device.get(key),
    };
  }

  /// Puts [snapshot] in place of the profile in use (an empty or missing
  /// snapshot gives an empty library and default settings).
  Future<void> applyLibrary(Map? snapshot) async {
    final boxes = snapshot?['boxes'];
    for (final name in profilLibraryBoxes) {
      final raw = boxes is Map ? boxes[name] : null;
      final next = raw is Map ? Map<dynamic, dynamic>.of(raw) : {};
      // A value Musify reads with another type would stop the app at
      // every start (a damaged backup): left out, the key gets its default.
      if (name == 'user') ondeaDropUnreadableValues('user', next);
      await _replace(await _openBox(name), next);
    }
    final rawSettings = snapshot?['settings'];
    final settings =
        (rawSettings is Map
              ? Map<dynamic, dynamic>.of(rawSettings)
              : <dynamic, dynamic>{})
          ..removeWhere((key, _) => !profilSettingKeys.contains(key));
    ondeaDropUnreadableValues('settings', settings);
    await _replace(
      await _openBox(settingsBox),
      settings,
      only: profilSettingKeys,
    );
  }

  Future<void> applyDevice(Map? snapshot) async {
    final next =
        (snapshot == null
              ? <dynamic, dynamic>{}
              : Map<dynamic, dynamic>.of(snapshot))
          ..removeWhere((key, _) => !profilDeviceKeys.contains(key));
    await _replace(await _openBox(deviceBox), next, only: profilDeviceKeys);
  }

  /// New values first, then the keys that are gone: cut short, a box has
  /// extra keys at worst, and doing it again ends the same. [only] limits
  /// the keys touched (shared boxes).
  static Future<void> _replace(Box box, Map next, {Set<String>? only}) async {
    if (next.isNotEmpty) await box.putAll(next);
    final gone = [
      for (final key in box.keys)
        if (!next.containsKey(key) && (only == null || only.contains(key))) key,
    ];
    if (gone.isNotEmpty) await box.deleteAll(gone);
    await box.flush();
  }

  // ------------------------------------------------------------- switch

  /// Puts profile [id] in place of the one in use. The caller has stopped
  /// playback and waited for writes. Throws [ArgumentError] for an unknown
  /// profile; does nothing for the profile in use.
  Future<ProfilsRegistry> switchTo(
    String id, {
    Future<void> Function(String stage)? fault,
  }) async {
    final registry = await load();
    if (registry.byId(id) == null) throw ArgumentError.value(id, 'id');
    if (registry.active == id) return registry;
    final from = registry.active;
    final store = await _openBox(registryBox);
    final device = await _openBox(deviceBox);

    // 1. The profile in use, saved whole.
    await store.put(libraryKey(from), await captureLibrary());
    await store.flush();
    await device.put(deviceKey(from), await captureDevice());
    await device.flush();
    await fault?.call('saved');

    // 2. The switch, noted: from here a restart finishes it.
    await device.put(switchKey, {'from': from, 'to': id});
    await device.flush();
    await fault?.call('noted');

    return _finish(id);
  }

  /// Steps 3 and 4 of a switch to [to] (also run by [recover]).
  Future<ProfilsRegistry> _finish(
    String to, {
    Future<void> Function(String stage)? fault,
  }) async {
    final store = await _openBox(registryBox);
    final device = await _openBox(deviceBox);
    final library = store.get(libraryKey(to));
    final deviceSnapshot = device.get(deviceKey(to));
    await applyLibrary(library is Map ? library : null);
    await fault?.call('library');
    await applyDevice(deviceSnapshot is Map ? deviceSnapshot : null);

    final registry = (await load()).copyWith(active: to);
    await _saveRegistry(registry);
    await device.put(liveKey, to);
    await device.delete(switchKey);
    await device.flush();
    // In place now: the snapshot would only be an old copy.
    await store.delete(libraryKey(to));
    await store.flush();
    await device.delete(deviceKey(to));
    await device.flush();
    return registry;
  }

  /// At start, before anything reads the boxes: finishes a switch cut
  /// short, drops a stale snapshot of the profile in use, and puts the
  /// right device-side keys in place after a backup import that changed
  /// the profile in use (a backup holds the family, not this device's
  /// downloads). Returns the registry.
  Future<ProfilsRegistry> recover({String firstName = 'Moi'}) async {
    final device = await _openBox(deviceBox);
    final journal = device.get(switchKey);
    var registry = await load(firstName: firstName);
    if (journal is Map && journal['to'] is String) {
      final to = journal['to'] as String;
      if (registry.byId(to) != null) {
        return _finish(to);
      }
      // The target is gone (should not happen): stay on what is in place.
      await device.delete(switchKey);
      await device.flush();
    }
    final store = await _openBox(registryBox);
    if (store.containsKey(libraryKey(registry.active))) {
      await store.delete(libraryKey(registry.active));
      await store.flush();
    }

    final live = device.get(liveKey);
    if (live is String &&
        live != registry.active &&
        registry.byId(live) != null) {
      // A backup import changed the profile in use under the device keys.
      await device.put(deviceKey(live), await captureDevice());
      await device.flush();
      final next = device.get(deviceKey(registry.active));
      await applyDevice(next is Map ? next : null);
    }
    // Else the keys in place are the profile's in use, or belong to a
    // profile that is not in the imported family (a backup from another
    // phone): its downloads stay with the profile now in use.
    if (device.containsKey(deviceKey(registry.active))) {
      await device.delete(deviceKey(registry.active));
    }
    if (live != registry.active) await device.put(liveKey, registry.active);
    await device.flush();
    registry = await load(firstName: firstName);
    return registry;
  }

  // ------------------------------------------------------------- delete

  /// Removes profile [id] (never the one in use) and returns the songs of
  /// its downloads list that no other profile keeps: their files can go.
  /// Null when the profile cannot be deleted.
  Future<List<String>?> delete(String id) async {
    final registry = await load();
    if (registry.active == id || registry.byId(id) == null) return null;
    final device = await _openBox(deviceBox);
    final store = await _openBox(registryBox);
    final own = _songIds(_offlineOf(device.get(deviceKey(id))));
    final others = await downloadedByOthers(exclude: id);
    await _saveRegistry(
      registry.copyWith(
        profiles: [
          for (final p in registry.profiles)
            if (p.id != id) p,
        ],
      ),
    );
    await store.delete(libraryKey(id));
    await store.flush();
    await device.delete(deviceKey(id));
    await device.flush();
    return [
      for (final ytid in own)
        if (!others.contains(ytid)) ytid,
    ];
  }

  // ---------------------------------------------------------- downloads

  /// Songs downloaded by the other profiles (the one in use too unless
  /// [exclude] names it): their files must stay.
  Future<Set<String>> downloadedByOthers({String? exclude}) async {
    final registry = await load();
    final device = await _openBox(deviceBox);
    final ids = <String>{};
    for (final profil in registry.profiles) {
      if (profil.id == exclude) continue;
      final list = profil.id == registry.active
          ? device.get('offlineSongs')
          : _offlineOf(device.get(deviceKey(profil.id)));
      ids.addAll(_songIds(list));
    }
    return ids;
  }

  /// The downloads-list entry of [ytid] in another profile, when that
  /// profile downloaded it: the song can join this profile's list without
  /// a second download.
  Future<Map?> downloadElsewhere(String ytid) async {
    final registry = await load();
    final device = await _openBox(deviceBox);
    for (final profil in registry.profiles) {
      if (profil.id == registry.active) continue;
      final list = _offlineOf(device.get(deviceKey(profil.id)));
      if (list is! List) continue;
      for (final entry in list) {
        if (entry is Map && entry['ytid'] == ytid) return entry;
      }
    }
    return null;
  }

  static Object? _offlineOf(Object? snapshot) =>
      snapshot is Map ? snapshot['offlineSongs'] : null;

  static Set<String> _songIds(Object? list) => {
    if (list is List)
      for (final entry in list)
        if (entry is Map && entry['ytid'] is String) entry['ytid'] as String,
  };
}

/// The profiles of this device and the one in use.
class ProfilsRegistry {
  const ProfilsRegistry({required this.active, required this.profiles});

  final String active;
  final List<BreezeProfil> profiles;

  BreezeProfil? byId(String id) =>
      profiles.where((p) => p.id == id).firstOrNull;

  BreezeProfil get current => byId(active) ?? profiles.first;

  ProfilsRegistry copyWith({String? active, List<BreezeProfil>? profiles}) =>
      ProfilsRegistry(
        active: active ?? this.active,
        profiles: profiles ?? this.profiles,
      );

  Map<String, Object?> toMap() => {
    'version': ProfilsEngine._version,
    'active': active,
    'profiles': [for (final p in profiles) p.toMap()],
  };

  /// Null when [raw] is not a usable registry. Damaged entries and twice
  /// the same id are left out; at most [BreezeProfil.maxCount] profiles.
  static ProfilsRegistry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final list = raw['profiles'];
    if (list is! List) return null;
    final profiles = <BreezeProfil>[];
    for (final item in list) {
      final profil = BreezeProfil.fromMap(item);
      if (profil == null || profiles.any((p) => p.id == profil.id)) continue;
      profiles.add(profil);
      if (profiles.length >= BreezeProfil.maxCount) break;
    }
    if (profiles.isEmpty) return null;
    final active = raw['active'];
    return ProfilsRegistry(
      active: active is String && profiles.any((p) => p.id == active)
          ? active
          : profiles.first.id,
      profiles: profiles,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ProfilsRegistry &&
      other.active == active &&
      other.profiles.length == profiles.length &&
      [
        for (var i = 0; i < profiles.length; i++)
          other.profiles[i] == profiles[i],
      ].every((same) => same);

  @override
  int get hashCode => Object.hash(active, Object.hashAll(profiles));
}
