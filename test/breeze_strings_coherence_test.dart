// Breeze 3.0.3 (« grande révision », cohérence): the strings maps of
// lib/ongaku/l10n stay whole and alive.
// - every English key has its French text (a missing one silently showed
//   English in the French app), and no language has a key English lacks;
// - every text a strings class offers is read somewhere in the app (78
//   texts of removed features were still shipped);
// - the French texts use the app's words: « Favori » (not « J'aime »),
//   « titres » (not « morceaux »), « Enchaînement » (not « Mode doux »),
//   « Paramètres » (not « Réglages »), and the ellipsis « … ».
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _language = RegExp(r"^    '([a-z]{2})': (?:<String, String>)?\{");
final _entry = RegExp(r"^      '(\w+)':(.*)$");
final _literal = RegExp(
  r"'((?:[^'\\]|\\.)*)'"
  '|'
  r'"((?:[^"\\]|\\.)*)"',
);

List<File> _stringsFiles() =>
    Directory('lib/ongaku/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('_strings.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

/// The texts of each language of a `*_strings.dart` file, by key.
Map<String, Map<String, String>> _maps(String source) {
  final maps = <String, Map<String, String>>{};
  final start = source.indexOf('_all = ');
  if (start < 0) return maps;
  Map<String, String>? current;
  String? key;
  for (final line in const LineSplitter().convert(source.substring(start))) {
    final language = _language.firstMatch(line);
    if (language != null) {
      current = maps[language.group(1)!] = {};
      key = null;
      continue;
    }
    if (current == null) continue;
    final entry = _entry.firstMatch(line);
    var rest = line;
    if (entry != null) {
      key = entry.group(1);
      rest = entry.group(2)!;
      current[key!] = '';
    }
    if (key == null || line.trimLeft().startsWith('//')) continue;
    for (final match in _literal.allMatches(rest)) {
      current[key] = current[key]! + (match.group(1) ?? match.group(2) ?? '');
    }
  }
  return maps;
}

void main() {
  final files = _stringsFiles();

  test('every strings map has French for each English key', () {
    expect(files.length, greaterThan(40));
    final problems = <String>[];
    var keys = 0;
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      final maps = _maps(file.readAsStringSync());
      final english = maps['en'];
      expect(english, isNotNull, reason: name);
      keys += english!.length;
      final french = maps['fr'] ?? const {};
      for (final key in english.keys) {
        if (!french.containsKey(key)) problems.add('$name: no fr for $key');
      }
      maps.forEach((language, map) {
        for (final key in map.keys) {
          if (!english.containsKey(key)) {
            problems.add('$name: $language has $key, en does not');
          }
        }
      });
    }
    // The parser still reads the maps.
    expect(keys, greaterThan(2000));
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('every text a strings class offers is read in the app', () {
    final sources = {
      for (final file in Directory(
        'lib',
      ).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart')) file.path: file.readAsStringSync(),
    };
    final member = RegExp(
      r'^  (?:String\??|List<String>|Map<String, String>) (?:get )?([a-z]\w*)\b',
      multiLine: true,
    );
    final unused = <String>[];
    var members = 0;
    for (final file in files) {
      final own = sources[file.path]!;
      final head = own.substring(0, own.indexOf('_all = '));
      for (final match in member.allMatches(head)) {
        final name = match.group(1)!;
        members++;
        final dotted = RegExp('\\.$name\\b');
        final elsewhere = sources.entries.any(
          (e) => e.key != file.path && dotted.hasMatch(e.value),
        );
        if (elsewhere) continue;
        // Read by another member of its own class (a plural, a label map).
        final bare = RegExp('(?<![\\w.\'])$name\\b(?![\'(]?:)');
        final inside = bare.allMatches(head).length;
        if (inside > 1) continue;
        unused.add('${file.uri.pathSegments.last}: $name');
      }
    }
    expect(members, greaterThan(1500));
    expect(unused, isEmpty, reason: unused.join('\n'));
  });

  test('the French texts use the app\'s words', () {
    final words = <RegExp, String>{
      RegExp("J[’']aime"): 'Favori',
      RegExp(r'\bmorceaux?\b', caseSensitive: false): 'titres',
      RegExp(r'\bmode doux\b', caseSensitive: false): 'Enchaînement',
      RegExp(r'\bRéglages\b'): 'Paramètres',
      RegExp(r'\b(?:lik|aim)ée?s\b', caseSensitive: false): 'favoris',
      RegExp(r'\.\.\.'): '…',
    };
    final found = <String>[];
    var count = 0;
    for (final file in files) {
      final french = _maps(file.readAsStringSync())['fr'] ?? const {};
      count += french.length;
      french.forEach((key, value) {
        words.forEach((pattern, word) {
          if (pattern.hasMatch(value)) {
            found.add('${file.uri.pathSegments.last} $key: $value ($word)');
          }
        });
      });
    }
    expect(count, greaterThan(2000));
    expect(found, isEmpty, reason: found.join('\n'));
  });

  test('the English and French ARB texts use the ellipsis « … »', () {
    final found = <String>[];
    for (final name in ['app_en.arb', 'app_fr.arb']) {
      final map = jsonDecode(
        File('lib/localization/$name').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(map.length, greaterThan(100));
      map.forEach((key, value) {
        if (value is String && value.contains('...')) {
          found.add('$name $key: $value');
        }
      });
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
