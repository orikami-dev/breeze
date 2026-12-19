/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/maj/update_check.dart';
import 'package:musify/ongaku/maj/update_download.dart';

/// Breeze 2.3 « Mises à jour »: one release's download, check and
/// install, as the pop-up and the notification show it. It lives outside
/// the pop-up, so closing the pop-up does not stop the download.

enum BreezeFlowPhase {
  idle,
  downloading,
  verifying,

  /// Downloaded and verified: « Installer ».
  ready,

  /// The download broke (network, cancel): « Réessayer » continues it.
  failed,

  /// The file is not a Breeze update this phone may install.
  refused,
}

@immutable
class BreezeFlowStatus {
  const BreezeFlowStatus(this.phase, {this.received = 0, this.total});

  final BreezeFlowPhase phase;
  final int received;
  final int? total;

  /// 0..1, or null when the size is unknown.
  double? get fraction =>
      total == null || total! <= 0 ? null : (received / total!).clamp(0, 1);

  bool get busy =>
      phase == BreezeFlowPhase.downloading ||
      phase == BreezeFlowPhase.verifying;
}

/// Says why a downloaded file must not be installed, null when it may.
typedef BreezeVerifier = Future<String?> Function(File file, String? sha256);

/// Shows the download in a notification (Android, when allowed).
abstract class BreezeProgressNotifier {
  const BreezeProgressNotifier();
  Future<void> progress(String version, int received, int? total);
  Future<void> done(String version, {required bool ready});
}

class BreezeUpdateFlow extends ValueNotifier<BreezeFlowStatus> {
  BreezeUpdateFlow({
    required this.info,
    required this.downloader,
    required this.updateFile,
    required this.verify,
    this.apk,
    this.notifier,
    this.onReady,
  }) : super(const BreezeFlowStatus(BreezeFlowPhase.idle));

  final BreezeUpdateInfo info;
  final BreezeUpdateDownloader downloader;
  final Future<File> Function() updateFile;
  final BreezeVerifier verify;

  /// Breeze 3.1: the file this phone downloads ([BreezeUpdateInfo.apkFor]
  /// of the app's ABI): its link, checksum and size. Null when the release
  /// has no APK for this phone (nothing to download; a file already
  /// downloaded can still be installed).
  final BreezeApk? apk;
  final BreezeProgressNotifier? notifier;

  /// Called once the file is verified (to remember it for the next start).
  final void Function(String version, String? sha256)? onReady;

  BreezeCancelToken? _cancel;
  DateTime _lastNotified = DateTime.fromMillisecondsSinceEpoch(0);

  /// Marks an already downloaded and verified file as ready.
  void markReady() => value = const BreezeFlowStatus(BreezeFlowPhase.ready);

  /// Downloads (continuing a broken download), then verifies. Does nothing
  /// while busy or once ready.
  Future<void> start() async {
    if (value.busy || value.phase == BreezeFlowPhase.ready) return;
    final cancel = _cancel = BreezeCancelToken();
    final apk = this.apk;
    value = BreezeFlowStatus(BreezeFlowPhase.downloading, total: apk?.size);
    final File file;
    final sha = apk?.sha256;
    try {
      if (apk == null) throw StateError('no download link');
      file = await updateFile();
      _forgetOtherVersion(file);
      await downloader.download(
        apk.url,
        file,
        cancel: cancel,
        expectedSize: apk.size,
        onProgress: (received, total) {
          if (cancel.cancelled) return;
          value = BreezeFlowStatus(
            BreezeFlowPhase.downloading,
            received: received,
            total: total ?? apk.size,
          );
          _notify(received, total ?? apk.size);
        },
      );
    } catch (e) {
      if (e is! BreezeDownloadCancelled) {
        logger.log('Breeze update download', error: e);
      }
      value = BreezeFlowStatus(
        BreezeFlowPhase.failed,
        received: value.received,
        total: value.total,
      );
      await notifier?.done(info.version, ready: false);
      return;
    } finally {
      if (identical(_cancel, cancel)) _cancel = null;
    }
    value = const BreezeFlowStatus(BreezeFlowPhase.verifying);
    String? problem;
    try {
      problem = await verify(file, sha);
    } catch (e) {
      problem = 'unreadable ($e)';
    }
    if (problem != null) {
      logger.log('Breeze update refused: $problem');
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
      value = const BreezeFlowStatus(BreezeFlowPhase.refused);
      await notifier?.done(info.version, ready: false);
      return;
    }
    value = const BreezeFlowStatus(BreezeFlowPhase.ready);
    onReady?.call(info.version, sha);
    await notifier?.done(info.version, ready: true);
  }

  /// A part left by another version's download is not continued: the
  /// version a part belongs to is written next to it.
  void _forgetOtherVersion(File file) {
    try {
      final mark = File('${file.path}.version');
      final part = File('${file.path}.part');
      final owner = mark.existsSync() ? mark.readAsStringSync() : null;
      if (owner != info.version && part.existsSync()) part.deleteSync();
      mark.writeAsStringSync(info.version);
    } catch (_) {}
  }

  /// Stops the download; the part already received is kept.
  void cancel() => _cancel?.cancel();

  void _notify(int received, int? total) {
    final now = DateTime.now();
    if (now.difference(_lastNotified) < const Duration(milliseconds: 700)) {
      return;
    }
    _lastNotified = now;
    notifier?.progress(info.version, received, total);
  }
}
