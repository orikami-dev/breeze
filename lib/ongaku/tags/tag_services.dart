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
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/storage/artwork/cover_store.dart';
import 'package:musify/ongaku/tags/tag_access.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_library_sync.dart';
import 'package:musify/ongaku/tags/tag_patch.dart';
import 'package:musify/ongaku/tags/tag_writer.dart';
import 'package:musify/services/io_service.dart';
import 'package:path_provider/path_provider.dart';

/// Breeze 2.5: what the editor needs from the phone, behind one class so
/// its pages are tested without files, network nor platform.
class TagEditorServices {
  const TagEditorServices();

  /// The tags of [paths] (null for a file that does not read).
  Future<List<TagSnapshot?>> read(List<String> paths) => Isolate.run(
    () => [
      for (final path in paths)
        () {
          try {
            return readTagSnapshot(path, image: false);
          } catch (_) {
            return null;
          }
        }(),
    ],
  );

  /// The files that cannot be written, with why.
  Future<Map<String, TagSkipReason>> precheck(List<String> paths) =>
      Isolate.run(() {
        final out = <String, TagSkipReason>{};
        for (final path in paths) {
          final reason = tagPrecheck(path);
          if (reason != null) out[path] = reason;
        }
        return out;
      });

  /// True when Android will ask before writing (files outside the app).
  bool needsConsent(List<String> paths) {
    if (!Platform.isAndroid) return false;
    final access = _access();
    return paths.any((p) => !access.ownedByApp(p));
  }

  /// An image of the phone, as a JPEG ready for a tag.
  Future<Uint8List?> pickCover() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final path = files.isEmpty ? null : files.first.path;
    if (path == null) return null;
    return _jpeg(path);
  }

  /// The album cover found online for [artist] and [title] (iTunes, then
  /// MusicBrainz, as for the app's own covers).
  Future<Uint8List?> findCover(String artist, String title) async {
    final url = await ondeaCoverLookup.find(artist, title);
    final uri = ondeaHttpsUri(url);
    if (uri == null) return null;
    final client = http.Client();
    try {
      final request = http.Request('GET', uri);
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final type = response.headers['content-type'] ?? '';
      if (!type.startsWith('image/')) return null;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 15),
      )) {
        bytes.add(chunk);
        if (bytes.length > _maxDownload) return null;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/breeze_cover_download');
      await file.writeAsBytes(bytes.takeBytes(), flush: true);
      try {
        return await _jpeg(file.path);
      } finally {
        unawaited(file.delete().catchError((_) => file));
      }
    } catch (error) {
      logger.log('Cover search failed', error: error);
      return null;
    } finally {
      client.close();
    }
  }

  static const _maxDownload = 8 * 1024 * 1024;

  Future<Uint8List?> _jpeg(String path) async {
    if (!Platform.isAndroid) {
      final bytes = await File(path).readAsBytes();
      return TagEdit.isJpeg(bytes) && bytes.length <= TagEdit.maxCoverBytes
          ? bytes
          : null;
    }
    try {
      return await NativeTagFileAccess.coverJpeg(path);
    } catch (error) {
      logger.log('Cover resize failed', error: error);
      return null;
    }
  }

  /// Writes [jobs] (one Android consent for all of them).
  Future<TagBatchResult> write(
    List<TagJob> jobs, {
    TagCancel? cancel,
    void Function(int done, int total)? onProgress,
  }) async {
    final support = await getApplicationSupportDirectory();
    return runTagJobs(
      jobs,
      access: _access(),
      workDir: '${support.path}/breeze_tags',
      cancel: cancel,
      onProgress: onProgress,
    );
  }

  /// The library, favourites, playlists and the player show the new tags.
  Future<void> afterWrite(List<String> paths) => syncEditedLocalSongs(paths);

  TagFileAccess _access() {
    if (!Platform.isAndroid) return const PlainTagFileAccess();
    String safe(String Function() read) {
      try {
        return read();
      } catch (_) {
        return '';
      }
    }

    return NativeTagFileAccess(
      appDirs: [
        safe(() => applicationDirPath),
        safe(() => Directory.systemTemp.path),
      ],
    );
  }
}
