/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';
import 'dart:ffi' show Abi;

import 'package:flutter/foundation.dart' show immutable;
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart'
    show ondeaUpdateMaxBytes, ondeaValidUpdateCheck;

/// Breeze 2.3 « Mises à jour »: check.json as the app reads it.
///
/// The file lives on the `update` branch of the release repository (see
/// `brand.dart`). Ongaku's fields stay as they were and every new one is
/// optional, so an old file still works and an old app ignores the new
/// fields:
///
/// ```json
/// {
///   "version": "3.1.0",
///   "url": "https://github.com/orikami-dev/breeze/releases/download/v3.1.0/Breeze.apk",
///   "sha256": "<64 hex>",                       // of "url"
///   "size": 15673290,                           // of "url", bytes
///   "apks": {                                   // Breeze 3.1, one per ABI
///     "arm64-v8a":   {"url": "…/Breeze.apk", "sha256": "…", "size": 15673290},
///     "armeabi-v7a": {"url": "…/Breeze-armeabi-v7a.apk", "sha256": "…", "size": 14200000}
///   },
///   "date": "2026-12-24",                       // optional, yyyy-mm-dd
///   "major": true,                              // optional, shows ⭐
///   "notes": {"fr": ["…"], "en": ["…"]},        // optional, bullets
///   "notesurl": "https://raw.githubusercontent.com/…/3.1.0.md", // optional
///   "announcementurl": "https://…"              // optional (Musify's)
/// }
/// ```
///
/// Breeze 3.1, two APKs. `url`, `sha256` and `size` are ALWAYS the arm64
/// APK: every version up to 3.0.3 is arm64 only and reads these three (they
/// choose between `url` and `arm64url` by `uname -m`, 3.0.3 by the app's
/// ABI; whichever way they choose, they must land on the arm64 file).
/// From 3.1 the app reads `apks[<its ABI>]` ([BreezeUpdateInfo.apkFor]):
/// the link, the SHA-256 and the size of the file this phone downloads. An
/// arm64 copy falls back on the three old fields when `apks` has no
/// `arm64-v8a`; a copy of another ABI without its entry is offered nothing
/// (the arm64 APK would not install). `arm64url` / `arm64sha256` are still
/// read (never written): an arm64 link that wins over `url` on arm64.
///
/// Links to download or read must be https on GitHub's hosts
/// ([breezeUpdateHosts]); anything else refuses the whole file.

/// Hosts the update and its notes may come from.
const breezeUpdateHosts = {
  'github.com',
  'raw.githubusercontent.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
};

/// [value] as an https link on [breezeUpdateHosts], or null.
Uri? breezeUpdateLink(Object? value) {
  final uri = ondeaHttpsUri(value);
  if (uri == null) return null;
  if (!breezeUpdateHosts.contains(uri.host.toLowerCase())) return null;
  if (uri.hasPort && uri.port != 443) return null;
  return uri;
}

/// Bullets kept of a version's notes, and characters kept of each.
const breezeNotesMaxBullets = 16;
const breezeNotesMaxChars = 220;

/// The biggest check.json read (it is a few hundred bytes).
const breezeCheckMaxBytes = 64 * 1024;

/// Android's names of the two ABIs Breeze ships (the `lib/<abi>/` folder
/// of each APK, and the keys of check.json's `apks`).
const breezeAbiArm64 = 'arm64-v8a';
const breezeAbiArm32 = 'armeabi-v7a';

/// Android's name of the ABI this copy of the app runs as, or null off
/// Android. The process's own ABI, not the kernel's (`uname -m`): many TV
/// boxes run a 64-bit kernel under a 32-bit-only system, where an arm64
/// APK does not install.
String? breezeCurrentAbi([Abi? abi]) {
  final current = abi ?? Abi.current();
  if (current == Abi.androidArm64) return breezeAbiArm64;
  if (current == Abi.androidArm) return breezeAbiArm32;
  if (current == Abi.androidX64) return 'x86_64';
  if (current == Abi.androidIA32) return 'x86';
  return null;
}

/// Breeze 3.1: one APK of a release: its link, and the SHA-256 and the
/// size in bytes of that very file, when check.json gives them.
@immutable
class BreezeApk {
  const BreezeApk({required this.url, this.sha256, this.size});

  final Uri url;
  final String? sha256;
  final int? size;

  BreezeApk withSize(int? size) =>
      BreezeApk(url: url, sha256: sha256, size: size ?? this.size);

  Map<String, Object?> toJson() => {
    'url': '$url',
    if (sha256 != null) 'sha256': sha256,
    if (size != null) 'size': size,
  };
}

/// A release on offer, read from check.json.
class BreezeUpdateInfo {
  const BreezeUpdateInfo({
    required this.version,
    this.url,
    this.arm64Url,
    this.sha256,
    this.arm64Sha256,
    this.size,
    this.apks = const {},
    this.date,
    this.major = false,
    this.notes = const {},
    this.notesUrl,
    this.announcementUrl,
  });

  final String version;

  /// The three fields every version reads: the arm64 APK (see the top).
  final Uri? url;
  final String? sha256;

  /// Size of [url]'s file in bytes, when known.
  final int? size;

  /// Read for old files only (never written): an arm64 link and its
  /// checksum, which win over [url] on arm64.
  final Uri? arm64Url;
  final String? arm64Sha256;

  /// Breeze 3.1: the APK of each ABI (`arm64-v8a`, `armeabi-v7a`).
  final Map<String, BreezeApk> apks;
  final DateTime? date;

  /// A big release (⭐ in the pop-up).
  final bool major;

  /// Bullets by language code ('fr', 'en').
  final Map<String, List<String>> notes;
  final Uri? notesUrl;
  final String? announcementUrl;

  /// Breeze 3.1: the file a copy of the app running as [abi] downloads
  /// (link, checksum, size), or null when this release has none for it.
  /// `apks[abi]` first. Without it, arm64 (and a platform without an
  /// Android ABI: tests, desktop) reads the fields of before 3.1; another
  /// ABI gets nothing, because those fields are the arm64 APK.
  BreezeApk? apkFor(String? abi) {
    final listed = apks[abi];
    if (listed != null) return listed;
    if (abi != null && abi != breezeAbiArm64) return null;
    if (arm64Url != null) {
      // The size of check.json is the main link's, not this one's.
      return BreezeApk(url: arm64Url!, sha256: arm64Sha256 ?? sha256);
    }
    return url == null
        ? null
        : BreezeApk(url: url!, sha256: sha256, size: size);
  }

  /// Notes in [language], else English, else French, else none.
  List<String> notesFor(String language) =>
      notes[language] ?? notes['en'] ?? notes['fr'] ?? const [];

  BreezeUpdateInfo copyWith({Map<String, List<String>>? notes}) =>
      BreezeUpdateInfo(
        version: version,
        url: url,
        arm64Url: arm64Url,
        sha256: sha256,
        arm64Sha256: arm64Sha256,
        size: size,
        apks: apks,
        date: date,
        major: major,
        notes: notes ?? this.notes,
        notesUrl: notesUrl,
        announcementUrl: announcementUrl,
      );

  /// The fields as check.json writes them (kept in the app's state).
  Map<String, Object?> toJson() => {
    'version': version,
    if (url != null) 'url': '$url',
    if (arm64Url != null) 'arm64url': '$arm64Url',
    if (sha256 != null) 'sha256': sha256,
    if (arm64Sha256 != null) 'arm64sha256': arm64Sha256,
    if (size != null) 'size': size,
    if (apks.isNotEmpty)
      'apks': {for (final e in apks.entries) e.key: e.value.toJson()},
    if (date != null) 'date': _isoDate(date!),
    if (major) 'major': true,
    if (notes.isNotEmpty) 'notes': notes,
    if (notesUrl != null) 'notesurl': '$notesUrl',
    if (announcementUrl != null) 'announcementurl': announcementUrl,
  };
}

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

final _sha256 = RegExp(r'^[0-9a-fA-F]{64}$');
final _isoDay = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');
final _language = RegExp(r'^[a-z]{2}$');
final _abiName = RegExp(r'^[a-z0-9_-]{2,24}$');

/// ABIs kept of check.json's `apks` (Breeze ships two).
const breezeApksMax = 8;

/// check.json's text as a [BreezeUpdateInfo], or null when it is not one
/// (not JSON, too big, a bad version or link). Never throws.
BreezeUpdateInfo? parseBreezeUpdateCheck(String body) {
  if (body.length > breezeCheckMaxBytes) return null;
  try {
    return breezeUpdateInfoFrom(json.decode(body));
  } catch (_) {
    return null;
  }
}

/// [decoded] check.json as a [BreezeUpdateInfo], or null. Unknown fields
/// are ignored; a new field that is wrong is dropped, while a wrong version
/// or link refuses the whole file (as Ongaku's check did): that goes for
/// the link of every APK of `apks` too.
BreezeUpdateInfo? breezeUpdateInfoFrom(Object? decoded) {
  final map = ondeaValidUpdateCheck(decoded);
  if (map == null) return null;
  final apks = _apksFrom(map['apks']);
  if (apks == null) return null;
  final date = map['date'] is String
      ? _isoDay.firstMatch(map['date'] as String)
      : null;
  DateTime? day;
  if (date != null) {
    final y = int.parse(date.group(1)!);
    final m = int.parse(date.group(2)!);
    final d = int.parse(date.group(3)!);
    if (m >= 1 && m <= 12 && d >= 1 && d <= 31) day = DateTime(y, m, d);
  }
  final announcement = ondeaHttpsUri(map['announcementurl']);
  return BreezeUpdateInfo(
    version: '${map['version']}',
    url: breezeUpdateLink(map['url']),
    arm64Url: breezeUpdateLink(map['arm64url']),
    sha256: _shaFrom(map['sha256']),
    arm64Sha256: _shaFrom(map['arm64sha256']),
    size: _sizeFrom(map['size']),
    apks: apks,
    date: day,
    major: map['major'] == true,
    notes: breezeNotesFrom(map['notes']),
    notesUrl: breezeUpdateLink(map['notesurl']),
    announcementUrl: announcement?.toString(),
  );
}

String? _shaFrom(Object? value) {
  final text = value is String ? value.trim() : null;
  return text != null && _sha256.hasMatch(text) ? text.toLowerCase() : null;
}

int? _sizeFrom(Object? value) =>
    value is int && value > 0 && value <= ondeaUpdateMaxBytes ? value : null;

/// The `apks` field: ABI → {url, sha256, size}. Empty when there is none
/// (or it is not a map); null, which refuses the file, when an entry's
/// link is not an https link on GitHub's hosts. An entry without a link,
/// or under a name that is not an ABI's, is dropped.
Map<String, BreezeApk>? _apksFrom(Object? value) {
  if (value is! Map) return const {};
  final result = <String, BreezeApk>{};
  for (final entry in value.entries) {
    final abi = entry.key;
    final fields = entry.value;
    if (abi is! String || !_abiName.hasMatch(abi) || fields is! Map) continue;
    if (fields['url'] == null) continue;
    final url = breezeUpdateLink(fields['url']);
    if (url == null) return null;
    result[abi] = BreezeApk(
      url: url,
      sha256: _shaFrom(fields['sha256']),
      size: _sizeFrom(fields['size']),
    );
    if (result.length >= breezeApksMax) break;
  }
  return result;
}

/// The `notes` field: a map of language → bullets (or one text), or bullets
/// (or one text) for every language, read as English. Capped.
Map<String, List<String>> breezeNotesFrom(Object? value) {
  List<String> bullets(Object? v) {
    if (v is String) return breezeNoteBullets(v);
    if (v is! List) return const [];
    final out = <String>[];
    for (final item in v) {
      if (item is! String) continue;
      final line = breezeCleanNote(item);
      if (line.isNotEmpty) out.add(line);
      if (out.length >= breezeNotesMaxBullets) break;
    }
    return out;
  }

  final result = <String, List<String>>{};
  if (value is Map) {
    for (final entry in value.entries) {
      final key = '${entry.key}'.toLowerCase();
      if (!_language.hasMatch(key)) continue;
      final list = bullets(entry.value);
      if (list.isNotEmpty) result[key] = list;
      if (result.length >= 8) break;
    }
  } else {
    final list = bullets(value);
    if (list.isNotEmpty) result['en'] = list;
  }
  return result;
}

final _controls = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);
final _mdLink = RegExp(r'!?\[([^\]]*)\]\([^)]*\)');
final _htmlTag = RegExp('<[^>]{0,200}>');
final _emphasis = RegExp(r'(\*\*|__|\*|`|~~)');
final _bulletMark = RegExp(r'^\s*(?:[-*+•]|\d{1,2}[.)])\s+');
final _heading = RegExp(r'^\s*#{1,6}\s*');
final _spaces = RegExp(r'\s+');

/// One line of release notes as plain text: no markdown marks, links kept
/// as their words, no control characters, capped.
String breezeCleanNote(String line) {
  var text = line.replaceAll(_controls, ' ');
  text = text.replaceFirst(_bulletMark, '').replaceFirst(_heading, '');
  text = text.replaceAllMapped(_mdLink, (m) => m.group(1) ?? '');
  text = text.replaceAll(_htmlTag, '').replaceAll(_emphasis, '');
  text = text.replaceAll(_spaces, ' ').trim();
  if (text.length > breezeNotesMaxChars) {
    text = '${text.substring(0, breezeNotesMaxChars - 1).trimRight()}…';
  }
  return text;
}

/// The bullets of a text (`- item` lines); a text without bullets gives
/// its non-empty lines that are not headings. Capped.
List<String> breezeNoteBullets(String text) {
  final lines = const LineSplitter().convert(text);
  final bullets = lines.where(_bulletMark.hasMatch).toList();
  final source = bullets.isNotEmpty
      ? bullets
      : lines.where((l) => !_heading.hasMatch(l)).toList();
  final out = <String>[];
  for (final line in source) {
    final clean = breezeCleanNote(line);
    if (clean.isNotEmpty) out.add(clean);
    if (out.length >= breezeNotesMaxBullets) break;
  }
  return out;
}

/// The heading of a language section in docs/releases/<version>.md.
const _sections = {
  'fr': ['français', 'francais', 'french'],
  'en': ['english', 'anglais'],
};

/// A release notes file (docs/releases/<version>.md, a GitHub release
/// body) as bullets by language: the `- ` lines under `## Français` and
/// `## English`. A file without those sections gives its bullets as
/// English. Text beyond 64 KB is ignored.
Map<String, List<String>> breezeNotesFromMarkdown(String markdown) {
  final text = markdown.length > breezeCheckMaxBytes
      ? markdown.substring(0, breezeCheckMaxBytes)
      : markdown;
  final sections = <String, StringBuffer>{};
  String? current;
  var found = false;
  for (final line in const LineSplitter().convert(text)) {
    final heading = RegExp(r'^\s*#{1,3}\s+(.*)$').firstMatch(line);
    if (heading != null) {
      final title = heading.group(1)!.trim().toLowerCase();
      current = null;
      for (final entry in _sections.entries) {
        if (entry.value.any(title.startsWith)) {
          current = entry.key;
          found = true;
        }
      }
      continue;
    }
    if (current != null && _bulletMark.hasMatch(line)) {
      (sections[current] ??= StringBuffer()).writeln(line);
    }
  }
  if (!found) {
    final bullets = text.split('\n').where(_bulletMark.hasMatch).join('\n');
    final list = breezeNoteBullets(bullets);
    return list.isEmpty ? const {} : {'en': list};
  }
  return {
    for (final entry in sections.entries)
      if (breezeNoteBullets(entry.value.toString()).isNotEmpty)
        entry.key: breezeNoteBullets(entry.value.toString()),
  };
}

/// Whether [latest] is a higher dotted version than [current] ('2.3' is
/// the same as '2.3.0'). False when either is not dotted numbers.
bool breezeVersionIsNewer(String current, String latest) =>
    breezeCompareVersions(latest, current) > 0;

/// Compares two dotted versions; malformed ones count as 0.
int breezeCompareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  final x = parts(a);
  final y = parts(b);
  final n = x.length > y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final p = i < x.length ? x[i] : 0;
    final q = i < y.length ? y[i] : 0;
    if (p != q) return p.compareTo(q);
  }
  return 0;
}

/// [bytes] as the pop-up says it: « 17 Mo », « 8,4 Mo », « 17 MB ».
String breezeUpdateSize(int bytes, String language) {
  final french = language == 'fr';
  final mb = bytes / 1000000;
  String number;
  if (mb >= 10) {
    number = mb.round().toString();
  } else {
    number = mb < 0.1 ? '0.1' : mb.toStringAsFixed(1);
    if (number.endsWith('.0')) number = number.substring(0, number.length - 2);
    if (french) number = number.replaceAll('.', ',');
  }
  return '$number ${french ? 'Mo' : 'MB'}';
}
