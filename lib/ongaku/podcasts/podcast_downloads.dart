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

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/podcasts/podcast_client.dart'
    show podcastUserAgent;
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/storage/storage_settings.dart'
    show ondeaDownloadsRoot;

/// Folder of downloaded episodes, inside the downloads folder.
const podcastDownloadDir = 'podcasts';

/// Largest episode downloaded (a 10-hour show in good quality).
const podcastMaxDownloadBytes = 1024 * 1024 * 1024;

/// Episodes kept on the phone for listening offline.
///
/// * HTTPS only: an episode whose audio is plain HTTP is asked over https,
///   and is not downloaded when that fails (nor when a redirect leads to
///   plain HTTP).
/// * Written to a `.part` file, renamed once complete; at most
///   [podcastMaxDownloadBytes]; given up after 30 s without data.
/// * The file name is the episode key (24 hex characters), never a name
///   from the feed.
/// * Playback uses the file through the song's `audioPath` (Musify plays
///   an existing `audioPath` before any stream).
class PodcastDownloads {
  PodcastDownloads({
    http.Client? client,
    this.libraryOverride,
    String Function()? root,
  }) : _client = client ?? http.Client(),
       _root = root ?? ondeaDownloadsRoot;

  static PodcastDownloads instance = PodcastDownloads();

  final http.Client _client;

  /// Tests use their own library.
  final PodcastLibrary? libraryOverride;
  final String Function() _root;

  PodcastLibrary get library => libraryOverride ?? PodcastLibrary.instance;

  /// Episode key → 0..1 (null: size unknown) while it downloads.
  final progress = ValueNotifier<Map<String, double?>>(const {});
  final _cancelled = <String>{};

  bool isDownloading(String key) => progress.value.containsKey(key);

  void _set(String key, double? value, {bool remove = false}) {
    final next = Map<String, double?>.of(progress.value);
    if (remove) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    progress.value = Map.unmodifiable(next);
  }

  static String _extension(PodcastEpisode episode) {
    final type = episode.mimeType ?? '';
    final path = Uri.tryParse(episode.audioUrl)?.path.toLowerCase() ?? '';
    for (final ext in const ['mp3', 'm4a', 'aac', 'ogg', 'opus', 'mp4']) {
      if (path.endsWith('.$ext')) return ext;
    }
    if (type.contains('mp4') || type.contains('m4a')) return 'm4a';
    if (type.contains('ogg')) return 'ogg';
    if (type.contains('aac')) return 'aac';
    return 'mp3';
  }

  /// Downloads [episode]; true when it is on the phone afterwards.
  Future<bool> download(PodcastEpisode episode) async {
    final key = episode.key;
    if (library.isDownloaded(key)) return true;
    if (isDownloading(key) || !isPodcastKey(key)) return false;
    final source = podcastUrl(episode.audioUrl);
    if (source == null) return false;
    final uri = source.isScheme('https')
        ? source
        : source.replace(scheme: 'https', port: source.port == 80 ? 443 : null);
    _cancelled.remove(key);
    _set(key, null);
    final dir = Directory('${_root()}/$podcastDownloadDir');
    final file = File('${dir.path}/$key.${_extension(episode)}');
    final part = File('${file.path}.part');
    IOSink? sink;
    try {
      await dir.create(recursive: true);
      final request = http.Request('GET', uri)
        ..headers['User-Agent'] = podcastUserAgent;
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 20));
      final type = response.headers['content-type']?.toLowerCase() ?? '';
      // A redirect may not lead back to plain HTTP.
      final landed = switch (response) {
        http.BaseResponseWithUrl(:final url) => url,
        _ => uri,
      };
      if (!landed.isScheme('https') ||
          response.statusCode != 200 ||
          type.startsWith('text/') ||
          type.contains('html')) {
        unawaited(response.stream.listen(null).cancel());
        throw HttpException('status ${response.statusCode}');
      }
      final total = response.contentLength;
      if (total != null && total > podcastMaxDownloadBytes) {
        unawaited(response.stream.listen(null).cancel());
        throw const FileSystemException('too large');
      }
      sink = part.openWrite();
      var received = 0;
      var lastShown = 0.0;
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (_cancelled.contains(key)) throw const _Cancelled();
        received += chunk.length;
        if (received > podcastMaxDownloadBytes) {
          throw const FileSystemException('too large');
        }
        sink.add(chunk);
        if (total != null && total > 0) {
          final value = (received / total).clamp(0.0, 1.0);
          if (value - lastShown >= 0.01) {
            lastShown = value;
            _set(key, value);
          }
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received == 0) throw const FileSystemException('empty');
      await part.rename(file.path);
      library.setDownloaded(key, file.path);
      return true;
    } catch (e) {
      if (e is! _Cancelled) {
        logger.log('Podcast download failed (${e.runtimeType})');
      }
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      return false;
    } finally {
      _cancelled.remove(key);
      _set(key, null, remove: true);
    }
  }

  void cancel(String key) {
    if (isDownloading(key)) _cancelled.add(key);
  }

  /// Deletes the downloaded copy of [key].
  Future<void> remove(String key) async {
    final path = library.downloadedPath(key);
    library.setDownloaded(key, null);
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
