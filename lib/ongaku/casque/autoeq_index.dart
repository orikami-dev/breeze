/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Égaliseur automatique »: the list of headphone models of
/// the AutoEq project (github.com/jaakkopasanen/AutoEq, MIT), as names and
/// folders only. Pure Dart (no Flutter), so `scripts/make_autoeq_index.dart`
/// builds the bundled list with the same code the app reads it with.
library;

/// How a model sits on the ear, from its AutoEq folder.
enum AutoEqForm { overEar, inEar, earbud }

/// One model of the list: where its files are in AutoEq's `results`.
class AutoEqEntry {
  const AutoEqEntry({required this.name, required this.folder});

  /// "Sennheiser HD 650".
  final String name;

  /// "oratory1990/over-ear": who measured it and on what.
  final String folder;

  /// Who measured it ("oratory1990", "crinacle", "Rtings"...).
  String get source => folder.split('/').first;

  AutoEqForm get form {
    final rig = folder.toLowerCase();
    if (rig.endsWith('over-ear')) return AutoEqForm.overEar;
    if (rig.endsWith('earbud')) return AutoEqForm.earbud;
    return AutoEqForm.inEar;
  }

  @override
  bool operator ==(Object other) =>
      other is AutoEqEntry && other.name == name && other.folder == folder;

  @override
  int get hashCode => Object.hash(name, folder);

  @override
  String toString() => 'AutoEqEntry($name, $folder)';
}

/// Most models the list may hold (AutoEq has about 6,000).
const autoEqMaxEntries = 20000;

final _control = RegExp(r'[\u0000-\u001F\u007F]');

/// A name or folder part that can be one URL path segment and one line of
/// the list.
bool autoEqSafeSegment(String value) =>
    value.isNotEmpty &&
    value.length <= 120 &&
    value.trim() == value &&
    value != '.' &&
    value != '..' &&
    !value.contains('/') &&
    !value.contains(r'\') &&
    !value.contains('\t') &&
    !_control.hasMatch(value);

bool _safeFolder(String folder) {
  final parts = folder.split('/');
  return parts.length == 2 && parts.every(autoEqSafeSegment);
}

final _link = RegExp(r'^- \[(.+)\]\(\./(.+)\)(?: by .*)?$');

/// The models of AutoEq's `results/README.md` (the recommended result of
/// each model) or `INDEX.md`: lines like
/// `- [Name](./source/rig/Name)`. Anything else is ignored; a model listed
/// twice keeps its first line.
List<AutoEqEntry> parseAutoEqMarkdown(String markdown) {
  final entries = <AutoEqEntry>[];
  final seen = <String>{};
  for (final raw in markdown.split('\n')) {
    if (entries.length >= autoEqMaxEntries) break;
    final line = raw.trimRight();
    if (!line.startsWith('- [')) continue;
    final match = _link.firstMatch(line);
    if (match == null) continue;
    final String path;
    try {
      path = Uri.decodeFull(match.group(2)!);
    } on ArgumentError {
      continue;
    } on FormatException {
      continue;
    }
    final parts = path.split('/');
    if (parts.length != 3) continue;
    final name = parts[2];
    final folder = '${parts[0]}/${parts[1]}';
    // The link's text is the folder's name; a line where they differ is
    // not one of the list's.
    if (name != match.group(1) || !autoEqSafeSegment(name)) continue;
    if (!_safeFolder(folder)) continue;
    if (seen.add(name.toLowerCase())) {
      entries.add(AutoEqEntry(name: name, folder: folder));
    }
  }
  return entries;
}

const _header = '#breeze-autoeq 1';

/// The list as the app keeps it: the folders once, then one line per
/// model (`name<TAB>folder number`).
String encodeAutoEqIndex(List<AutoEqEntry> entries) {
  final folders = <String>[];
  final numbers = <String, int>{};
  final lines = <String>[];
  for (final entry in entries) {
    final number = numbers.putIfAbsent(entry.folder, () {
      folders.add(entry.folder);
      return folders.length - 1;
    });
    lines.add('${entry.name}\t$number');
  }
  return [
    _header,
    for (final folder in folders) '@$folder',
    ...lines,
  ].join('\n');
}

/// Reads [encodeAutoEqIndex]'s text; lines that are not right are left
/// out, a text that is not the list gives nothing.
List<AutoEqEntry> decodeAutoEqIndex(String text) {
  final lines = text.split('\n');
  if (lines.isEmpty || lines.first.trim() != _header) return const [];
  final folders = <String>[];
  final entries = <AutoEqEntry>[];
  for (final raw in lines.skip(1)) {
    if (entries.length >= autoEqMaxEntries) break;
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    if (line.startsWith('@')) {
      final folder = line.substring(1);
      // A bad folder keeps its number, so the others stay right.
      folders.add(_safeFolder(folder) ? folder : '');
      continue;
    }
    final tab = line.lastIndexOf('\t');
    if (tab <= 0) continue;
    final name = line.substring(0, tab);
    final number = int.tryParse(line.substring(tab + 1));
    if (number == null || number < 0 || number >= folders.length) continue;
    final folder = folders[number];
    if (folder.isEmpty || !autoEqSafeSegment(name)) continue;
    entries.add(AutoEqEntry(name: name, folder: folder));
  }
  return entries;
}

// --- Search and matching ---------------------------------------------------

const _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', //
  'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', //
  'œ': 'oe', 'æ': 'ae', 'ß': 'ss',
};

final _notWord = RegExp('[^a-z0-9]+');

/// Lower-case words of [text], accents removed.
List<String> autoEqTokens(String text) {
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_accents[char] ?? char);
  }
  return [
    for (final token in buffer.toString().split(_notWord))
      if (token.isNotEmpty) token,
  ];
}

/// The models matching what the user typed: every word typed must be in
/// the name ("wh1000" finds "WH-1000XM4"). Names starting with the search
/// come first, then names with a word starting with it.
List<AutoEqEntry> searchAutoEq(
  List<AutoEqEntry> entries,
  String query, {
  int limit = 60,
}) {
  final words = autoEqTokens(query);
  if (words.isEmpty) return entries.take(limit).toList();
  final joined = words.join();
  final scored = <(int, AutoEqEntry)>[];
  for (final entry in entries) {
    final tokens = autoEqTokens(entry.name);
    final compact = tokens.join();
    if (!words.every(compact.contains)) continue;
    final score = compact.startsWith(joined)
        ? 0
        : tokens.any((t) => t.startsWith(words.first))
        ? 1
        : 2;
    scored.add((score, entry));
  }
  scored.sort((a, b) {
    final byScore = a.$1.compareTo(b.$1);
    if (byScore != 0) return byScore;
    return a.$2.name.toLowerCase().compareTo(b.$2.name.toLowerCase());
  });
  return [for (final (_, entry) in scored.take(limit)) entry];
}

/// Words that make another model when they follow a name ("Buds2" is not
/// "Buds2 Pro").
const _qualifiers = {
  'pro', 'plus', 'max', 'ultra', 'lite', 'mini', 'se', 'fe', 'neo', 'air', //
  'live', 'studio', 'solo', 'flex', 'fit', 'sport', 'elite', 'ii', 'iii', //
  'iv', 'nc', 'anc', 'wireless', 'true', 's', 'x', 'z', 'a',
};

final _digits = RegExp(r'^\d+$');
final _hasDigit = RegExp(r'\d');
final _parenthesis = RegExp(r'\s*\([^)]*\)');

/// The model the Bluetooth name [deviceName] most likely is, or null. The
/// name must hold the whole model name (with or without its brand:
/// "WH-1000XM4" is "Sony WH-1000XM4"), not followed by a word that makes
/// another model. The longest model wins; a plain result is preferred to
/// its variants ("(ANC Off)"). Only ever used to propose, never to apply.
AutoEqEntry? matchAutoEqModel(String deviceName, List<AutoEqEntry> entries) {
  final tokens = autoEqTokens(deviceName);
  if (tokens.isEmpty || tokens.length > 12) return null;
  // Every run of words of the name, joined, with the word after it.
  final runs = <String, Set<String>>{};
  for (var start = 0; start < tokens.length; start++) {
    final buffer = StringBuffer();
    for (var end = start; end < tokens.length && end < start + 6; end++) {
      buffer.write(tokens[end]);
      final next = end + 1 < tokens.length ? tokens[end + 1] : '';
      (runs[buffer.toString()] ??= <String>{}).add(next);
    }
  }

  bool fits(String compact) {
    final after = runs[compact];
    if (after == null) return false;
    return after.any(
      (next) => !_qualifiers.contains(next) && !_digits.hasMatch(next),
    );
  }

  AutoEqEntry? best;
  var bestLength = 0;
  var bestPlain = false;
  for (final entry in entries) {
    final plainName = entry.name.replaceAll(_parenthesis, '');
    final plain = plainName.length == entry.name.length;
    final words = autoEqTokens(plainName);
    if (words.isEmpty) continue;
    final full = words.join();
    final model = words.length > 1 ? words.skip(1).join() : '';
    // Without its brand, a model must be precise enough: a number in it,
    // or a long name ("airpodspro").
    final modelOk =
        model.length >= 4 && (_hasDigit.hasMatch(model) || model.length >= 8);
    final int length;
    if (fits(full)) {
      length = full.length;
    } else if (modelOk && fits(model)) {
      length = model.length;
    } else {
      continue;
    }
    if (length > bestLength || (length == bestLength && plain && !bestPlain)) {
      best = entry;
      bestLength = length;
      bestPlain = plain;
    }
  }
  return best;
}
