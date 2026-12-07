/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// What an imported backup may hold under the keys Musify reads with a fixed
/// type when the app starts (`settings_manager.dart`, `common_services.dart`,
/// `playlists_manager.dart`, `search_page.dart`). A value of another type
/// there (a damaged or hand-made file) would throw on every start, and the
/// library could no longer be opened to undo the import. Such a value is
/// left out of the import: the key falls back to its default.
library;

typedef _Check = bool Function(Object? value);

bool _bool(Object? v) => v is bool;
bool _boolOrNull(Object? v) => v == null || v is bool;
bool _int(Object? v) => v is int;
bool _string(Object? v) => v is String;
bool _list(Object? v) => v is List;
bool _strings(Object? v) => v is List && v.every((e) => e is String);
bool _maps(Object? v) => v is List && v.every((e) => e is Map);

/// `AudioServiceRepeatMode.values[repeatMode]` (none, one, all, group).
bool _repeatMode(Object? v) => v is int && v >= 0 && v < 4;

const Map<String, Map<String, _Check>> _schema = {
  'settings': {
    'shouldWeCheckUpdates': _boolOrNull,
    'playNextSongAutomatically': _bool,
    'useSystemColor': _bool,
    'usePureBlackColor': _bool,
    'offlineMode': _bool,
    'wrappedEnabled': _bool,
    'sponsorBlockSupport': _bool,
    'externalRecommendations': _bool,
    'useProxy': _bool,
    'showAudioQualityBadge': _bool,
    'syncedLyricsEnabled': _bool,
    'equalizerEnabled': _bool,
    'shuffleEnabled': _bool,
    'localSyncEnabled': _bool,
    'localSyncAutomatic': _bool,
    'audioQuality': _string,
    'languageCode': _string,
    'playlistSortType': _string,
    'offlineSortType': _string,
    'themeIndex': _int,
    'accentColor': _int,
    'repeatMode': _repeatMode,
  },
  'user': {
    'likedSongs': _list,
    'recentlyPlayedSongs': _list,
    'searchHistory': _list,
    'likedRadioStations': _strings,
    'playlists': _strings,
    'pinnedPlaylistIds': _strings,
    'customPlaylists': _maps,
    'likedPlaylists': _maps,
    'playlistFolders': _maps,
  },
};

/// [contents] (one box of a backup) without the values the app could not
/// read. Returns the keys left out.
List<String> ondeaDropUnreadableValues(String box, Map contents) {
  final checks = _schema[box];
  if (checks == null) return const [];
  final dropped = <String>[
    for (final MapEntry(:key, :value) in checks.entries)
      if (contents.containsKey(key) && !value(contents[key])) key,
  ];
  for (final key in dropped) {
    contents.remove(key);
  }
  return dropped;
}
