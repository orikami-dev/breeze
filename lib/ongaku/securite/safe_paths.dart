/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Paths built from stored data (song ids, paths read back from Hive or a
/// backup) must stay in the app's folders: a "../" in them must not reach
/// another file.
library;

/// Whether [path] is a file or folder inside [dir] (not [dir] itself).
/// A path with a "." or ".." segment is refused rather than resolved, and
/// "/a/bc" is not inside "/a/b".
bool ondeaIsInside(String path, String dir) {
  if (path.isEmpty || dir.isEmpty || path.contains('\u0000')) return false;
  final root = dir.endsWith('/') ? dir : '$dir/';
  if (!path.startsWith(root) || path.length == root.length) return false;
  return !path
      .substring(root.length)
      .split('/')
      .any((segment) => segment == '..' || segment == '.');
}

/// [id] as one file name: no folder separator, no NUL. Song ids (YouTube
/// ids, `local_<hash>`) never hold one, so their files keep their names.
String ondeaSafeFileId(String id) => id.replaceAll(RegExp(r'[/\\\u0000]'), '_');
