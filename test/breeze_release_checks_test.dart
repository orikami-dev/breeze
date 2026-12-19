/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

// Breeze 3.1: scripts/release_checks.sh, the part that needs no APK: the
// dependency advisory check (OSV). No network: the answers are saved files
// in test/release_checks/, in the shape OSV documents for /v1/querybatch
// (one result per query, in order; `vulns` only where there are some).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _dir = 'test/release_checks';

Future<ProcessResult> _run(
  List<String> arguments, {
  Map<String, String> environment = const {},
}) => Process.run(
  'bash',
  ['scripts/release_checks.sh', '--osv-only', ...arguments],
  environment: environment,
  stdoutEncoding: utf8,
  stderrEncoding: utf8,
);

void main() {
  final canRun =
      !Platform.isWindows && File('scripts/release_checks.sh').existsSync();

  test('the lock file is read: hosted packages only, with their versions, and '
      'a clean answer passes', () async {
    final result = await _run([
      '--lock',
      '$_dir/pubspec.lock',
      '--osv-answer',
      '$_dir/osv_clean.json',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    // archive, http and xml: not the Flutter SDK, not the local package.
    expect(
      result.stdout,
      contains('PASS  advisories: 3 packages, none with a known advisory'),
    );
  }, skip: !canRun);

  test('an advisory fails the run and names the package, its version and the '
      'advisory', () async {
    final result = await _run([
      '--lock',
      '$_dir/pubspec.lock',
      '--osv-answer',
      '$_dir/osv_advisory.json',
    ]);
    expect(result.exitCode, 1);
    final line = (result.stdout as String)
        .split('\n')
        .firstWhere((l) => l.startsWith('FAIL  advisories'));
    expect(line, contains('archive 3.6.1: GHSA-r285-q736-9v95'));
    expect(line, contains('http 0.13.0: GHSA-4rgh-jx4f-qfcq, PUB-A-2020-1'));
    expect(line, isNot(contains('xml')));
    expect(result.stdout, contains('FAILED'));
  }, skip: !canRun);

  test('OSV_ALLOW accepts advisories on purpose, one by one', () async {
    final some = await _run(
      [
        '--lock',
        '$_dir/pubspec.lock',
        '--osv-answer',
        '$_dir/osv_advisory.json',
      ],
      environment: {'OSV_ALLOW': 'GHSA-r285-q736-9v95, PUB-A-2020-1'},
    );
    expect(some.exitCode, 1);
    expect(some.stdout, contains('http 0.13.0: GHSA-4rgh-jx4f-qfcq'));
    expect(some.stdout, isNot(contains('archive 3.6.1')));

    final all = await _run(
      [
        '--lock',
        '$_dir/pubspec.lock',
        '--osv-answer',
        '$_dir/osv_advisory.json',
      ],
      environment: {
        'OSV_ALLOW': 'GHSA-r285-q736-9v95,PUB-A-2020-1,GHSA-4rgh-jx4f-qfcq',
      },
    );
    expect(all.exitCode, 0, reason: '${all.stdout}');
    expect(all.stdout, contains('(3 accepted with OSV_ALLOW)'));
  }, skip: !canRun);

  test('no network: « non vérifié (hors ligne) », and the run does not '
      'fail', () async {
    // Nothing listens there: refused at once, nothing leaves the machine.
    final result = await _run(
      ['--lock', '$_dir/pubspec.lock'],
      environment: {
        'OSV_URL': 'http://127.0.0.1:9/v1/querybatch',
        'NO_PROXY': '127.0.0.1',
        'no_proxy': '127.0.0.1',
      },
    );
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(
      result.stdout,
      contains('SKIP  advisories: non vérifié (hors ligne): 3 packages'),
    );
  }, skip: !canRun);

  test('an answer that is not OSV\'s (a captive portal, a cut download) is '
      'not a verdict', () async {
    final dir = await Directory.systemTemp.createTemp('breeze_osv_');
    addTearDown(() => dir.delete(recursive: true));
    for (final text in [
      '<html>Sign in</html>',
      '{"results":[{}]}',
      '{"results":"none"}',
      '',
    ]) {
      final file = File('${dir.path}/answer.json')..writeAsStringSync(text);
      final result = await _run([
        '--lock',
        '$_dir/pubspec.lock',
        '--osv-answer',
        file.path,
      ]);
      expect(result.exitCode, 0, reason: text);
      expect(result.stdout, contains('SKIP  advisories: non vérifié'));
      expect(result.stdout, isNot(contains('PASS  advisories')));
    }
  }, skip: !canRun);

  test('the real pubspec.lock gives one query per hosted package', () async {
    final hosted = RegExp(
      r'^    source: hosted$',
      multiLine: true,
    ).allMatches(File('pubspec.lock').readAsStringSync()).length;
    final dir = await Directory.systemTemp.createTemp('breeze_osv_');
    addTearDown(() => dir.delete(recursive: true));
    final answer = File('${dir.path}/answer.json')
      ..writeAsStringSync(
        json.encode({'results': List.filled(hosted, <String, Object>{})}),
      );
    final result = await _run(['--osv-answer', answer.path]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('PASS  advisories: $hosted packages'));
    expect(hosted, greaterThan(100));
  }, skip: !canRun);
}
