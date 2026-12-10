/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Breeze 2.5: the folder chosen for automatic backups, seen through the
/// Storage Access Framework (a `content://` tree the user picked: a
/// folder of the phone, of the memory card or of a cloud app such as
/// Google Drive). Files are found by their display name, directly in the
/// folder (no subfolders).
///
/// Tests use a fake; the app uses [ChannelBackupFolder].
abstract interface class BackupFolder {
  /// Whether the folder can be written now.
  Future<BackupFolderState> state();

  /// The folder's name, for the page (null when unknown).
  Future<String?> label();

  /// The files in the folder.
  Future<List<BackupFolderEntry>> list();

  /// Writes [chunks] into a new file named [name] (replaced if it exists).
  /// Throws when the folder cannot be written.
  Future<void> write(String name, Stream<Uint8List> chunks);

  /// Renames [from] to [to]. False when the folder cannot rename (then the
  /// caller copies).
  Future<bool> rename(String from, String to);

  /// Copies [from] into a new file [to].
  Future<void> copy(String from, String to);

  /// The first [maxBytes] bytes of [name] (all of it when shorter).
  Future<Uint8List> read(String name, {int? maxBytes});

  Future<void> delete(String name);
}

enum BackupFolderState {
  ok,

  /// Access was taken back (the folder was chosen again elsewhere, or the
  /// app's data was cleared).
  denied,

  /// The folder is gone (deleted, memory card out, cloud app signed out).
  missing,
}

class BackupFolderEntry {
  const BackupFolderEntry({
    required this.name,
    required this.size,
    this.modified,
  });

  final String name;
  final int size;
  final DateTime? modified;
}

/// The Android side (`packages/ongaku_android`, `BackupFolderChannel.kt`).
class ChannelBackupFolder implements BackupFolder {
  ChannelBackupFolder(this.tree);

  /// The tree URI given by the folder picker.
  final String tree;

  static const channel = MethodChannel('ongaku_android/sauvegarde');

  /// Bytes sent per call while writing: the UI thread never carries a
  /// whole file at once.
  static const chunkBytes = 256 * 1024;

  Map<String, Object?> _args([Map<String, Object?> more = const {}]) => {
    'tree': tree,
    ...more,
  };

  @override
  Future<BackupFolderState> state() async {
    try {
      final value = await channel.invokeMethod<String>('state', _args());
      return switch (value) {
        'ok' => BackupFolderState.ok,
        'denied' => BackupFolderState.denied,
        _ => BackupFolderState.missing,
      };
    } on MissingPluginException {
      return BackupFolderState.missing;
    }
  }

  @override
  Future<String?> label() async {
    try {
      return await channel.invokeMethod<String>('label', _args());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<BackupFolderEntry>> list() async {
    final raw = await channel.invokeListMethod<Object?>('list', _args());
    return [
      for (final item in raw ?? const [])
        if (item is Map && item['name'] is String)
          BackupFolderEntry(
            name: item['name'] as String,
            size: item['size'] is int ? item['size'] as int : 0,
            modified: item['modified'] is int && (item['modified'] as int) > 0
                ? DateTime.fromMillisecondsSinceEpoch(item['modified'] as int)
                : null,
          ),
    ];
  }

  @override
  Future<void> write(String name, Stream<Uint8List> chunks) async {
    final handle = await channel.invokeMethod<int>(
      'create',
      _args({'name': name}),
    );
    if (handle == null) throw StateError('No file');
    try {
      await for (final chunk in chunks) {
        for (var at = 0; at < chunk.length; at += chunkBytes) {
          final end = at + chunkBytes < chunk.length
              ? at + chunkBytes
              : chunk.length;
          await channel.invokeMethod<void>('append', {
            'handle': handle,
            'bytes': Uint8List.sublistView(chunk, at, end),
          });
        }
      }
      await channel.invokeMethod<void>('close', {'handle': handle});
    } catch (_) {
      await channel
          .invokeMethod<void>('abort', {'handle': handle})
          .catchError((Object _) {});
      rethrow;
    }
  }

  @override
  Future<bool> rename(String from, String to) async =>
      await channel.invokeMethod<bool>(
        'rename',
        _args({'name': from, 'to': to}),
      ) ??
      false;

  @override
  Future<void> copy(String from, String to) => channel.invokeMethod<void>(
    'copy',
    _args({'name': from, 'to': to}),
  );

  @override
  Future<Uint8List> read(String name, {int? maxBytes}) async =>
      await channel.invokeMethod<Uint8List>(
        'read',
        _args({'name': name, 'max': maxBytes ?? -1}),
      ) ??
      Uint8List(0);

  @override
  Future<void> delete(String name) =>
      channel.invokeMethod<void>('delete', _args({'name': name}));

  /// Gives back the access to [tree] (another folder was chosen).
  static Future<void> release(String tree) async {
    try {
      await channel.invokeMethod<void>('release', {'tree': tree});
    } catch (_) {}
  }
}
