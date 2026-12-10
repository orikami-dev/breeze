/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Égaliseur automatique »: fetches one model's correction
/// from the AutoEq project (github.com/jaakkopasanen/AutoEq, MIT) over
/// HTTPS, once; the result is kept with the device and works offline.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/casque/autoeq_curve.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';

/// The only host asked.
const autoEqHost = 'raw.githubusercontent.com';
const _results = ['jaakkopasanen', 'AutoEq', 'master', 'results'];

/// The files of a model, in the order they are tried: fixed bands (the
/// calibrated sound's own ten centres), then the parametric filters, then
/// the graphic curve.
const autoEqFiles = ['FixedBandEQ', 'ParametricEQ', 'GraphicEQ'];

class AutoEqException implements Exception {
  const AutoEqException(this.message, {this.notFound = false});

  final String message;

  /// The model has no file there any more (renamed or removed upstream).
  final bool notFound;

  @override
  String toString() => 'AutoEqException: $message';
}

/// `https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/
/// <source>/<rig>/<model>/<model> <file>.txt`, every part escaped.
Uri autoEqFileUri(AutoEqEntry entry, String file) => Uri(
  scheme: 'https',
  host: autoEqHost,
  pathSegments: [
    ..._results,
    ...entry.folder.split('/'),
    entry.name,
    '${entry.name} $file.txt',
  ],
);

/// AutoEq's list of recommended results.
final Uri autoEqListUri = Uri(
  scheme: 'https',
  host: autoEqHost,
  pathSegments: [..._results, 'README.md'],
);

class AutoEqClient {
  AutoEqClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
    this.listTimeout = const Duration(seconds: 30),
    this.maxFileBytes = 32 * 1024,
    this.maxListBytes = 2 * 1024 * 1024,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;
  final Duration listTimeout;

  /// A result file is a few hundred bytes (a graphic curve: 1.5 kB).
  final int maxFileBytes;

  /// The list is about 500 kB.
  final int maxListBytes;

  Future<String> _get(Uri uri, Duration limit, int maxBytes) async {
    if (!uri.isScheme('https') || uri.host != autoEqHost) {
      throw const AutoEqException('wrong address');
    }
    final http.StreamedResponse response;
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['User-Agent'] = 'Breeze'
      ..headers['Accept'] = 'text/plain';
    final bytes = <int>[];
    try {
      response = await _client.send(request).timeout(limit);
      if (response.statusCode == 404) {
        throw const AutoEqException('not found', notFound: true);
      }
      if (response.statusCode != 200) {
        throw AutoEqException('status ${response.statusCode}');
      }
      final announced = response.contentLength;
      if (announced != null && announced > maxBytes) {
        throw const AutoEqException('answer too large');
      }
      // Read as it comes, so an answer that lies about its size stops at
      // the cap.
      await for (final chunk in response.stream.timeout(limit)) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw const AutoEqException('answer too large');
        }
      }
    } on AutoEqException {
      rethrow;
    } on TimeoutException {
      throw const AutoEqException('timeout');
    } catch (e) {
      throw AutoEqException('network: ${e.runtimeType}');
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// The correction of [entry]: its first file that exists and reads.
  /// Throws [AutoEqException] (with `notFound` when no file exists).
  Future<AutoEqCurve> fetchCurve(AutoEqEntry entry) async {
    if (!autoEqSafeSegment(entry.name) ||
        entry.folder.split('/').length != 2 ||
        !entry.folder.split('/').every(autoEqSafeSegment)) {
      throw const AutoEqException('wrong model');
    }
    var missing = 0;
    AutoEqException? last;
    for (final file in autoEqFiles) {
      try {
        final text = await _get(
          autoEqFileUri(entry, file),
          timeout,
          maxFileBytes,
        );
        final curve = file == 'GraphicEQ'
            ? parseAutoEqGraphic(text)
            : parseAutoEqFilters(text);
        if (curve != null && !curve.isEmpty) return curve;
        last = const AutoEqException('unreadable file');
      } on AutoEqException catch (e) {
        if (!e.notFound) rethrow;
        missing++;
        last = e;
      }
    }
    if (missing == autoEqFiles.length) {
      throw const AutoEqException('not found', notFound: true);
    }
    throw last ?? const AutoEqException('unreadable file');
  }

  /// AutoEq's current list of models. Throws [AutoEqException] when it
  /// cannot be read or is not the list (fewer than [minModels]).
  Future<List<AutoEqEntry>> fetchList({int minModels = 1000}) async {
    final text = await _get(autoEqListUri, listTimeout, maxListBytes);
    final entries = parseAutoEqMarkdown(text);
    if (entries.length < minModels) {
      throw const AutoEqException('not the list');
    }
    return entries;
  }

  void close() => _client.close();
}
