/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/services/data_manager.dart';

/// Lyrics translation (Orikami, 2026-12-08): a button in the lyrics, shown
/// when the lyrics seem to be in another language than the app's. Online
/// only: the lines (and nothing else) go to Google Translate's public
/// endpoint; the result is kept with the song, so a song is translated
/// once.

const _cacheCategory = 'cache';
final _memory = <String, LyricsTranslation>{};

/// The lines in the app's language, one per line of the lyrics (empty for
/// the pauses), and the language the lyrics were found to be in.
class LyricsTranslation {
  const LyricsTranslation(this.lines, this.source);

  final List<String> lines;
  final String source;
}

// Small words that give a Latin-script language away.
const _stopwords = {
  'fr': {
    'le',
    'la',
    'les',
    'de',
    'des',
    'du',
    'et',
    'je',
    'tu',
    'il',
    'elle',
    'nous',
    'vous',
    'que',
    'qui',
    'pas',
    'est',
    'un',
    'une',
    'pour',
    'dans',
    'mon',
    'ma',
    'mes',
    'ton',
    'ta',
    'tes',
    'sur',
    'avec',
    'moi',
    'toi',
    'ce',
    'ça',
    'au',
    'en',
    'ne',
    'on',
    'mais',
    'plus',
    "c'est",
    "j'ai",
  },
  'en': {
    'the',
    'and',
    'you',
    'i',
    'to',
    'a',
    'of',
    'in',
    'my',
    'me',
    'is',
    'it',
    'that',
    'on',
    'your',
    'for',
    'we',
    'be',
    'all',
    'with',
    'what',
    "i'm",
    'just',
    'so',
    'love',
    'know',
    'like',
    'this',
    'when',
    'but',
  },
  'es': {
    'el',
    'la',
    'los',
    'las',
    'de',
    'y',
    'que',
    'en',
    'un',
    'una',
    'yo',
    'tu',
    'te',
    'me',
    'mi',
    'por',
    'con',
    'no',
    'es',
    'para',
    'como',
    'lo',
    'se',
    'su',
    'más',
    'pero',
    'quiero',
  },
  'de': {
    'der',
    'die',
    'das',
    'und',
    'ich',
    'du',
    'nicht',
    'ist',
    'ein',
    'eine',
    'mit',
    'mich',
    'dich',
    'wir',
    'sie',
    'es',
    'zu',
    'auf',
    'den',
    'dem',
  },
  'it': {
    'il',
    'lo',
    'la',
    'gli',
    'le',
    'di',
    'e',
    'che',
    'non',
    'un',
    'una',
    'io',
    'tu',
    'mi',
    'ti',
    'per',
    'con',
    'sono',
    'è',
    'ma',
    'come',
  },
  'pt': {
    'o',
    'a',
    'os',
    'as',
    'de',
    'e',
    'que',
    'não',
    'um',
    'uma',
    'eu',
    'você',
    'me',
    'meu',
    'minha',
    'por',
    'com',
    'para',
    'é',
    'mas',
    'do',
  },
};

// App languages not written in Latin letters.
const _otherScripts = {
  'ar',
  'bg',
  'el',
  'fa',
  'he',
  'hi',
  'ja',
  'ka',
  'ko',
  'mk',
  'ru',
  'sr',
  'th',
  'uk',
  'zh',
  'bn',
  'ta',
  'te',
  'ml',
  'ur',
};

final _latinLetter = RegExp('[A-Za-zÀ-ɏ]');
final _letter = RegExp(r'[\p{L}]', unicode: true);
final _word = RegExp(r"[\p{L}']+", unicode: true);

/// Whether [lines] look written in another language than [target] (a
/// language code such as `fr`): another script, or Latin words that are
/// not [target]'s small words. Unsure gives true: the translation then
/// says if they were already in [target].
bool lyricsLookForeign(List<String> lines, String target) {
  final text = lines.join('\n');
  final letters = _letter.allMatches(text).length;
  if (letters < 12) return false;
  final latin = _latinLetter.allMatches(text).length;
  final latinShare = latin / letters;
  final latinTarget = !_otherScripts.contains(target);
  if (latinShare < 0.7) return latinTarget;
  if (!latinTarget || !_stopwords.containsKey(target)) return true;
  final words = _word
      .allMatches(text.toLowerCase())
      .map((m) => m.group(0)!)
      .toList();
  if (words.isEmpty) return false;
  double share(String code) =>
      words.where(_stopwords[code]!.contains).length / words.length;
  final own = share(target);
  final best = _stopwords.keys
      .where((c) => c != target)
      .map(share)
      .fold<double>(0, (a, b) => a > b ? a : b);
  return own < 0.12 || best > own * 1.3;
}

/// A translation found earlier for [songId], without waiting.
LyricsTranslation? lyricsTranslationInMemory(String songId, String target) =>
    _memory['$songId|$target'];

/// The lyrics [lines] in [target], kept for [songId]; null when it cannot
/// be had (offline, refused).
Future<LyricsTranslation?> translateLyrics(
  String songId,
  List<String> lines,
  String target,
) async {
  final key = '$songId|$target';
  final known = _memory[key];
  if (known != null) return known;
  final storeKey = 'ondeaLyricsTr_${target}_$songId';
  try {
    final stored = await getData(_cacheCategory, storeKey);
    if (stored is Map) {
      final saved = (stored['lines'] as List?)?.cast<String>();
      if (saved != null && saved.length == lines.length) {
        return _memory[key] = LyricsTranslation(
          saved,
          stored['source']?.toString() ?? '',
        );
      }
    }
  } on Object catch (_) {}

  // Only the lines with words, in pieces small enough for one request.
  final indexes = [
    for (var i = 0; i < lines.length; i++)
      if (lines[i].trim().isNotEmpty) i,
  ];
  final out = List<String>.filled(lines.length, '');
  var source = '';
  try {
    for (final chunk in chunkLines([for (final i in indexes) lines[i]])) {
      final result = await _translate(chunk.lines, target);
      if (result == null) return null;
      if (source.isEmpty) source = result.source;
      for (var j = 0; j < chunk.lines.length; j++) {
        out[indexes[chunk.start + j]] = j < result.lines.length
            ? result.lines[j]
            : '';
      }
    }
  } on Object catch (e) {
    logger.log('Breeze lyrics: translation failed (${e.runtimeType})');
    return null;
  }
  final translation = LyricsTranslation(out, source);
  _memory[key] = translation;
  unawaited(
    addOrUpdateData(_cacheCategory, storeKey, {'lines': out, 'source': source}),
  );
  return translation;
}

/// [lines] cut into requests of at most [maxChars] characters.
@visibleForTesting
List<({int start, List<String> lines})> chunkLines(
  List<String> lines, {
  int maxChars = 1500,
}) {
  final chunks = <({int start, List<String> lines})>[];
  var start = 0;
  var current = <String>[];
  var size = 0;
  for (var i = 0; i < lines.length; i++) {
    final length = lines[i].length + 1;
    if (current.isNotEmpty && size + length > maxChars) {
      chunks.add((start: start, lines: current));
      start = i;
      current = [];
      size = 0;
    }
    current.add(lines[i]);
    size += length;
  }
  if (current.isNotEmpty) chunks.add((start: start, lines: current));
  return chunks;
}

Future<({List<String> lines, String source})?> _translate(
  List<String> lines,
  String target,
) async {
  final response = await http
      .post(
        Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': target,
          'dt': 't',
        }),
        headers: const {
          'Content-Type': 'application/x-www-form-urlencoded;charset=utf-8',
        },
        body: {'q': lines.join('\n')},
      )
      .timeout(const Duration(seconds: 12));
  if (response.statusCode != 200) {
    logger.log('Breeze lyrics: translation answered ${response.statusCode}');
    return null;
  }
  return parseTranslation(utf8.decode(response.bodyBytes), lines.length);
}

/// Reads the endpoint's answer: the translated pieces, joined then cut at
/// the line breaks kept from the request, and the language found.
@visibleForTesting
({List<String> lines, String source})? parseTranslation(
  String body,
  int expected,
) {
  final json = jsonDecode(body);
  if (json is! List || json.isEmpty || json.first is! List) return null;
  final text = StringBuffer();
  for (final piece in json.first as List) {
    if (piece is List && piece.isNotEmpty && piece.first is String) {
      text.write(piece.first as String);
    }
  }
  var lines = text.toString().split('\n').map((l) => l.trim()).toList();
  if (lines.length > expected) {
    lines = [...lines.take(expected - 1), lines.skip(expected - 1).join(' ')];
  }
  final source = json.length > 2 && json[2] is String ? json[2] as String : '';
  return (lines: lines, source: source);
}
