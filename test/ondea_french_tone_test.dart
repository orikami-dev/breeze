// The app speaks to the listener with « vous » in French: Ondéa's own
// texts (recap, recommendations, Home, transfer...) must not switch to
// « tu ».

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('French Breeze texts say « vous », never « tu »', () {
    // Tu, toi, ton, ta, tes, te and t' as whole words (not in « Arrête »,
    // « demi-ton » or « Fête »).
    final informal = RegExp(
      r"(?<![\p{L}\p{N}\-’'\\])(tu|toi|ton|ta|tes|te)(?![\p{L}\p{N}\-])"
      r"|(?<![\p{L}\p{N}])t(’|\\')\p{L}",
      caseSensitive: false,
      unicode: true,
    );
    final found = <String>[];
    for (final file in Directory('lib/ongaku/l10n').listSync()) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      final start = source.indexOf("'fr': {");
      if (start < 0) continue;
      final end = source.indexOf('\n    },', start);
      final french = source.substring(start, end < 0 ? null : end);
      for (final line in french.split('\n')) {
        // Only the texts, not the keys. Breeze 3.0.3: the texts in double
        // quotes too (those with an apostrophe were not read).
        for (final text in RegExp(
          r"'((?:[^'\\]|\\.)*)'"
          '|'
          r'"((?:[^"\\]|\\.)*)"',
        ).allMatches(line)) {
          final value = text.group(1) ?? text.group(2)!;
          if (line.trimLeft().startsWith("'$value':")) continue;
          if (informal.hasMatch(value)) found.add('${file.path}: $value');
        }
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
