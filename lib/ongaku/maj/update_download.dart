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

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/maj/update_check.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart'
    show
        ondeaUpdateIdleTimeout,
        ondeaUpdateMaxBytes,
        ondeaUpdateRequestTimeout,
        ondeaUpdateTotalTimeout;

/// Breeze 2.3 « Mises à jour »: the APK download, with progress, a cancel
/// button and resuming where a broken download stopped.
///
/// The rules of Ongaku's download stay: https on GitHub's hosts only, an
/// answer of 200 (or 206 when resuming), at most [ondeaUpdateMaxBytes],
/// given up when the server stalls. The file is written as `<target>.part`
/// and only takes its name once complete; the part is kept after a network
/// failure or a cancel so the next try continues it.

/// Thrown when the user cancelled.
class BreezeDownloadCancelled implements Exception {
  const BreezeDownloadCancelled();
  @override
  String toString() => 'cancelled';
}

/// Cancels a download from the pop-up or the notification.
class BreezeCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get cancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// Progress: bytes received so far, and in all when known.
typedef BreezeProgress = void Function(int received, int? total);

final _contentRange = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$');

/// Downloads [url] into [target], continuing `<target>.part` when there is
/// one. [expectedSize] (from check.json), when given, must match the end
/// result. Throws on failure; [BreezeDownloadCancelled] on cancel.
Future<void> breezeDownloadUpdate(
  Uri url,
  File target, {
  http.Client? client,
  BreezeProgress? onProgress,
  BreezeCancelToken? cancel,
  int? expectedSize,
  int maxBytes = ondeaUpdateMaxBytes,
  Duration idleTimeout = ondeaUpdateIdleTimeout,
  Duration totalTimeout = ondeaUpdateTotalTimeout,
}) async {
  if (breezeUpdateLink(url.toString()) == null) {
    throw ArgumentError('update link is not https on GitHub');
  }
  if (cancel?.cancelled ?? false) throw const BreezeDownloadCancelled();
  final c = client ?? http.Client();
  final part = File('${target.path}.part');
  void dropPart() {
    try {
      if (part.existsSync()) part.deleteSync();
    } catch (_) {}
  }

  try {
    var start = part.existsSync() ? part.lengthSync() : 0;
    if (start > maxBytes || (expectedSize != null && start > expectedSize)) {
      dropPart();
      start = 0;
    }
    final request = http.Request('GET', url);
    if (start > 0) request.headers['Range'] = 'bytes=$start-';
    final response = await c.send(request).timeout(ondeaUpdateRequestTimeout);
    if (response.statusCode == 416 &&
        start > 0 &&
        expectedSize != null &&
        start == expectedSize) {
      // Already complete.
      await response.stream.drain<void>().catchError((_) {});
    } else {
      var append = false;
      int? total;
      if (response.statusCode == 206 && start > 0) {
        final range = _contentRange.firstMatch(
          response.headers['content-range']?.trim() ?? '',
        );
        if (range == null || int.parse(range.group(1)!) != start) {
          throw HttpException('bad range', uri: url);
        }
        append = true;
        total = int.tryParse(range.group(3)!);
      } else if (response.statusCode == 200) {
        start = 0;
        total = response.contentLength;
      } else {
        if (response.statusCode == 416) dropPart();
        throw HttpException('status ${response.statusCode}', uri: url);
      }
      total ??= expectedSize;
      if (total != null && total > maxBytes) {
        dropPart();
        throw const FileSystemException('update too large');
      }
      final sink = part.openWrite(
        mode: append ? FileMode.writeOnlyAppend : FileMode.writeOnly,
      );
      var received = start;
      onProgress?.call(received, total);
      final done = Completer<void>();
      StreamSubscription<List<int>>? sub;
      void fail(Object e) {
        unawaited(sub?.cancel());
        if (!done.isCompleted) done.completeError(e);
      }

      sub = response.stream
          .timeout(idleTimeout)
          .listen(
            (chunk) {
              received += chunk.length;
              if (received > maxBytes) {
                fail(const FileSystemException('update too large'));
                return;
              }
              sink.add(chunk);
              onProgress?.call(received, total);
            },
            onError: fail,
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );
      cancel?._onCancel = () => fail(const BreezeDownloadCancelled());
      try {
        await done.future.timeout(totalTimeout);
      } on FileSystemException {
        await sink.close().catchError((_) {});
        dropPart();
        rethrow;
      } finally {
        cancel?._onCancel = null;
        await sink.close().catchError((_) {});
      }
    }
    final length = part.lengthSync();
    if (expectedSize != null && length != expectedSize) {
      dropPart();
      throw const FileSystemException('update size does not match');
    }
    if (target.existsSync()) target.deleteSync();
    await part.rename(target.path);
  } finally {
    if (client == null) c.close();
  }
}

/// Where the download goes, replaced by a fake in tests.
abstract class BreezeUpdateDownloader {
  const BreezeUpdateDownloader();

  Future<void> download(
    Uri url,
    File target, {
    BreezeProgress? onProgress,
    BreezeCancelToken? cancel,
    int? expectedSize,
  });
}

class HttpBreezeUpdateDownloader extends BreezeUpdateDownloader {
  const HttpBreezeUpdateDownloader();

  @override
  Future<void> download(
    Uri url,
    File target, {
    BreezeProgress? onProgress,
    BreezeCancelToken? cancel,
    int? expectedSize,
  }) => breezeDownloadUpdate(
    url,
    target,
    onProgress: onProgress,
    cancel: cancel,
    expectedSize: expectedSize,
  );
}
