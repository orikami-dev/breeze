/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « Pochette animée »: the loop of a clip as a video the phone
/// plays. A few seconds of the clip's smallest picture are fetched once
/// (see `loop_slice.dart`), kept as a small file and looped from there:
/// no network while it plays. Silent, never on the music's audio session.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/storage/artwork/artwork_urls.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/video/clip_streams.dart';
import 'package:musify/ongaku/visuel/animated_artwork.dart';
import 'package:musify/ongaku/visuel/animated_artwork_rules.dart';
import 'package:musify/ongaku/visuel/loop_slice.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// Tallest picture of a loop: the artwork is a small square. Smaller on a
/// counted network (« Toujours » on mobile data).
int artworkLoopMaxHeight({required bool metered}) => metered ? 240 : 360;

/// The heaviest loop fetched (ten seconds of 360p weigh about 0.5 MB).
const artworkLoopMaxBytes = 3 * 1024 * 1024;

/// How many loops are kept on the phone (the last songs seen).
const artworkLoopFilesKept = 8;

const _timeout = Duration(seconds: 12);

/// Index of the stream a loop is cut from, or null: the tallest H.264 MP4
/// within [maxHeight] (the kind every phone decodes and the app knows how
/// to cut), else the smallest H.264 MP4 up to 480p.
int? pickArtworkLoopStream(List<ClipStreamOption> options, int maxHeight) {
  int? best;
  for (var i = 0; i < options.length; i++) {
    final option = options[i];
    if (!option.compatible || option.height <= 0 || option.height > 480) {
      continue;
    }
    if (best == null) {
      best = i;
      continue;
    }
    final current = options[best];
    final fits = option.height <= maxHeight;
    final currentFits = current.height <= maxHeight;
    final better = fits != currentFits
        ? fits
        : fits
        ? (option.height > current.height ||
              (option.height == current.height &&
                  option.bitrate < current.bitrate))
        : option.height < current.height;
    if (better) best = i;
  }
  return best;
}

/// The loop of the clip [videoId], or null when there is none to show.
Future<ArtworkLoopPlayer?> openArtworkLoop(
  String videoId,
  List<ClipGap> gaps,
) async {
  if (!isYoutubeVideoId(videoId)) return null;
  final file = await _loopFile(videoId, gaps);
  if (file == null) return null;
  final controller = VideoPlayerController.file(
    file,
    // The music keeps the audio focus: the picture is silent.
    videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
  );
  try {
    await controller.initialize().timeout(_timeout);
    await controller.setVolume(0);
    await controller.setLooping(true);
    return _VideoLoop(controller);
  } catch (e) {
    logger.log('Breeze animated artwork: loop not played', error: e);
    await controller.dispose();
    // A file the phone cannot play is not tried again.
    try {
      await file.delete();
    } catch (_) {}
    return null;
  }
}

Directory? _folder;

Future<Directory> _loopFolder() async {
  final known = _folder;
  if (known != null) return known;
  final folder = Directory(
    '${(await getTemporaryDirectory()).path}/breeze_loops',
  );
  await folder.create(recursive: true);
  return _folder = folder;
}

/// The loop's file: the one kept, or cut from the clip now.
Future<File?> _loopFile(String videoId, List<ClipGap> gaps) async {
  final folder = await _loopFolder();
  // « -2 »: loops cut before 3.1.1 still tell the whole clip's length
  // and freeze after one pass; they are cut again.
  final file = File('${folder.path}/$videoId-2.mp4');
  if (file.existsSync() && file.lengthSync() > 1024) {
    // Seen again: kept longer.
    try {
      file.setLastModifiedSync(DateTime.now());
    } catch (_) {}
    return file;
  }

  final manifest = await getManifestWithFallback(
    ytClient,
    videoId,
    timeout: _timeout,
  );
  final streams = manifest.videoOnly.toList();
  final index = pickArtworkLoopStream([
    for (final s in streams)
      ClipStreamOption(
        height: s.videoResolution.height,
        codec: s.videoCodec,
        mp4: s.container.name == 'mp4',
        bitrate: s.bitrate.bitsPerSecond,
      ),
  ], artworkLoopMaxHeight(metered: ondeaOnMeteredNetwork));
  if (index == null) return null;

  final client = http.Client();
  try {
    final bytes = await cutArtworkLoop(
      (start, end) => _fetchRange(
        client,
        streams[index].url,
        streamPlaybackHeaders(videoId),
        start,
        end,
      ),
      gaps: gaps,
    );
    if (bytes == null) return null;
    final part = File('${file.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(file.path);
    unawaited(_trimLoops(folder));
    return file;
  } finally {
    client.close();
  }
}

/// Fetches the bytes [start]..[end] (end excluded) of a file.
typedef ArtworkLoopFetch = Future<Uint8List?> Function(int start, int end);

/// Cuts a loop out of a clip's video file, read through [fetch]: its
/// head and index first (a few kB), then the two or three pieces of the
/// part to loop (see [artworkLoopWindow] and [pickArtworkLoopPieces]).
/// Null when the file is not one the app knows how to cut, the clip is
/// too short or the pieces are too heavy.
Future<Uint8List?> cutArtworkLoop(
  ArtworkLoopFetch fetch, {
  List<ClipGap> gaps = const [],
  int maxBytes = artworkLoopMaxBytes,
}) async {
  var start = await fetch(0, 4096);
  if (start == null) return null;
  var head = readLoopSliceHead(start);
  if (head != null && !head.complete && head.needBytes > start.length) {
    if (head.needBytes > 256 * 1024) return null;
    start = await fetch(0, head.needBytes);
    if (start == null) return null;
    head = readLoopSliceHead(start);
  }
  if (head == null || !head.complete) return null;

  final pieces = head.pieces;
  final window = artworkLoopWindow(
    pieces.last.start + pieces.last.length,
    gaps: gaps,
  );
  if (window == null) return null;
  final picked = pickArtworkLoopPieces(
    [
      for (final piece in pieces)
        (start: piece.start, length: piece.length, bytes: piece.bytes),
    ],
    window,
    maxBytes: maxBytes,
  );
  if (picked == null) return null;
  final first = pieces[picked.first];
  final last = pieces[picked.first + picked.count - 1];
  final body = await fetch(first.offset, last.offset + last.bytes);
  if (body == null) return null;
  return buildLoopSlice(
    head.init!,
    body,
    length: last.start + last.length - first.start,
  );
}

Future<Uint8List?> _fetchRange(
  http.Client client,
  Uri url,
  Map<String, String> headers,
  int start,
  int end,
) async {
  if (url.scheme != 'https' || end <= start) return null;
  final wanted = end - start;
  if (wanted > artworkLoopMaxBytes + 256 * 1024) return null;
  final request = http.Request('GET', url)
    ..headers.addAll(headers)
    ..headers['range'] = 'bytes=$start-${end - 1}';
  try {
    final response = await client.send(request).timeout(_timeout);
    // 206: the part asked for. Anything else (the whole file, an error)
    // is not read.
    if (response.statusCode != 206) {
      unawaited(response.stream.listen((_) {}).cancel());
      logger.log(
        'Breeze animated artwork: the video answered ${response.statusCode}',
      );
      return null;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      builder.add(chunk);
      if (builder.length > wanted) return null;
    }
    // The file's first bytes may be fewer than asked (a tiny file).
    if (builder.length != wanted && start != 0) return null;
    return builder.takeBytes();
  } on Exception catch (e) {
    // Never the error itself: it names the stream's signed address.
    logger.log('Breeze animated artwork: fetch failed (${e.runtimeType})');
    return null;
  }
}

/// Keeps the [artworkLoopFilesKept] loops seen last.
Future<void> _trimLoops(Directory folder) async {
  try {
    final files = [
      for (final entry in folder.listSync())
        if (entry is File) entry,
    ]..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final file in files.skip(artworkLoopFilesKept)) {
      await file.delete();
    }
  } catch (e) {
    logger.log('Breeze animated artwork: loops not trimmed', error: e);
  }
}

/// Whether a loop that should play has stopped and must start again: its
/// picture has not moved for two checks in a row ([stillFor], one a
/// second), the player says it is not playing, or it went past its end
/// ([length]) without looping.
bool artworkLoopStalled({
  required Duration position,
  required Duration length,
  required int stillFor,
  required bool playing,
}) {
  if (!playing) return true;
  if (stillFor >= 2) return true;
  return length > Duration.zero &&
      position > length + const Duration(seconds: 1);
}

/// A loop played by the phone's video player.
class _VideoLoop implements ArtworkLoopPlayer {
  _VideoLoop(this._controller);

  final VideoPlayerController _controller;
  final _moving = ValueNotifier<bool>(false);
  Timer? _watch;
  Timer? _keep;
  bool _disposed = false;
  bool _wanted = false;
  int _checks = 0;
  Duration? _last;
  int _still = 0;

  @override
  ValueListenable<bool> get moving => _moving;

  @override
  Size get size => _controller.value.size;

  @override
  Widget buildView() => VideoPlayer(_controller);

  @override
  Future<void> play() async {
    if (_disposed) return;
    _wanted = true;
    await _controller.play();
    // Watched once seen to move: a loop that never started is not forced.
    if (_moving.value) _keepGoing();
    if (_moving.value || _watch != null) return;
    // The cover hides once the picture is seen to move (not on a first
    // still picture, nor on a video that never starts).
    _checks = 0;
    _watch = Timer.periodic(const Duration(milliseconds: 150), (_) async {
      if (_disposed) return;
      final at = await _controller.position;
      if (_disposed) return;
      if (at != null && at > const Duration(milliseconds: 120)) {
        _moving.value = true;
        _watch?.cancel();
        _watch = null;
        if (_wanted) _keepGoing();
      } else if (++_checks > 60) {
        // Nine seconds without a picture: the phone does not play it.
        _watch?.cancel();
        _watch = null;
        await _controller.pause();
      }
    });
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    _wanted = false;
    _watch?.cancel();
    _watch = null;
    _keep?.cancel();
    _keep = null;
    await _controller.pause();
  }

  /// Watches the loop while it should play: one that stopped (its end
  /// not followed by its start, a decoder that gave up, a player paused
  /// by the system) starts again from its first picture.
  void _keepGoing() {
    if (_keep != null) return;
    _last = null;
    _still = 0;
    _keep = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_disposed || !_wanted) return;
      final value = _controller.value;
      if (value.hasError) return;
      final at = await _controller.position;
      if (_disposed || !_wanted || at == null) return;
      _still = at == _last ? _still + 1 : 0;
      _last = at;
      if (!artworkLoopStalled(
        position: at,
        length: value.duration,
        stillFor: _still,
        playing: value.isPlaying,
      )) {
        return;
      }
      _still = 0;
      _last = null;
      try {
        await _controller.seekTo(Duration.zero);
        if (!_disposed && _wanted) await _controller.play();
      } catch (e) {
        logger.log('Breeze animated artwork: loop not restarted', error: e);
      }
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _wanted = false;
    _watch?.cancel();
    _watch = null;
    _keep?.cancel();
    _keep = null;
    await _controller.dispose();
    _moving.dispose();
  }
}
