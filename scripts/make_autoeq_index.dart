// Breeze 2.5 « Égaliseur automatique »: builds the bundled list of
// headphone models (assets/casque/autoeq_index.txt.gz) from AutoEq's
// recommended results (MIT, github.com/jaakkopasanen/AutoEq).
//
//   curl -o /tmp/autoeq-results.md \
//     https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/README.md
//   dart run scripts/make_autoeq_index.dart /tmp/autoeq-results.md
import 'dart:convert';
import 'dart:io';

import 'package:musify/ongaku/casque/autoeq_index.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: make_autoeq_index.dart <results README.md> [out]');
    exit(64);
  }
  final entries = parseAutoEqMarkdown(File(args[0]).readAsStringSync());
  if (entries.length < 1000) {
    stderr.writeln('only ${entries.length} models: not AutoEq\'s list?');
    exit(1);
  }
  final text = encodeAutoEqIndex(entries);
  final out = File(
    args.length > 1 ? args[1] : 'assets/casque/autoeq_index.txt.gz',
  );
  out.writeAsBytesSync(GZipCodec(level: 9).encode(utf8.encode(text)));
  stdout.writeln(
    '${entries.length} models, ${text.length} characters, '
    '${out.lengthSync()} bytes in ${out.path}',
  );
}
