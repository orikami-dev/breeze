// Breeze 2.3: the app is called Breeze everywhere the user reads it. The old
// names (Ondéa, Ongaku, Lumora, Musify) stay only where they are meant:
// the old app the library is imported from, the credits to Musify, and
// Musify's hidden Crowdin row. Scans every strings map of lib/ongaku/l10n,
// the French and English ARB files and the Android string resources (the
// home screen widgets and the Quick Settings tile showed « Ondéa »).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _oldName = RegExp('ond[ée]a|lumora|ongaku|musify', caseSensitive: false);

/// Keys whose text names an old app on purpose, by file.
const _allowed = <String, Set<String>>{
  // « Importer depuis l'ancienne app »: Ongaku, and its .ondea backups.
  'appid_strings.dart': {
    'entryBody',
    'ongakuSteps',
    'chooseFileBody',
    'ongakuWelcomeTitle',
    'ongakuWelcomeBody',
  },
  'bibliotheque_strings.dart': {
    'ongakuSection',
    'ongakuSteps',
    'ongakuOpen',
    'ongakuEntry',
    'ongakuEntryBody',
    'ongakuWelcomeTitle',
    'ongakuWelcomeBody',
    'ongakuNotOpened',
  },
  // The credits: Breeze is a fork of Musify.
  'ongaku_strings.dart': {'aboutOriginalRole', 'aboutFork', 'basedOnMusify'},
  // Musify's Crowdin row (hidden).
  'app_en.arb': {'translate', 'translateDescription'},
  'app_fr.arb': {'translate', 'translateDescription'},
};

final _literal = RegExp(
  r"'((?:[^'\\]|\\.)*)'"
  '|'
  r'"((?:[^"\\]|\\.)*)"',
);
final _entry = RegExp(r"^\s*'(\w+)':");

/// The values of the strings maps of a `*_strings.dart` file, with the key
/// each belongs to (a value may go on over several lines).
List<(String, String)> _values(String source) {
  final values = <(String, String)>[];
  var inMaps = false;
  String? key;
  for (final line in const LineSplitter().convert(source)) {
    if (line.contains('_all = ')) inMaps = true;
    if (!inMaps) continue;
    final trimmed = line.trim();
    if (trimmed.startsWith('//')) continue;
    final entry = _entry.firstMatch(line);
    var rest = line;
    if (entry != null) {
      key = entry.group(1);
      rest = line.substring(entry.end);
    }
    for (final match in _literal.allMatches(rest)) {
      // `$ongakuAuthor` is a constant's name, not text.
      final value = (match.group(1) ?? match.group(2) ?? '').replaceAll(
        RegExp(r'\$\{[^}]*\}|\$\w+'),
        '',
      );
      if (key != null) values.add((key, value));
    }
  }
  return values;
}

void main() {
  test('the strings maps of lib/ongaku/l10n name the app Breeze', () {
    final found = <String>[];
    final files = Directory('lib/ongaku/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('_strings.dart'))
        .toList();
    expect(files.length, greaterThan(20));
    var count = 0;
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      for (final (key, value) in _values(file.readAsStringSync())) {
        count++;
        if (!_oldName.hasMatch(value)) continue;
        if (_allowed[name]?.contains(key) ?? false) continue;
        found.add('$name $key: $value');
      }
    }
    // The scan reads the maps (thousands of values).
    expect(count, greaterThan(2000));
    expect(found, isEmpty);
  });

  test('the French and English ARB files name the app Breeze', () {
    final found = <String>[];
    for (final name in ['app_en.arb', 'app_fr.arb']) {
      final map = jsonDecode(
        File('lib/localization/$name').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(map.length, greaterThan(100));
      map.forEach((key, value) {
        if (key.startsWith('@') || value is! String) return;
        if (!_oldName.hasMatch(value)) return;
        if (_allowed[name]?.contains(key) ?? false) return;
        found.add('$name $key: $value');
      });
    }
    expect(found, isEmpty);
  });

  test('the Android strings (widgets, tile, app name) say Breeze', () {
    final files = [
      for (final root in ['android/app/src/main/res', 'packages'])
        ...Directory(root)
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) =>
                  f.path.endsWith('.xml') &&
                  f.path.contains('${Platform.pathSeparator}values') &&
                  !f.path.contains('${Platform.pathSeparator}build'),
            ),
    ];
    expect(files, isNotEmpty);
    final text = RegExp(r'<string[^>]*>([^<]*)</string>');
    final found = <String>[];
    for (final file in files) {
      for (final match in text.allMatches(file.readAsStringSync())) {
        if (_oldName.hasMatch(match.group(1)!)) {
          found.add('${file.path}: ${match.group(1)}');
        }
      }
    }
    expect(found, isEmpty);
  });
}
