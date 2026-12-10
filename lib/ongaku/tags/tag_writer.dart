/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/tags/tag_access.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_patch.dart';

/// Breeze 2.5: writes the tags of phone files, safely.
///
/// For each file: the new file is built as a copy in the app's own folder
/// (tag_patch.dart), read back (tags asked for, same duration), and only
/// then does its content replace the original's. The original is kept
/// aside first, with a journal entry: a failure, or the app killed in the
/// middle, puts it back ([recoverInterruptedTagWrites]). After the
/// replacement the file is read back once more; if it does not show what
/// was written, the original goes back too.

/// Largest file the editor writes (a long DSD rip in FLAC...).
const tagMaxFileBytes = 1024 * 1024 * 1024;

/// Most files one batch writes.
const tagMaxBatch = 500;

/// One file to write.
class TagJob {
  const TagJob({required this.path, required this.edit, this.id});

  final String path;
  final TagEdit edit;

  /// The song's id in the library (local_ids.dart), unchanged by writing.
  final String? id;
}

class TagBatchResult {
  const TagBatchResult({
    required this.written,
    required this.skipped,
    this.cancelled = false,
  });

  /// Paths written, in order.
  final List<String> written;

  /// Paths left alone, with why.
  final Map<String, TagSkipReason> skipped;
  final bool cancelled;
}

/// Asked by the progress line to stop after the current file.
class TagCancel {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// Reads [path]'s tags (cover included when [image]).
TagSnapshot readTagSnapshot(String path, {bool image = true}) {
  final tags = readMetadata(File(path), getImage: image);
  String? clean(String? v) {
    final s = v?.replaceAll('\u0000', '').trim();
    return s == null || s.isEmpty ? null : s;
  }

  var artist = tags.artist;
  var albumArtist = tags.albumArtist;
  // The package's common view gives an MP3's album artist (TPE2) as its
  // artist: the song's own artist is TPE1.
  if (_startsAsMp3(path)) {
    try {
      final all = readAllMetadata(File(path));
      if (all is Mp3Metadata) {
        artist = all.leadPerformer ?? all.bandOrOrchestra;
        albumArtist = all.bandOrOrchestra;
      }
    } catch (_) {}
  }
  final track = tags.trackNumber;
  final year = tags.year?.year;
  return TagSnapshot(
    title: clean(tags.title),
    artist: clean(artist),
    album: clean(tags.album),
    albumArtist: clean(albumArtist),
    year: year == null || year <= 0 ? null : '$year',
    track: track == null || track <= 0
        ? null
        : (tags.trackTotal != null && tags.trackTotal! >= track
              ? '$track/${tags.trackTotal}'
              : '$track'),
    genre: tags.genres.isEmpty ? null : clean(tags.genres.join(' / ')),
    coverBytes: tags.pictures.isEmpty ? null : tags.pictures.first.bytes.length,
    duration: tags.duration,
  );
}

bool _startsAsMp3(String path) {
  try {
    final reader = File(path).openSync();
    try {
      return detectTagFormat(reader.readSync(12), path) == TagFormat.mp3;
    } finally {
      reader.closeSync();
    }
  } catch (_) {
    return false;
  }
}

/// Whether [after] shows what [edit] asked, with the duration of [before].
@visibleForTesting
bool tagWriteMatches(TagEdit edit, TagSnapshot before, TagSnapshot after) {
  for (final field in TagField.values) {
    final wanted = edit[field];
    if (wanted == null) continue;
    final got = after[field];
    if (wanted.isEmpty) {
      if (got != null) return false;
      continue;
    }
    if (field == TagField.track) {
      if (got?.split('/').first != wanted.split('/').first) return false;
    } else if (field == TagField.genre) {
      if (got == null || !got.contains(wanted)) return false;
    } else if (got != wanted) {
      return false;
    }
  }
  if (edit.cover != null && after.coverBytes != edit.cover!.length) {
    return false;
  }
  final a = before.duration;
  final b = after.duration;
  if (a != null && a > Duration.zero) {
    if (b == null || (a - b).abs() > const Duration(seconds: 1)) return false;
  }
  return true;
}

/// Builds the new file of [path] as [tempPath] and checks it. Sync: runs
/// in an isolate. Returns the original's tags (to check again after the
/// replacement).
TagSnapshot stageTagWrite(String path, TagEdit edit, String tempPath) {
  final source = File(path);
  final length = source.lengthSync();
  if (length > tagMaxFileBytes) {
    throw const TagUnsupported(TagSkipReason.tooLarge);
  }
  final TagSnapshot before;
  try {
    before = readTagSnapshot(path, image: false);
  } catch (_) {
    throw const TagUnsupported(TagSkipReason.damaged, 'unreadable');
  }
  final reader = source.openSync();
  final temp = File(tempPath);
  try {
    final patch = buildTagPatch(reader, path, edit);
    final writer = temp.openSync(mode: FileMode.writeOnly);
    try {
      writer.writeFromSync(patch.head);
      reader.setPositionSync(patch.keepFrom);
      const chunk = 1024 * 1024;
      while (true) {
        final bytes = reader.readSync(chunk);
        if (bytes.isEmpty) break;
        writer.writeFromSync(bytes);
      }
      writer.flushSync();
    } finally {
      writer.closeSync();
    }
    final expected = length - patch.keepFrom + patch.head.length;
    if (temp.lengthSync() != expected) {
      throw const TagUnsupported(TagSkipReason.damaged, 'short copy');
    }
  } catch (_) {
    if (temp.existsSync()) temp.deleteSync();
    rethrow;
  } finally {
    reader.closeSync();
  }
  final TagSnapshot after;
  try {
    after = readTagSnapshot(tempPath);
  } catch (_) {
    temp.deleteSync();
    throw const TagUnsupported(TagSkipReason.damaged, 'copy unreadable');
  }
  if (!tagWriteMatches(edit, before, after)) {
    temp.deleteSync();
    throw const TagUnsupported(TagSkipReason.damaged, 'copy differs');
  }
  return before;
}

/// The beginning of a file, to sort out what can be written before
/// asking the phone for access.
TagSkipReason? tagPrecheck(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) return TagSkipReason.access;
    if (file.lengthSync() > tagMaxFileBytes) return TagSkipReason.tooLarge;
    final reader = file.openSync();
    try {
      final format = detectTagFormat(reader.readSync(12), path);
      return tagFormatWritable(format) ? null : TagSkipReason.format;
    } finally {
      reader.closeSync();
    }
  } catch (_) {
    return TagSkipReason.access;
  }
}

/// Writes [jobs]. [workDir]: a folder of the app (copies, originals kept
/// aside, journal). [onProgress]: files done, out of the total.
Future<TagBatchResult> runTagJobs(
  List<TagJob> jobs, {
  required TagFileAccess access,
  required String workDir,
  TagCancel? cancel,
  void Function(int done, int total)? onProgress,
  bool useIsolate = true,
}) async {
  final skipped = <String, TagSkipReason>{};
  final written = <String>[];
  final seen = <String>{};
  final todo = <TagJob>[];
  for (final job in jobs.take(tagMaxBatch)) {
    if (!seen.add(job.path)) continue;
    final edit = job.edit.normalized();
    if (edit.isEmpty) continue;
    final reason = await _run(useIsolate, () => tagPrecheck(job.path));
    if (reason != null) {
      skipped[job.path] = reason;
    } else {
      todo.add(TagJob(path: job.path, edit: edit, id: job.id));
    }
  }
  for (final job in jobs.skip(tagMaxBatch)) {
    skipped[job.path] = TagSkipReason.tooLarge;
  }
  if (todo.isEmpty) {
    return TagBatchResult(written: written, skipped: skipped);
  }

  final dir = Directory(workDir);
  if (!dir.existsSync()) dir.createSync(recursive: true);
  await recoverInterruptedTagWrites(access: access, workDir: workDir);

  // One consent for the whole batch.
  final others = [
    for (final job in todo)
      if (!access.ownedByApp(job.path)) job.path,
  ];
  final allowed = others.isEmpty
      ? const <String, bool>{}
      : await access.requestWrite(others);
  final ready = <TagJob>[];
  for (final job in todo) {
    if (access.ownedByApp(job.path) || allowed[job.path] == true) {
      ready.add(job);
    } else {
      skipped[job.path] = TagSkipReason.access;
    }
  }

  var done = 0;
  onProgress?.call(0, ready.length);
  for (final job in ready) {
    if (cancel?.cancelled ?? false) {
      // The files not reached stay as they were: neither written nor
      // skipped.
      return TagBatchResult(
        written: written,
        skipped: skipped,
        cancelled: true,
      );
    }
    try {
      await _writeOne(job, access: access, workDir: workDir, iso: useIsolate);
      written.add(job.path);
    } on TagUnsupported catch (error) {
      skipped[job.path] = error.reason;
    } catch (_) {
      skipped[job.path] = TagSkipReason.access;
    }
    done++;
    onProgress?.call(done, ready.length);
  }
  if (written.isNotEmpty) {
    try {
      await access.scan(written);
    } catch (_) {
      // The phone's index catches up by itself; the app's own list is
      // refreshed by the caller.
    }
  }
  return TagBatchResult(written: written, skipped: skipped);
}

Future<T> _run<T>(bool iso, T Function() task) =>
    iso ? Isolate.run(task) : Future.sync(task);

String _name(String path) =>
    sha1.convert(utf8.encode(path)).toString().substring(0, 16);

Future<void> _writeOne(
  TagJob job, {
  required TagFileAccess access,
  required String workDir,
  required bool iso,
}) async {
  final key = _name(job.path);
  final ext = job.path
      .split('.')
      .last
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]'), '');
  final temp = '$workDir/$key.new.$ext';
  final backup = '$workDir/$key.orig';
  final edit = job.edit;
  final path = job.path;
  final before = await _run(iso, () => stageTagWrite(path, edit, temp));
  try {
    // The original, aside, before anything touches it.
    await _run(iso, () => File(path).copySync(backup));
    await _journalAdd(workDir, path, backup);
    try {
      await access.replace(path, temp);
      final ok = await _run(iso, () {
        try {
          return tagWriteMatches(edit, before, readTagSnapshot(path));
        } catch (_) {
          return false;
        }
      });
      if (!ok) throw const TagUnsupported(TagSkipReason.damaged, 'after');
    } catch (_) {
      await _restore(access, path, backup);
      await _journalRemove(workDir, path);
      _deleteQuietly(backup);
      rethrow;
    }
    await _journalRemove(workDir, path);
    _deleteQuietly(backup);
  } finally {
    _deleteQuietly(temp);
  }
}

Future<void> _restore(TagFileAccess access, String path, String backup) async {
  try {
    await access.replace(path, backup);
  } catch (_) {
    // Kept in the journal's folder: the next start tries again.
  }
}

void _deleteQuietly(String path) {
  try {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  } catch (_) {}
}

File _journal(String workDir) => File('$workDir/journal.json');

Map<String, String> _readJournal(String workDir) {
  try {
    final file = _journal(workDir);
    if (!file.existsSync()) return {};
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
    };
  } catch (_) {
    return {};
  }
}

Future<void> _writeJournal(String workDir, Map<String, String> entries) async {
  final file = _journal(workDir);
  if (entries.isEmpty) {
    if (file.existsSync()) file.deleteSync();
    return;
  }
  final temp = File('${file.path}.tmp');
  temp.writeAsStringSync(jsonEncode(entries), flush: true);
  temp.renameSync(file.path);
}

Future<void> _journalAdd(String workDir, String path, String backup) =>
    _writeJournal(workDir, {..._readJournal(workDir), path: backup});

Future<void> _journalRemove(String workDir, String path) =>
    _writeJournal(workDir, _readJournal(workDir)..remove(path));

/// Puts back the originals of a batch the app did not finish (killed in
/// the middle of a replacement). Returns how many went back.
Future<int> recoverInterruptedTagWrites({
  required TagFileAccess access,
  required String workDir,
}) async {
  final entries = _readJournal(workDir);
  var restored = 0;
  for (final entry in entries.entries) {
    final backup = entry.value;
    // Only the journal's own folder: never another file named in it.
    if (!backup.startsWith('$workDir/') || backup.contains('..')) continue;
    if (!File(backup).existsSync()) {
      await _journalRemove(workDir, entry.key);
      continue;
    }
    try {
      await access.replace(entry.key, backup);
      restored++;
      await _journalRemove(workDir, entry.key);
      _deleteQuietly(backup);
    } catch (_) {
      // Left for the next time.
    }
  }
  return restored;
}
