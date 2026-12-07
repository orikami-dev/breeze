/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';

import 'package:musify/ongaku/brand.dart';

/// Installed package name, read from Android by the bridge: debug and
/// F-Droid builds add their own suffix to [androidApplicationId].
String? androidPackageName;

/// Package for resources and the artwork provider: the installed one, or the
/// release id until Android answered.
String androidPackageOr({bool fdroid = false}) =>
    androidPackageName ??
    (fdroid ? '$androidApplicationId.fdroid' : androidApplicationId);

String _encode(String value) =>
    base64Url.encode(utf8.encode(value)).replaceAll('=', '');

/// Artwork the car can load. Android Auto only reads `content://` and
/// `android.resource://` URIs: online covers (full resolution) and the
/// app's files go through the `ongaku_android` artwork provider.
Uri? carArtUri(Uri? art, {bool fdroid = false}) {
  if (art == null) return null;
  final authority = '${androidPackageOr(fdroid: fdroid)}.ongaku.art';
  switch (art.scheme) {
    case 'https':
      return Uri.parse('content://$authority/w/${_encode(art.toString())}');
    case 'http':
      // The provider only downloads over https; most image hosts serve both.
      final secure = art.replace(scheme: 'https');
      return Uri.parse('content://$authority/w/${_encode(secure.toString())}');
    case 'file':
      final path = art.toFilePath();
      return path.isEmpty
          ? null
          : Uri.parse('content://$authority/f/${_encode(path)}');
    case '':
      final path = art.toString();
      return path.startsWith('/')
          ? Uri.parse('content://$authority/f/${_encode(path)}')
          : null;
    default:
      return art;
  }
}

/// An icon of the app's drawables for the car (tabs, folders, actions).
Uri androidDrawableUri(String name, {bool fdroid = false}) => Uri.parse(
  'android.resource://${androidPackageOr(fdroid: fdroid)}/drawable/$name',
);
