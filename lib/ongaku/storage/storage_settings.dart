/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart'
    show autoCleanupChoices, isValidDownloadCap;
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/services/io_service.dart';
import 'package:ondea_storage/ondea_storage.dart';

/// A setting kept in Hive's `settings` box under [key]. Reads its default
/// when the box is not open (tests, very early start).
class StoredSetting<T> extends ValueNotifier<T> {
  StoredSetting(this.key, this.defaultValue, {this.isValid})
    : super(_read(key, defaultValue, isValid));

  final String key;
  final T defaultValue;
  final bool Function(T value)? isValid;

  static T _read<T>(String key, T fallback, bool Function(T)? isValid) {
    if (!Hive.isBoxOpen('settings')) return fallback;
    final value = Hive.box('settings').get(key);
    if (value is T && (isValid == null || isValid(value))) return value;
    return fallback;
  }

  @override
  set value(T newValue) {
    if (isValid != null && !isValid!(newValue)) return;
    super.value = newValue;
    if (!Hive.isBoxOpen('settings')) return;
    final box = Hive.box('settings');
    unawaited(newValue == null ? box.delete(key) : box.put(key, newValue));
  }

  /// Reads the stored value again (after a backup is restored).
  void reload() => super.value = _read(key, defaultValue, isValid);
}

bool _quality(String? q) => q == null || audioQualities.contains(q);

/// Maximum size of the listening cache.
final ondeaCacheMaxBytes = StoredSetting<int>(
  'ondeaCacheMaxBytes',
  defaultCacheMaxBytes,
  isValid: cacheSizeChoices.contains,
);

/// Économie de données: low quality and no preloading on mobile data.
final ondeaDataSaver = StoredSetting<bool>('ondeaDataSaver', false);

/// Streaming quality on mobile data; null follows Musify's (Wi-Fi) one.
final ondeaMobileQuality = StoredSetting<String?>(
  'ondeaMobileQuality',
  null,
  isValid: _quality,
);

/// Quality of downloads; null follows Musify's setting. Breeze 2.2: also
/// « Économe » ([economyQuality]).
final ondeaDownloadQuality = StoredSetting<String?>(
  'ondeaDownloadQuality',
  null,
  isValid: (q) => _quality(q) || q == economyQuality,
);

/// Téléchargements intelligents: liked and most played songs, on Wi-Fi.
final ondeaSmartDownloads = StoredSetting<bool>('ondeaSmartDownloads', false);

/// Real album covers for clips, looked up on iTunes and MusicBrainz.
final ondeaClipCovers = StoredSetting<bool>('ondeaClipCovers', true);

/// Folder holding `tracks/` and `artworks/` when it is not the app's own
/// (a memory card). Null: the app's internal storage.
final ondeaDownloadRoot = StoredSetting<String?>('ondeaDownloadRoot', null);

/// Breeze 2.2 « Limite des téléchargements »: the most downloads may take,
/// in bytes; 0 is off. Nothing is removed until the user sets one.
final ondeaDownloadCap = StoredSetting<int>(
  'ondeaDownloadCapBytes',
  0,
  isValid: isValidDownloadCap,
);

/// Breeze 2.2 « Nettoyage automatique »: downloads not played for this
/// many months leave (liked songs stay); 0 is off.
final ondeaAutoCleanupMonths = StoredSetting<int>(
  'ondeaAutoCleanupMonths',
  0,
  isValid: autoCleanupChoices.contains,
);

/// Every Ondéa storage setting, to reload them together.
List<StoredSetting<Object?>> get ondeaStorageSettings => [
  ondeaCacheMaxBytes,
  ondeaDataSaver,
  ondeaMobileQuality,
  ondeaDownloadQuality,
  ondeaSmartDownloads,
  ondeaClipCovers,
  ondeaDownloadRoot,
  ondeaDownloadCap,
  ondeaAutoCleanupMonths,
];

String? _checkedRoot;
String? _checkedRootValue;

/// Folder for new downloads: the chosen card when it is mounted and
/// writable, else the app's internal storage. Synchronous: Musify builds
/// download paths synchronously ([FilePaths]).
String ondeaDownloadsRoot() {
  final chosen = Hive.isBoxOpen('settings') ? ondeaDownloadRoot.value : null;
  if (chosen == null || chosen.isEmpty) return applicationDirPath;
  if (_checkedRoot == chosen && _checkedRootValue != null) {
    return _checkedRootValue!;
  }
  var usable = false;
  try {
    usable = Directory(chosen).existsSync();
  } catch (_) {
    usable = false;
  }
  _checkedRoot = chosen;
  _checkedRootValue = usable ? chosen : applicationDirPath;
  return _checkedRootValue!;
}

/// Forgets the checked root, after a card is chosen or removed.
void resetDownloadsRootCheck() {
  _checkedRoot = null;
  _checkedRootValue = null;
}

/// The network in use, kept up to date on Android. Null elsewhere: then
/// data is never treated as metered.
final ondeaNetwork = ValueNotifier<NetworkState?>(null);

StreamSubscription<NetworkState>? _networkWatch;

/// Starts following the network (Android).
void watchNetwork() {
  if (_networkWatch != null || kIsWeb || !Platform.isAndroid) return;
  _networkWatch = OndeaStoragePlatform.networkChanges().listen(
    (state) => ondeaNetwork.value = state,
    onError: (_) {},
  );
}

bool get ondeaOnMeteredNetwork => isMeteredNetwork(ondeaNetwork.value);

bool get ondeaOnFreeNetwork => isFreeNetwork(ondeaNetwork.value);

/// Free and total space of the volume holding [path], when the platform
/// says (Android through the plugin, Linux and macOS through `df`).
Future<({int free, int total})?> volumeSpace(String path) async {
  try {
    if (Platform.isAndroid) return await OndeaStoragePlatform.space(path);
    if (Platform.isLinux || Platform.isMacOS) {
      final result = await Process.run('df', ['-Pk', path]);
      final lines = '${result.stdout}'.trim().split('\n');
      if (result.exitCode != 0 || lines.length < 2) return null;
      final cols = lines.last.split(RegExp(r'\s+'));
      if (cols.length < 4) return null;
      final total = int.tryParse(cols[1]);
      final free = int.tryParse(cols[3]);
      if (total == null || free == null) return null;
      return (free: free * 1024, total: total * 1024);
    }
  } catch (_) {}
  return null;
}
