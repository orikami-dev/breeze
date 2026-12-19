// FROZEN COPY, do not edit: lib/ongaku/maj/update_check.dart as published in
// Breeze 3.0.3 (git blob e5b3288b4c). Only its two package imports
// are replaced by `deps.dart` (the same code, frozen). Used by
// test/breeze_check_json_compat_test.dart to prove what those versions read
// in a check.json written today.
// ignore_for_file: type=lint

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

import 'deps.dart';

/// Breeze 2.3 « Mises à jour »: check.json as the app reads it.
///
/// The file lives on the `update` branch of the release repository (see
/// `brand.dart`). Ongaku's fields stay as they were and every new one is
/// optional, so an old file still works and an old app ignores the new
/// fields:
///
/// ```json
/// {
///   "version": "2.4.0",
///   "url": "https://github.com/orikami-dev/breeze/releases/download/v2.4.0/Breeze.apk",
///   "arm64url": "…same host rules…",            // optional
///   "sha256": "<64 hex>", "arm64sha256": "…",   // optional, checked
///   "size": 17345678,                           // optional, bytes
///   "date": "2026-12-24",                       // optional, yyyy-mm-dd
///   "major": true,                              // optional, shows ⭐
///   "notes": {"fr": ["…"], "en": ["…"]},        // optional, bullets
///   "notesurl": "https://raw.githubusercontent.com/…/2.4.0.md", // optional
///   "announcementurl": "https://…"              // optional (Musify's)
/// }
/// ```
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

/// A release on offer, read from check.json.
class BreezeUpdateInfo {
  const BreezeUpdateInfo({
    required this.version,
    this.url,
    this.arm64Url,
    this.sha256,
    this.arm64Sha256,
    this.size,
    this.date,
    this.major = false,
    this.notes = const {},
    this.notesUrl,
    this.announcementUrl,
  });

  final String version;
  final Uri? url;
  final Uri? arm64Url;
  final String? sha256;
  final String? arm64Sha256;

  /// Size of the APK in bytes, when known.
  final int? size;
  final DateTime? date;

  /// A big release (⭐ in the pop-up).
  final bool major;

  /// Bullets by language code ('fr', 'en').
  final Map<String, List<String>> notes;
  final Uri? notesUrl;
  final String? announcementUrl;

  /// The APK link for this phone: the arm64 one on arm64 when there is one.
  Uri? downloadUrl({required bool arm64}) =>
      arm64 ? (arm64Url ?? url) : (url ?? arm64Url);

  /// Breeze 3.0.3: whether this copy of the app runs as arm64, the ABI the
  /// arm64 APK needs. The process's own ABI, not the kernel's (`uname -m`):
  /// many TV boxes run a 64-bit kernel under a 32-bit-only system, where an
  /// arm64 APK does not install.
  static bool runsArm64([Abi? abi]) =>
      (abi ?? Abi.current()) == Abi.androidArm64;

  /// The checksum that goes with [downloadUrl].
  String? expectedSha256({required bool arm64}) =>
      arm64 && arm64Url != null ? (arm64Sha256 ?? sha256) : sha256;

  /// Notes in [language], else English, else French, else none.
  List<String> notesFor(String language) =>
      notes[language] ?? notes['en'] ?? notes['fr'] ?? const [];

  BreezeUpdateInfo copyWith({int? size, Map<String, List<String>>? notes}) =>
      BreezeUpdateInfo(
        version: version,
        url: url,
        arm64Url: arm64Url,
        sha256: sha256,
        arm64Sha256: arm64Sha256,
        size: size ?? this.size,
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
/// or link refuses the whole file (as Ongaku's check did).
BreezeUpdateInfo? breezeUpdateInfoFrom(Object? decoded) {
  final map = ondeaValidUpdateCheck(decoded);
  if (map == null) return null;
  String? sha(Object? value) {
    final text = value is String ? value.trim() : null;
    return text != null && _sha256.hasMatch(text) ? text.toLowerCase() : null;
  }

  final size = map['size'];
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
    sha256: sha(map['sha256']),
    arm64Sha256: sha(map['arm64sha256']),
    size: size is int && size > 0 && size <= ondeaUpdateMaxBytes ? size : null,
    date: day,
    major: map['major'] == true,
    notes: breezeNotesFrom(map['notes']),
    notesUrl: breezeUpdateLink(map['notesurl']),
    announcementUrl: announcement?.toString(),
  );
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
