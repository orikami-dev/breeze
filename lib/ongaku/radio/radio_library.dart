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
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_genres.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/search/search_text.dart';
import 'package:musify/services/common_services.dart'
    show
        addRadioStationToLiked,
        isRadioStationLiked,
        removeRadioStationFromLiked,
        userLikedRadioStations;

/// The user's radios: favourites, recently played and the chosen country.
///
/// Favourites stay in Musify's `likedRadioStations` list of ids (same key,
/// so existing favourites, the lock screen star and local sync keep
/// working). Radio Browser stations also need their name, logo and stream
/// to show without network: they are kept in `ondeaRadioStations` (user box)
/// for every station played or liked.

const _knownKey = 'ondeaRadioStations';
const _recentKey = 'ondeaRadioRecents';
const _countryKey = 'ondeaRadioCountry';

const _maxKnown = 200;
const _maxRecents = 20;

Box? _box(String name) => Hive.isBoxOpen(name) ? Hive.box(name) : null;

/// Stations played or liked, most recently used last.
final _known = <String, WorldStation>{..._readKnown()};

Map<String, WorldStation> _readKnown() {
  final raw = _box('user')?.get(_knownKey);
  if (raw is! List) return {};
  final stations = <String, WorldStation>{};
  // Saved most recent first.
  for (final item in raw.reversed) {
    if (item is! String) continue;
    try {
      final station = WorldStation.fromJson(jsonDecode(item));
      if (station != null) stations[station.id] = station;
    } on FormatException {
      continue;
    }
  }
  return stations;
}

/// Ids of the stations played last, most recent first.
final ondeaRadioRecents = ValueNotifier<List<String>>(_readRecents());

List<String> _readRecents() {
  final raw = _box('user')?.get(_recentKey);
  return raw is List ? raw.whereType<String>().take(_maxRecents).toList() : [];
}

/// The country chosen on the radio page; null follows the phone.
final ondeaRadioCountry = ValueNotifier<String?>(
  cleanCountryCode(_box('settings')?.get(_countryKey)),
);

/// The phone's country, from its language settings ("fr_BE" → BE).
String? deviceCountryCode() {
  final dispatcher = PlatformDispatcher.instance;
  for (final locale in [dispatcher.locale, ...dispatcher.locales]) {
    final code = cleanCountryCode(locale.countryCode);
    if (code != null) return code;
  }
  return null;
}

/// The country whose radios are shown: the user's choice, else the phone's.
String? effectiveRadioCountry() =>
    ondeaRadioCountry.value ?? deviceCountryCode();

Future<void> setRadioCountry(String? code) async {
  final clean = code == null ? null : cleanCountryCode(code);
  ondeaRadioCountry.value = clean;
  final box = _box('settings');
  if (box == null) return;
  if (clean == null) {
    await box.delete(_countryKey);
  } else {
    await box.put(_countryKey, clean);
  }
}

/// The 20 stations built into the app, shown without network.
List<WorldStation> builtInStations() =>
    radioStationsDB.map(WorldStation.fromBuiltIn).toList();

/// A station the app knows without asking the directory.
WorldStation? knownStation(String id) {
  final known = _known[id];
  if (known != null) return known;
  for (final station in radioStationsDB) {
    if (station.id == id) return WorldStation.fromBuiltIn(station);
  }
  return null;
}

/// Keeps [station] for offline display (played, liked or opened).
Future<void> rememberStation(WorldStation station) async {
  _known
    ..remove(station.id)
    ..[station.id] = station;
  if (!station.isFromDirectory) return;
  await _saveKnown();
}

Future<void> _saveKnown() async {
  final keep = {...userLikedRadioStations.value, ...ondeaRadioRecents.value};
  final ordered = _known.values.toList().reversed.toList();
  final kept = <WorldStation>[];
  for (final station in ordered) {
    if (!station.isFromDirectory) continue;
    if (kept.length >= _maxKnown && !keep.contains(station.id)) continue;
    kept.add(station);
  }
  await _box('user')
      ?.put(_knownKey, kept.map((s) => jsonEncode(s.toJson())).toList());
}

/// Favourite stations, last added first. Ids the app knows nothing about
/// (liked on another device) are left out until [resolveFavorites] runs.
List<WorldStation> favoriteStations([List<String>? likedIds]) {
  final ids = likedIds ?? userLikedRadioStations.value;
  return ids.reversed.map(knownStation).whereType<WorldStation>().toList();
}

/// Asks the directory for favourites known by id only, then remembers them.
Future<void> resolveFavorites() async {
  final missing = userLikedRadioStations.value
      .where((id) => knownStation(id) == null)
      .where((id) => id.startsWith(worldStationIdPrefix))
      .map((id) => id.substring(worldStationIdPrefix.length))
      .toList();
  if (missing.isEmpty) return;
  try {
    final found = await RadioBrowserClient.shared.byUuids(missing);
    for (final station in found) {
      _known[station.id] = station;
    }
    if (found.isNotEmpty) {
      await _saveKnown();
      // Rebuild the lists showing favourites.
      userLikedRadioStations.value = List.of(userLikedRadioStations.value);
    }
  } on RadioBrowserException {
    // Shown next time the directory answers.
  }
}

/// Recently played stations, most recent first.
List<WorldStation> recentStations() => ondeaRadioRecents.value
    .map(knownStation)
    .whereType<WorldStation>()
    .toList();

bool isFavoriteStation(String id) => isRadioStationLiked(id);

Future<void> toggleFavoriteStation(WorldStation station) async {
  if (isRadioStationLiked(station.id)) {
    await removeRadioStationFromLiked(station.id);
  } else {
    await rememberStation(station);
    await addRadioStationToLiked(station.id);
  }
}

/// Second line under a station: genre and country.
String stationSubtitle(WorldStation station, {String? fallback}) {
  final parts = [
    if (station.genre != null) station.genre!,
    if (station.country != null) station.country!,
  ];
  return parts.isEmpty ? (fallback ?? '') : parts.join(' · ');
}

/// Plays [station] with Musify's radio player, remembers it and reports the
/// play to the directory. False when the stream could not be opened.
Future<bool> playWorldStation(WorldStation station, {String? subtitle}) async {
  await rememberStation(station);
  ondeaRememberRecentRadio(station.id);

  final line = subtitle ?? stationSubtitle(station);
  final ok = await audioHandler.playRadioStream(
    id: station.id,
    name: station.name,
    streamUrl: station.streamUrl,
    image: station.favicon ?? '',
    genre: line.isEmpty ? null : line,
  );
  final uuid = station.uuid;
  if (ok && uuid != null) {
    unawaited(RadioBrowserClient.shared.reportClick(uuid));
  }
  return ok;
}

/// Stations for a search: favourites, recently played and built-in ones
/// that match first, then the directory by name, plus the directory's
/// genre when the query names one ("jazz", "Classique").
Future<List<WorldStation>> searchStations(
  String query, {
  bool online = true,
}) async {
  final folded = foldForSearch(query);
  if (folded.isEmpty) return const [];
  bool matches(WorldStation s) =>
      foldForSearch(s.name).contains(folded) ||
      s.tags.any((t) => foldForSearch(t) == folded);
  final known = [
    ...favoriteStations(),
    ...recentStations(),
    ...builtInStations(),
  ].where(matches);

  final remote = <WorldStation>[];
  if (online) {
    final client = RadioBrowserClient.shared;
    final tag = genreTagForQuery(query);
    final results = await Future.wait([
      client.search(query).catchError((Object _) => <WorldStation>[]),
      if (tag != null)
        client.byTag(tag, limit: 20).catchError((Object _) => <WorldStation>[]),
    ]);
    for (final list in results) {
      remote.addAll(list);
    }
  }
  final seen = <String>{};
  return [...known, ...remote].where((s) => seen.add(s.id)).toList();
}

/// The directory tag of a genre named by [query], in any language the app
/// has ("Électro" → "electronic").
String? genreTagForQuery(String query) {
  final folded = foldForSearch(query);
  if (folded.isEmpty) return null;
  for (final genre in radioGenres) {
    if (foldForSearch(genre.tag) == folded) return genre.tag;
    for (final language in const ['en', 'fr']) {
      final label = SourcesStrings.forLanguage(language).genre(genre.tag);
      if (foldForSearch(label) == folded) return genre.tag;
    }
  }
  return null;
}

/// Puts [id] first in the recent radios. Breeze 2.5: not while a guest
/// plays (« Mode invité »).
void ondeaRememberRecentRadio(String id) {
  if (OndeaGuestMode.isGuest) return;
  ondeaRadioRecents.value = [
    id,
    ...ondeaRadioRecents.value.where((other) => other != id),
  ].take(_maxRecents).toList();
  unawaited(
    _box('user')?.put(_recentKey, ondeaRadioRecents.value) ?? Future.value(),
  );
}
