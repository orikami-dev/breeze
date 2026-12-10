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
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:musify/ongaku/securite/safe_paths.dart';

/// Breeze 2.5: how the tag editor gets to write a phone file.
///
/// Files the app copied into its own folder are written directly. The
/// others belong to the phone's music library (MediaStore): Android 11+
/// lets an app change them only after the user agreed, in one system
/// dialog for the whole batch (`MediaStore.createWriteRequest`); the
/// content is then replaced through the media provider (BreezeTags.kt).
/// No « all files » access is ever asked.
abstract class TagFileAccess {
  /// True for files inside the app's own folders.
  bool ownedByApp(String path);

  /// Asks the user, once, for the right to change [paths]. The answer per
  /// path: true when it may be written.
  Future<Map<String, bool>> requestWrite(List<String> paths);

  /// Replaces the content of [target] with the bytes of [source].
  Future<void> replace(String target, String source);

  /// Tells the phone's media index that [paths] changed.
  Future<void> scan(List<String> paths);
}

/// The phone's: a method channel to packages/ongaku_android
/// (BreezeTags.kt).
class NativeTagFileAccess implements TagFileAccess {
  NativeTagFileAccess({required this.appDirs});

  /// The app's own folders (documents, support, cache).
  final List<String> appDirs;

  static const channel = MethodChannel('breeze/tags');

  @override
  bool ownedByApp(String path) =>
      appDirs.any((dir) => dir.isNotEmpty && ondeaIsInside(path, dir));

  @override
  Future<Map<String, bool>> requestWrite(List<String> paths) async {
    final answer = await channel.invokeMapMethod<String, Object?>(
      'requestWrite',
      {'paths': paths},
    );
    return {for (final path in paths) path: answer?[path] == true};
  }

  @override
  Future<void> replace(String target, String source) async {
    if (ownedByApp(target)) {
      await _replaceOwned(target, source);
      return;
    }
    await channel.invokeMethod<void>('replace', {
      'target': target,
      'source': source,
    });
  }

  @override
  Future<void> scan(List<String> paths) =>
      channel.invokeMethod<void>('scan', {'paths': paths});

  /// A picked image (or a downloaded cover) as a JPEG of at most
  /// [maxSide] pixels and about [maxBytes]; null if it is not an image.
  static Future<Uint8List?> coverJpeg(
    String imagePath, {
    int maxSide = 1000,
    int maxBytes = 500 * 1024,
  }) => channel.invokeMethod<Uint8List>('coverJpeg', {
    'path': imagePath,
    'maxSide': maxSide,
    'maxBytes': maxBytes,
  });
}

/// A file of the app's own folder: the new content goes next to it, then
/// takes its place in one rename.
Future<void> _replaceOwned(String target, String source) async {
  final next = File('$target.breeze-new');
  await File(source).copy(next.path);
  await next.rename(target);
}

/// A writer for tests and desktop: plain files, nothing to ask.
class PlainTagFileAccess implements TagFileAccess {
  const PlainTagFileAccess();

  @override
  bool ownedByApp(String path) => true;

  @override
  Future<Map<String, bool>> requestWrite(List<String> paths) async => {
    for (final path in paths) path: true,
  };

  @override
  Future<void> replace(String target, String source) =>
      _replaceOwned(target, source);

  @override
  Future<void> scan(List<String> paths) async {}
}
