/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2 « Optimiser »: which downloads to remove or lighten, as pure
/// functions (no Hive, no files, no clock), covered by
/// `test/ondea_storage_optimiser_test.dart`.
library;

import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// One downloaded song, with what the app knows of its use.
class DownloadEntry {
  const DownloadEntry({
    required this.id,
    required this.bytes,
    required this.downloadedAt,
    this.title = '',
    this.artist = '',
    this.durationSeconds = 0,
    this.plays = 0,
    this.lastPlayed,
    this.bitrateKbps,
    this.liked = false,
    this.kept = false,
    this.isLocal = false,
  });

  final String id;
  final String title;
  final String artist;
  final int durationSeconds;

  /// Size on the phone (audio and artwork).
  final int bytes;

  /// Plays known for the song (the highest count the app keeps).
  final int plays;

  /// Last time the song was heard, when known.
  final DateTime? lastPlayed;

  /// When the song was downloaded (stands in for an unknown last play).
  final DateTime downloadedAt;

  /// Bitrate of the downloaded audio, when Musify noted it.
  final int? bitrateKbps;

  /// In the favourites: never removed by the rules.
  final bool liked;

  /// In a downloaded playlist the user pinned: never removed by the rules.
  final bool kept;

  /// A phone file (not a download): never removed nor lightened.
  final bool isLocal;

  /// Spared by the size cap and the automatic cleanup.
  bool get spared => liked || kept || isLocal;

  /// The last use: the last play, or the download when never heard.
  DateTime get lastUse => lastPlayed ?? downloadedAt;

  DownloadEntry copyWith({int? bytes, int? bitrateKbps}) => DownloadEntry(
    id: id,
    bytes: bytes ?? this.bytes,
    downloadedAt: downloadedAt,
    title: title,
    artist: artist,
    durationSeconds: durationSeconds,
    plays: plays,
    lastPlayed: lastPlayed,
    bitrateKbps: bitrateKbps ?? this.bitrateKbps,
    liked: liked,
    kept: kept,
    isLocal: isLocal,
  );

  @override
  String toString() => 'DownloadEntry($id, $bytes B, $plays plays)';
}

int totalBytes(Iterable<DownloadEntry> entries) =>
    entries.fold(0, (sum, e) => sum + e.bytes);

/// Least useful first: fewest plays, then unused for the longest, then the
/// biggest (frees more for the same loss), then by id (stable).
int compareUsefulness(DownloadEntry a, DownloadEntry b) {
  final plays = a.plays.compareTo(b.plays);
  if (plays != 0) return plays;
  final use = a.lastUse.compareTo(b.lastUse);
  if (use != 0) return use;
  final size = b.bytes.compareTo(a.bytes);
  if (size != 0) return size;
  return a.id.compareTo(b.id);
}

/// What « Limite des téléchargements » removes so that all downloads fit
/// in [capBytes]: the least useful songs first ([compareUsefulness]), never
/// a spared one (liked, kept, phone file) nor one of [protectedIds] (the
/// song playing), nor one downloaded less than [grace] before [now] (a
/// song just downloaded is not taken away at once). A cap of 0 or less
/// means no cap. When the songs left alone are over the cap, every other
/// song goes and the total stays over.
List<DownloadEntry> planCapRemoval({
  required List<DownloadEntry> entries,
  required int capBytes,
  DateTime? now,
  Duration grace = const Duration(days: 1),
  Set<String> protectedIds = const {},
}) {
  if (capBytes <= 0) return const [];
  var used = totalBytes(entries);
  if (used <= capBytes) return const [];
  final fresh = now?.subtract(grace);
  final candidates = [
    for (final e in entries)
      if (!e.spared &&
          !protectedIds.contains(e.id) &&
          (fresh == null || !e.downloadedAt.isAfter(fresh)))
        e,
  ]..sort(compareUsefulness);
  final remove = <DownloadEntry>[];
  for (final entry in candidates) {
    if (used <= capBytes) break;
    remove.add(entry);
    used -= entry.bytes;
  }
  return remove;
}

/// [now] minus [months] months of 30 days.
DateTime monthsBefore(DateTime now, int months) =>
    now.subtract(Duration(days: 30 * months));

/// Downloads not used (played, or downloaded when never played) for
/// [months] months, spared and [protectedIds] left out. [months] of 0 or
/// less: none. Least useful first.
List<DownloadEntry> staleDownloads({
  required List<DownloadEntry> entries,
  required DateTime now,
  required int months,
  Set<String> protectedIds = const {},
}) {
  if (months <= 0) return const [];
  final limit = monthsBefore(now, months);
  return [
    for (final e in entries)
      if (!e.spared &&
          !protectedIds.contains(e.id) &&
          e.lastUse.isBefore(limit))
        e,
  ]..sort(compareUsefulness);
}

/// Downloads never heard, spared and [protectedIds] left out. Those
/// downloaded in the last [grace] are left too: a fresh download has not
/// had time to be played.
List<DownloadEntry> neverPlayedDownloads({
  required List<DownloadEntry> entries,
  required DateTime now,
  Duration grace = const Duration(days: 7),
  Set<String> protectedIds = const {},
}) => [
  for (final e in entries)
    if (!e.spared &&
        !protectedIds.contains(e.id) &&
        e.plays == 0 &&
        e.lastPlayed == null &&
        e.downloadedAt.isBefore(now.subtract(grace)))
      e,
]..sort(compareUsefulness);

/// Title and artist as compared for duplicates: noise removed
/// ("(Official Video)", " - Topic", "VEVO"), accents and case folded.
String duplicateKey(DownloadEntry entry) {
  final clean = cleanTrackTitle(entry.title, artist: entry.artist);
  final title = normalizeForMatch(clean.title);
  final artist = normalizeForMatch(cleanArtistName(clean.artist));
  return '$artist|$title';
}

/// Same length, within [toleranceSeconds]; an unknown length matches
/// nothing (two different songs may share a title).
bool sameDuration(
  DownloadEntry a,
  DownloadEntry b, {
  int toleranceSeconds = 3,
}) {
  if (a.durationSeconds <= 0 || b.durationSeconds <= 0) return false;
  return (a.durationSeconds - b.durationSeconds).abs() <= toleranceSeconds;
}

/// The copy to keep among duplicates: liked, then kept, then the best
/// sound, then the most played, then the latest used.
int compareKeeper(DownloadEntry a, DownloadEntry b) {
  int flag(bool v) => v ? 1 : 0;
  final liked = flag(b.liked).compareTo(flag(a.liked));
  if (liked != 0) return liked;
  final kept = flag(b.kept).compareTo(flag(a.kept));
  if (kept != 0) return kept;
  final quality = (b.bitrateKbps ?? 0).compareTo(a.bitrateKbps ?? 0);
  if (quality != 0) return quality;
  final plays = b.plays.compareTo(a.plays);
  if (plays != 0) return plays;
  final use = b.lastUse.compareTo(a.lastUse);
  if (use != 0) return use;
  return a.id.compareTo(b.id);
}

/// Groups of the same song downloaded more than once (same normalised
/// title and artist, about the same length), the copy to keep first.
List<List<DownloadEntry>> duplicateGroups(List<DownloadEntry> entries) {
  final byKey = <String, List<DownloadEntry>>{};
  for (final e in entries) {
    if (e.isLocal) continue;
    final key = duplicateKey(e);
    if (key == '|' || key.endsWith('|')) continue;
    (byKey[key] ??= []).add(e);
  }
  final groups = <List<DownloadEntry>>[];
  for (final same in byKey.values) {
    if (same.length < 2) continue;
    // Clusters of close lengths: a live and a studio version differ.
    final sorted = [...same]
      ..sort((a, b) => a.durationSeconds.compareTo(b.durationSeconds));
    var cluster = <DownloadEntry>[sorted.first];
    for (final e in sorted.skip(1)) {
      if (sameDuration(cluster.last, e)) {
        cluster.add(e);
      } else {
        if (cluster.length > 1) groups.add(cluster..sort(compareKeeper));
        cluster = [e];
      }
    }
    if (cluster.length > 1) groups.add(cluster..sort(compareKeeper));
  }
  return groups;
}

/// The extra copies [duplicateGroups] finds: all but the one kept, and
/// never a liked or kept copy nor one of [protectedIds].
List<DownloadEntry> duplicateExtras(
  List<DownloadEntry> entries, {
  Set<String> protectedIds = const {},
}) => [
  for (final group in duplicateGroups(entries))
    for (final e in group.skip(1))
      if (!e.liked && !e.kept && !protectedIds.contains(e.id)) e,
];

/// The groups of « Libérer de la place », without overlap: a song is in
/// the first group that lists it (duplicates, then never played, then not
/// played for `staleMonths` months).
class FreeSpacePlan {
  const FreeSpacePlan({
    required this.duplicates,
    required this.neverPlayed,
    required this.stale,
  });

  final List<DownloadEntry> duplicates;
  final List<DownloadEntry> neverPlayed;
  final List<DownloadEntry> stale;

  bool get isEmpty =>
      duplicates.isEmpty && neverPlayed.isEmpty && stale.isEmpty;
}

FreeSpacePlan planFreeSpace({
  required List<DownloadEntry> entries,
  required DateTime now,
  int staleMonths = 3,
  Set<String> protectedIds = const {},
}) {
  final duplicates = duplicateExtras(entries, protectedIds: protectedIds);
  final taken = {for (final e in duplicates) e.id};
  final neverPlayed = [
    for (final e in neverPlayedDownloads(
      entries: entries,
      now: now,
      protectedIds: protectedIds,
    ))
      if (!taken.contains(e.id)) e,
  ];
  taken.addAll(neverPlayed.map((e) => e.id));
  final stale = [
    for (final e in staleDownloads(
      entries: entries,
      now: now,
      months: staleMonths,
      protectedIds: protectedIds,
    ))
      if (!taken.contains(e.id)) e,
  ];
  return FreeSpacePlan(
    duplicates: duplicates,
    neverPlayed: neverPlayed,
    stale: stale,
  );
}

// ---------------------------------------------------------------------------
// « Alléger les téléchargements »

/// At or below this bitrate a download is already light.
const lightBitrateKbps = 80;

/// The bitrate of [entry]: the one Musify noted, else worked out from its
/// size and length. Null when neither is known.
int? effectiveBitrateKbps(DownloadEntry entry) {
  final noted = entry.bitrateKbps;
  if (noted != null && noted > 0) return noted;
  if (entry.durationSeconds <= 0 || entry.bytes <= 0) return null;
  return (entry.bytes * 8 / entry.durationSeconds / 1000).round();
}

/// Songs worth downloading again in the light quality: YouTube downloads
/// (no phone files, no `src:` songs) whose sound is heavier than
/// [lightBitrateKbps]. Biggest first: the most space saved early.
List<DownloadEntry> lightenCandidates(List<DownloadEntry> entries) => [
  for (final e in entries)
    if (!e.isLocal &&
        !isLocalSongId(e.id) &&
        !isNotYoutubeSongId(e.id) &&
        (effectiveBitrateKbps(e) ?? 0) > lightBitrateKbps)
      e,
]..sort((a, b) => b.bytes.compareTo(a.bytes));

/// Rough space saved by lightening [entries] to [targetKbps].
int estimateLightenSaving(
  Iterable<DownloadEntry> entries, {
  int targetKbps = economyKbps,
}) {
  var saved = 0;
  for (final e in entries) {
    if (e.durationSeconds <= 0) continue;
    final light = e.durationSeconds * targetKbps * 1000 ~/ 8;
    if (e.bytes > light) saved += e.bytes - light;
  }
  return saved;
}

/// Whether a re-downloaded file can replace the old one: big enough for
/// the song's length (not cut short) and smaller than the old one.
bool isValidLighterFile({
  required int newBytes,
  required int oldBytes,
  required int durationSeconds,
}) {
  if (newBytes < 16 * 1024) return false;
  if (newBytes >= oldBytes) return false;
  if (durationSeconds > 0) {
    // At least 24 kbit/s over the whole song.
    final floor = durationSeconds * 24 * 1000 ~/ 8;
    if (newBytes < floor) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// « Économe » quality

/// Bitrate « Économe » aims at (Opus ~50–70 kbit/s).
const economyKbps = 64;

/// One audio stream, as the economy choice sees it.
typedef AudioStreamChoice = ({int bitrateKbps, String codec});

/// The stream « Économe » picks among [streams]: the lightest Opus stream
/// of at least 40 kbit/s; else the lightest stream of at least 40 kbit/s;
/// else the lightest of all. Null when [streams] is empty.
int? selectEconomyStream(List<AudioStreamChoice> streams) {
  if (streams.isEmpty) return null;
  int? best(bool Function(AudioStreamChoice s) accept) {
    int? index;
    for (var i = 0; i < streams.length; i++) {
      final s = streams[i];
      if (!accept(s)) continue;
      if (index == null || s.bitrateKbps < streams[index].bitrateKbps) {
        index = i;
      }
    }
    return index;
  }

  bool decent(AudioStreamChoice s) => s.bitrateKbps >= 40;
  return best((s) => decent(s) && s.codec.toLowerCase().contains('opus')) ??
      best(decent) ??
      best((_) => true);
}

/// About how many kbit/s a download takes at [quality].
int qualityKbps(String quality) => switch (quality) {
  economyQuality => economyKbps,
  'low' => 56,
  'medium' => 128,
  _ => 160,
};

/// Bytes per minute at [quality] (« ≈ 0,5 Mo/min »).
int bytesPerMinute(String quality) => qualityKbps(quality) * 1000 * 60 ~/ 8;

// ---------------------------------------------------------------------------
// Settings values

/// Sizes offered for « Limite des téléchargements » (decimal, like
/// Android); 0 is "off".
const downloadCapChoices = <int>[
  0,
  1000 * 1000 * 1000,
  2000 * 1000 * 1000,
  5000 * 1000 * 1000,
  10000 * 1000 * 1000,
  20000 * 1000 * 1000,
];

/// A custom cap: from 100 Mo to 2 To.
bool isValidDownloadCap(int bytes) =>
    bytes == 0 || (bytes >= 100 * 1000 * 1000 && bytes <= 2000000000000);

/// Parses a custom cap typed in Go ("3", "2,5", "1.5"). Null when invalid.
int? parseCapGigabytes(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  if (value == null || !value.isFinite || value <= 0) return null;
  final bytes = (value * 1000 * 1000 * 1000).round();
  return bytes == 0 || !isValidDownloadCap(bytes) ? null : bytes;
}

/// Months offered for « Nettoyage automatique »; 0 is "off".
const autoCleanupChoices = <int>[0, 1, 3, 6];

/// Whether the automatic cleanup may run now: once a day at most.
bool shouldRunDailyCleanup({
  required DateTime? lastRun,
  required DateTime now,
}) {
  if (lastRun == null) return true;
  if (lastRun.isAfter(now)) return true; // The clock went back.
  return now.difference(lastRun) >= const Duration(hours: 24);
}
