// Breeze 2.3 « Mises à jour »: check.json (Ongaku's and the new fields,
// hostile files), when the pop-up shows (versions, « Ignorer », « Plus
// tard » with a fixed clock, 12 hours, mobile data), sizes, « Quoi de
// neuf » once, the quiet 404, the resumable download, the flow with a fake
// downloader and the pop-up in French. No network.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/maj/update_check.dart';
import 'package:musify/ongaku/maj/update_download.dart';
import 'package:musify/ongaku/maj/update_flow.dart';
import 'package:musify/ongaku/maj/update_popup.dart';
import 'package:musify/ongaku/maj/update_service.dart';
import 'package:musify/ongaku/maj/update_state.dart';
import 'package:musify/ongaku/maj/whats_new.dart';

const _apk =
    'https://github.com/orikami-dev/breeze/releases/download/v2.4.0/Breeze.apk';
final _sha = 'a' * 64;

BreezeUpdateInfo _info({
  String version = '2.4.0',
  int? size = 17345678,
  Map<String, List<String>> notes = const {
    'fr': ['Nouvelle page Radio', 'Paroles plus rapides'],
    'en': ['New Radio page'],
  },
  bool major = false,
}) => BreezeUpdateInfo(
  version: version,
  url: Uri.parse(_apk),
  sha256: _sha,
  size: size,
  notes: notes,
  major: major,
  date: DateTime(2026, 12, 24),
);

void main() {
  group('check.json', () {
    test('Ongaku\'s file still reads', () {
      final info = parseBreezeUpdateCheck(
        json.encode({
          'version': '2.4',
          'url': _apk,
          'arm64url': _apk,
          'sha256': _sha.toUpperCase(),
          'announcementurl': null,
        }),
      )!;
      expect(info.version, '2.4');
      expect(info.url.toString(), _apk);
      expect(info.sha256, _sha);
      expect(info.size, isNull);
      expect(info.notes, isEmpty);
      expect(info.major, isFalse);
    });

    test('the new fields', () {
      final info = parseBreezeUpdateCheck(
        json.encode({
          'version': '2.4.0',
          'url': _apk,
          'sha256': _sha,
          'size': 17345678,
          'date': '2026-12-24',
          'major': true,
          'notes': {
            'fr': ['- **Radio** : nouvelle page', 'Voir [ici](https://x.y)'],
            'en': 'New *Radio* page\n- Faster `lyrics`',
          },
          'notesurl': 'https://raw.githubusercontent.com/orikami-dev/breeze/main/docs/releases/2.4.0.md',
          'unknown': {'nested': []},
        }),
      )!;
      expect(info.size, 17345678);
      expect(info.date, DateTime(2026, 12, 24));
      expect(info.major, isTrue);
      expect(info.notes['fr'], ['Radio : nouvelle page', 'Voir ici']);
      expect(info.notes['en'], ['Faster lyrics']);
      expect(info.notesFor('de'), info.notes['en']);
      expect(info.notesUrl, isNotNull);
      // Survives being kept in the app's state.
      final again = breezeUpdateInfoFrom(info.toJson())!;
      expect(again.size, info.size);
      expect(again.notes, info.notes);
      expect(again.date, info.date);
    });

    test('hostile files never crash and are refused or trimmed', () {
      for (final body in [
        '',
        'not json',
        '{"version":',
        '[]',
        'null',
        '"2.4"',
        '{"version": "2.4", "url": "https://evil.example/Breeze.apk"}',
        '{"version": "2.4", "url": "http://github.com/Breeze.apk"}',
        '{"version": "2.4", "notesurl": "https://evil.example/n.md"}',
        '{"version": "2.4", "url": "https://github.com:8443/Breeze.apk"}',
        '{"version": "2.4-beta"}',
        '{"version": "${'9' * 40}"}',
        '{"version": "2.4", "x": "${'a' * 70000}"}',
      ]) {
        expect(parseBreezeUpdateCheck(body), isNull, reason: body);
      }
      final info = parseBreezeUpdateCheck(
        json.encode({
          'version': '2.4',
          'size': -5,
          'sha256': 'not-a-sha',
          'date': '2026-13-45',
          'major': 'yes',
          'notes': {
            'fr': [
              1,
              null,
              {'a': 1},
              'x' * 1000,
              'a\u202Eb\u0000c',
              ...List.filled(40, 'ok'),
            ],
            'not a language': ['x'],
            'EN': 42,
          },
        }),
      )!;
      expect(info.size, isNull);
      expect(info.sha256, isNull);
      expect(info.date, isNull);
      expect(info.major, isFalse);
      final fr = info.notes['fr']!;
      expect(fr.length, breezeNotesMaxBullets);
      expect(fr.first.length, breezeNotesMaxChars);
      expect(fr[1], 'a b c');
      expect(info.notes.keys, ['fr']);
      expect(
        parseBreezeUpdateCheck('{"version": "2.4", "size": "17"}')!.size,
        isNull,
      );
    });

    test('the release notes file gives bullets by language', () {
      final notes = breezeNotesFromMarkdown(
        File('docs/releases/$breezeBundledNotesVersion.md').readAsStringSync(),
      );
      expect(notes['fr'], breezeBundledNotes['fr']);
      expect(notes['en'], breezeBundledNotes['en']);
      // A body without language sections reads as English.
      expect(breezeNotesFromMarkdown('# Title\n- One\n* Two\ntext'), {
        'en': ['One', 'Two'],
      });
      expect(breezeNotesFromMarkdown('nothing here'), isEmpty);
    });

    test('the example for 2.3.0 reads once its blanks are filled', () {
      final text = File('docs/releases/check-2.3.0.json')
          .readAsStringSync()
          .replaceAll('__SHA256__', _sha)
          .replaceAll('__SIZE__', '17345678');
      final info = parseBreezeUpdateCheck(text)!;
      expect(info.version, '2.3.0');
      expect(info.sha256, _sha);
      expect(info.size, 17345678);
      expect(info.major, isTrue);
      expect(
        info.notes['fr'],
        breezeNotesFromMarkdown(
          File('docs/releases/2.3.0.md').readAsStringSync(),
        )['fr'],
      );
      expect(
        info.apkFor(breezeAbiArm64)!.url.toString(),
        'https://github.com/orikami-dev/breeze/releases/download/v2.3.0/Breeze.apk',
      );
      // Unfilled, it is refused quietly (not JSON).
      expect(
        parseBreezeUpdateCheck(
          File('docs/releases/check-2.3.0.json').readAsStringSync(),
        ),
        isNull,
      );
    });

    test('versions compare as numbers', () {
      expect(breezeVersionIsNewer('2.3', '2.4.0'), isTrue);
      expect(breezeVersionIsNewer('2.3', '2.3.0'), isFalse);
      expect(breezeVersionIsNewer('2.3', '2.10'), isTrue);
      expect(breezeVersionIsNewer('2.10', '2.9'), isFalse);
      expect(breezeVersionIsNewer('2.3', '2.3.1'), isTrue);
    });

    test('sizes are short', () {
      expect(breezeUpdateSize(17345678, 'fr'), '17 Mo');
      expect(breezeUpdateSize(8400000, 'fr'), '8,4 Mo');
      expect(breezeUpdateSize(8000000, 'en'), '8 MB');
      expect(breezeUpdateSize(1200, 'fr'), '0,1 Mo');
    });
  });

  group('when the pop-up shows', () {
    final now = DateTime(2026, 12, 10, 14);
    BreezeUpdateAction decide(
      BreezeUpdateState state, {
      BreezeUpdateInfo? info,
      bool metered = false,
      bool readyOnDisk = false,
      bool manual = false,
      DateTime? at,
      String current = '2.3',
    }) => breezeUpdateDecision(
      info: info,
      currentVersion: current,
      state: state,
      now: at ?? now,
      metered: metered,
      readyOnDisk: readyOnDisk,
      manual: manual,
    );

    test('only for a newer version', () {
      const none = BreezeUpdateState();
      expect(decide(none, info: _info()), BreezeUpdateAction.offer);
      expect(
        decide(none, info: _info(version: '2.3.0')),
        BreezeUpdateAction.none,
      );
      expect(
        decide(none, info: _info(version: '2.2')),
        BreezeUpdateAction.none,
      );
      expect(decide(none), BreezeUpdateAction.none);
    });

    test('« Ignorer cette version »: a newer one asks again', () {
      const s = BreezeUpdateState(ignoredVersion: '2.4.0');
      expect(decide(s, info: _info()), BreezeUpdateAction.none);
      expect(
        decide(s, info: _info(version: '2.4.1')),
        BreezeUpdateAction.offer,
      );
      // The settings button still shows it.
      expect(decide(s, info: _info(), manual: true), BreezeUpdateAction.offer);
    });

    test('« Plus tard » until its time, with a fixed clock', () {
      final tonight = breezeSnoozeUntil(BreezeLater.tonight, now);
      expect(tonight, DateTime(2026, 12, 10, 20));
      expect(
        breezeSnoozeUntil(BreezeLater.tomorrow, now),
        DateTime(2026, 12, 11, 9),
      );
      expect(
        breezeSnoozeUntil(BreezeLater.nextWeek, now),
        now.add(const Duration(days: 7)),
      );
      expect(breezeSnoozeUntil(null, now), now.add(const Duration(hours: 12)));
      expect(breezeTonightAvailable(now), isTrue);
      expect(breezeTonightAvailable(DateTime(2026, 12, 10, 21)), isFalse);
      // Late at night « Ce soir » would be now: 12 hours instead.
      final late = DateTime(2026, 12, 10, 22);
      expect(
        breezeSnoozeUntil(BreezeLater.tonight, late),
        late.add(const Duration(hours: 12)),
      );

      final s = BreezeUpdateState(
        snoozedVersion: '2.4.0',
        snoozeUntil: tonight,
      );
      expect(decide(s, info: _info()), BreezeUpdateAction.none);
      expect(
        decide(s, info: _info(), at: DateTime(2026, 12, 10, 20, 1)),
        BreezeUpdateAction.offer,
      );
      // Another version is not held back.
      expect(decide(s, info: _info(version: '2.5')), BreezeUpdateAction.offer);
    });

    test('« Attendre le Wi-Fi »', () {
      const s = BreezeUpdateState(waitWifiVersion: '2.4.0');
      expect(
        decide(s, info: _info(), metered: true),
        BreezeUpdateAction.waitForWifi,
      );
      expect(decide(s, info: _info()), BreezeUpdateAction.downloadInBackground);
    });

    test('« Prête à installer » when the file is still there', () {
      const s = BreezeUpdateState(readyVersion: '2.4.0', readySha256: 'x');
      expect(decide(s, readyOnDisk: true), BreezeUpdateAction.offerReady);
      expect(
        decide(s, info: _info(), readyOnDisk: true),
        BreezeUpdateAction.offerReady,
      );
      expect(decide(s), BreezeUpdateAction.none);
      // A newer release than the file: download that one.
      expect(
        decide(s, info: _info(version: '2.5'), readyOnDisk: true),
        BreezeUpdateAction.offer,
      );
      // Already installed.
      expect(
        decide(s, readyOnDisk: true, current: '2.4'),
        BreezeUpdateAction.none,
      );
    });

    test('12 hours between quiet checks; none offline or saving data', () {
      bool may({
        DateTime? last,
        bool on = true,
        bool online = true,
        bool saving = false,
      }) => breezeShouldCheckNow(
        lastCheck: last,
        now: now,
        checksOn: on,
        online: online,
        savingData: saving,
      );
      expect(may(), isTrue);
      expect(may(last: now.subtract(const Duration(hours: 11))), isFalse);
      expect(may(last: now.subtract(const Duration(hours: 12))), isTrue);
      expect(may(last: now.add(const Duration(days: 3))), isTrue);
      expect(may(on: false), isFalse);
      expect(may(online: false), isFalse);
      expect(may(saving: true), isFalse);
    });

    test('the dot: newer and not ignored, or a file ready', () {
      expect(
        breezePendingVersion(
          info: _info(),
          currentVersion: '2.3',
          state: const BreezeUpdateState(),
        ),
        '2.4.0',
      );
      expect(
        breezePendingVersion(
          info: _info(),
          currentVersion: '2.3',
          state: const BreezeUpdateState(ignoredVersion: '2.4.0'),
        ),
        isNull,
      );
      expect(
        breezePendingVersion(
          info: null,
          currentVersion: '2.3',
          state: const BreezeUpdateState(readyVersion: '2.4'),
          readyOnDisk: true,
        ),
        '2.4',
      );
    });

    test('the state survives Hive, garbage gives an empty state', () {
      final s = BreezeUpdateState(
        lastCheck: now,
        lastInfo: _info(),
        ignoredVersion: '2.4',
        snoozedVersion: '2.5',
        snoozeUntil: now,
        waitWifiVersion: '2.6',
        readyVersion: '2.7',
        readySha256: _sha,
        lastRunVersion: '2.3',
      );
      final back = BreezeUpdateState.fromJson(
        json.decode(json.encode(s.toJson())),
      );
      expect(back.toJson(), s.toJson());
      expect(BreezeUpdateState.fromJson('x').toJson(), isEmpty);
      expect(
        BreezeUpdateState.fromJson({'lastCheck': 'x', 'ignored': 4}).toJson(),
        isEmpty,
      );
    });
  });

  group('« Quoi de neuf »', () {
    test('once after an update, never on a fresh install', () {
      expect(
        breezeShouldShowWhatsNew(
          lastRunVersion: null,
          currentVersion: '2.4',
          hasNotes: true,
        ),
        isFalse,
      );
      expect(
        breezeShouldShowWhatsNew(
          lastRunVersion: '2.3',
          currentVersion: '2.4',
          hasNotes: true,
        ),
        isTrue,
      );
      // Next start: the version ran already.
      expect(
        breezeShouldShowWhatsNew(
          lastRunVersion: '2.4',
          currentVersion: '2.4',
          hasNotes: true,
        ),
        isFalse,
      );
      expect(
        breezeShouldShowWhatsNew(
          lastRunVersion: '2.3',
          currentVersion: '2.4',
          hasNotes: false,
        ),
        isFalse,
      );
    });

    test('a start remembers the version; the sheet comes once', () {
      // Fresh install of 2.4: nothing.
      var start = breezeStateAtStart(
        const BreezeUpdateState(),
        currentVersion: '2.4',
        notesVersion: '2.4.0',
      );
      expect(start.whatsNew, isFalse);
      expect(start.state.lastRunVersion, '2.4');
      // Next start of the same version: nothing.
      start = breezeStateAtStart(
        start.state,
        currentVersion: '2.4',
        notesVersion: '2.4.0',
      );
      expect(start.whatsNew, isFalse);
      // 2.4 → 2.5 with the 2.5 file downloaded: the sheet once, the file
      // dropped.
      start = breezeStateAtStart(
        start.state.copyWith(readyVersion: '2.5', readySha256: 'x'),
        currentVersion: '2.5',
        notesVersion: '2.5',
      );
      expect(start.whatsNew, isTrue);
      expect(start.dropFile, isTrue);
      expect(start.state.readyVersion, isNull);
      start = breezeStateAtStart(
        start.state,
        currentVersion: '2.5',
        notesVersion: '2.5',
      );
      expect(start.whatsNew, isFalse);
    });

    testWidgets('the sheet in French', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('fr'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: SingleChildScrollView(child: BreezeWhatsNew(version: '2.3')),
          ),
        ),
      );
      expect(find.text('Quoi de neuf dans la 2.3'), findsOneWidget);
      expect(find.text(breezeBundledNotes['fr']!.last), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    test('the bundled notes are this version\'s, in both languages', () {
      expect(breezeBundledNotes['fr'], isNotEmpty);
      expect(
        breezeBundledNotes['en']!.length,
        breezeBundledNotes['fr']!.length,
      );
      expect(breezeBundledNotesFor('de'), breezeBundledNotes['en']);
    });
  });

  group('network', () {
    test('a private repository (404) is one quiet request', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response('Not Found', 404);
      });
      final result = await breezeFetchUpdate(client);
      expect(result.status, BreezeCheckStatus.unavailable);
      expect(result.info, isNull);
      expect(calls, 1);
    });

    test('a broken answer is a failure, never a crash', () async {
      for (final response in [
        http.Response('<html>', 200),
        http.Response('{}', 500),
        http.Response('x' * 70000, 200),
      ]) {
        final result = await breezeFetchUpdate(
          MockClient((_) async => response),
        );
        expect(result.status, BreezeCheckStatus.failed);
      }
      final thrown = await breezeFetchUpdate(
        MockClient((_) async => throw const SocketException('offline')),
      );
      expect(thrown.status, BreezeCheckStatus.failed);
    });

    test('check.json found', () async {
      final result = await breezeFetchUpdate(
        MockClient(
          (_) async => http.Response(
            json.encode({'version': '2.4.0', 'url': _apk}),
            200,
          ),
        ),
      );
      expect(result.status, BreezeCheckStatus.found);
      expect(result.info!.version, '2.4.0');
    });

    test('the size from HEAD, the notes from the GitHub release', () async {
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response(
            '',
            200,
            headers: {'content-length': '17345678'},
          );
        }
        expect(request.url.host, 'api.github.com');
        expect(request.url.path, endsWith('/releases/tags/v2.4.0'));
        return http.Response(
          json.encode({
            'body': '## Français\n- Radio\n\n## English\n- Radio page',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      expect(await breezeFetchUpdateSize(client, Uri.parse(_apk)), 17345678);
      expect(
        await breezeFetchUpdateSize(
          client,
          Uri.parse('https://evil.example/a.apk'),
        ),
        isNull,
      );
      final notes = await breezeFetchUpdateNotes(client, _info(notes: {}));
      expect(notes, {
        'fr': ['Radio'],
        'en': ['Radio page'],
      });
      expect(
        await breezeFetchUpdateNotes(
          MockClient((_) async => http.Response('nope', 404)),
          _info(notes: {}),
        ),
        isEmpty,
      );
    });
  });

  group('download', () {
    late Directory dir;
    late File target;
    final url = Uri.parse(_apk);

    setUp(() {
      dir = Directory.systemTemp.createTempSync('breeze_update_');
      target = File('${dir.path}/ongaku-update.apk');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('continues a broken download with a Range request', () async {
      File('${target.path}.part').writeAsBytesSync([1, 2, 3]);
      String? range;
      final client = MockClient.streaming((request, _) async {
        range = request.headers['Range'];
        return http.StreamedResponse(
          Stream.value([4, 5]),
          206,
          headers: {'content-range': 'bytes 3-4/5'},
        );
      });
      final progress = <int>[];
      await breezeDownloadUpdate(
        url,
        target,
        client: client,
        expectedSize: 5,
        onProgress: (received, total) => progress.add(received),
      );
      expect(range, 'bytes=3-');
      expect(target.readAsBytesSync(), [1, 2, 3, 4, 5]);
      expect(progress.last, 5);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('a server that ignores Range starts again', () async {
      File('${target.path}.part').writeAsBytesSync([9, 9]);
      final client = MockClient.streaming(
        (request, _) async =>
            http.StreamedResponse(Stream.value([1, 2, 3]), 200),
      );
      await breezeDownloadUpdate(url, target, client: client);
      expect(target.readAsBytesSync(), [1, 2, 3]);
    });

    test('cancel keeps what came, for the next try', () async {
      final body = StreamController<List<int>>();
      addTearDown(body.close);
      final cancel = BreezeCancelToken();
      final client = MockClient.streaming(
        (request, _) async => http.StreamedResponse(body.stream, 200),
      );
      final future = breezeDownloadUpdate(
        url,
        target,
        client: client,
        cancel: cancel,
      );
      body.add([1, 2]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      cancel.cancel();
      await expectLater(future, throwsA(isA<BreezeDownloadCancelled>()));
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.part').readAsBytesSync(), [1, 2]);
    });

    test('the wrong size, another host or plain http is refused', () async {
      final client = MockClient.streaming(
        (request, _) async => http.StreamedResponse(Stream.value([1]), 200),
      );
      await expectLater(
        breezeDownloadUpdate(url, target, client: client, expectedSize: 4),
        throwsA(isA<FileSystemException>()),
      );
      expect(target.existsSync(), isFalse);
      for (final link in [
        'https://evil.example/Breeze.apk',
        'http://github.com/Breeze.apk',
      ]) {
        await expectLater(
          breezeDownloadUpdate(Uri.parse(link), target, client: client),
          throwsArgumentError,
        );
      }
    });
  });

  group('flow', () {
    test('download, verify, ready; a failure can be retried', () async {
      final fake = _FakeDownloader();
      final dir = Directory.systemTemp.createTempSync('breeze_flow_');
      addTearDown(() => dir.deleteSync(recursive: true));
      String? readyVersion;
      final flow = BreezeUpdateFlow(
        info: _info(),
        downloader: fake,
        updateFile: () async => File('${dir.path}/u.apk'),
        verify: (file, sha) async => sha == _sha ? null : 'bad sha',
        apk: _info().apkFor(breezeAbiArm64),
        onReady: (version, sha) => readyVersion = version,
      );
      final phases = <BreezeFlowPhase>[];
      flow.addListener(() => phases.add(flow.value.phase));

      fake.fail = true;
      await flow.start();
      expect(flow.value.phase, BreezeFlowPhase.failed);

      fake.fail = false;
      await flow.start();
      expect(flow.value.phase, BreezeFlowPhase.ready);
      expect(readyVersion, '2.4.0');
      expect(
        phases,
        containsAllInOrder([
          BreezeFlowPhase.downloading,
          BreezeFlowPhase.failed,
          BreezeFlowPhase.downloading,
          BreezeFlowPhase.verifying,
          BreezeFlowPhase.ready,
        ]),
      );
      expect(fake.calls, 2);
    });

    test('a part of another version is not continued', () async {
      final dir = Directory.systemTemp.createTempSync('breeze_flow_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/u.apk');
      File('${file.path}.part').writeAsBytesSync([7, 7]);
      File('${file.path}.version').writeAsStringSync('2.3.9');
      final fake = _FakeDownloader()..hold = Completer<void>();
      final flow = BreezeUpdateFlow(
        info: _info(),
        downloader: fake,
        updateFile: () async => file,
        verify: (file, sha) async => null,
        apk: _info().apkFor(null),
      );
      final done = flow.start();
      await Future<void>.delayed(Duration.zero);
      expect(File('${file.path}.part').existsSync(), isFalse);
      expect(File('${file.path}.version').readAsStringSync(), '2.4.0');
      fake.hold!.complete();
      await done;
      expect(flow.value.phase, BreezeFlowPhase.ready);
    });

    test('a file that fails the checks is refused and deleted', () async {
      final dir = Directory.systemTemp.createTempSync('breeze_flow_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/u.apk');
      final flow = BreezeUpdateFlow(
        info: _info(),
        downloader: _FakeDownloader(),
        updateFile: () async => file,
        verify: (file, sha) async => 'not signed with the same key',
        apk: _info().apkFor(null),
      );
      await flow.start();
      expect(flow.value.phase, BreezeFlowPhase.refused);
      expect(file.existsSync(), isFalse);
    });
  });

  group('pop-up', () {
    Widget app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      // Captures only: the app's font (the layout is what they show; the
      // colours are Material's defaults, not Breeze's glass).
      theme: _shots ? ThemeData(fontFamily: 'Inter') : null,
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

    Future<Future<BreezePopupResult?> Function()> open(
      WidgetTester tester, {
      required BreezeUpdateFlow flow,
      bool metered = false,
      BreezeUpdateInfo? info,
      List<String>? notes,
      Size size = const Size(800, 600),
    }) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      BreezePopupResult? result;
      var closed = false;
      final i = info ?? _info();
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<BreezePopupResult>(
                    context: context,
                    builder: (_) => BreezeUpdatePopup(
                      info: i,
                      currentVersion: '2.3',
                      flow: flow,
                      notes: notes ?? i.notesFor('fr'),
                      isMetered: () => metered,
                      now: () => DateTime(2026, 12, 10, 14),
                      onInstall: (context) async {},
                      onOpenNotes: () {},
                    ),
                  );
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      return () async => closed ? result : null;
    }

    BreezeUpdateFlow flow(
      _FakeDownloader fake,
      Directory dir, {
      BreezeUpdateInfo? of,
    }) {
      final info = of ?? _info();
      return BreezeUpdateFlow(
        info: info,
        downloader: fake,
        updateFile: () async => File('${dir.path}/u.apk'),
        verify: (file, sha) async => null,
        apk: info.apkFor(null),
      );
    }

    testWidgets('says what is new, the size, and offers « Plus tard »', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('breeze_pop_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await open(
        tester,
        flow: flow(_FakeDownloader(), dir),
        info: _info(major: true),
      );
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Breeze 2.4.0 est disponible'), findsOneWidget);
      expect(
        find.text('2.3 → 2.4.0  ·  17 Mo  ·  Publiée le 24 déc. 2026'),
        findsOneWidget,
      );
      expect(find.text('⭐ Grande mise à jour'), findsOneWidget);
      expect(find.text('Nouveautés'), findsOneWidget);
      expect(find.text('Nouvelle page Radio'), findsOneWidget);
      expect(find.text('Mettre à jour'), findsOneWidget);

      await tester.tap(find.text('Plus tard'));
      await tester.pumpAndSettle();
      expect(find.text('Ce soir'), findsOneWidget);
      expect(find.text('Dans une semaine'), findsOneWidget);
      expect(find.text('Ignorer cette version'), findsOneWidget);
      await tester.tap(find.text('Demain'));
      await tester.pumpAndSettle();
      final r = await result();
      expect(r!.choice, BreezePopupChoice.later);
      expect(r.later, BreezeLater.tomorrow);
    });

    testWidgets('no notes: a link instead', (tester) async {
      final dir = Directory.systemTemp.createTempSync('breeze_pop_');
      addTearDown(() => dir.deleteSync(recursive: true));
      await open(
        tester,
        flow: flow(_FakeDownloader(), dir, of: _info(size: null)),
        info: _info(size: null),
        notes: const [],
        // The folded cover screen.
        size: const Size(300, 560),
      );
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Voir les nouveautés'), findsOneWidget);
      expect(find.textContaining('Mo'), findsNothing);
    });

    testWidgets('the size shown is this phone\'s file; cover screen, large '
        'text', (tester) async {
      final dir = Directory.systemTemp.createTempSync('breeze_pop_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // check.json's size is the arm64 file's; this copy takes the 32-bit one.
      final info = BreezeUpdateInfo(
        version: '2.4.0',
        url: Uri.parse(_apk),
        sha256: _sha,
        size: 17345678,
        apks: {
          breezeAbiArm32: BreezeApk(
            url: Uri.parse(_apk.replaceAll('.apk', '-armeabi-v7a.apk')),
            sha256: 'b' * 64,
            size: 14200000,
          ),
        },
        notes: const {
          'fr': ['Nouvelle page Radio', 'Paroles plus rapides'],
        },
        date: DateTime(2026, 12, 24),
      );
      final flow = BreezeUpdateFlow(
        info: info,
        downloader: _FakeDownloader(),
        updateFile: () async => File('${dir.path}/u.apk'),
        verify: (file, sha) async => null,
        apk: info.apkFor(breezeAbiArm32),
      );
      await _loadFonts(tester);
      for (final scale in [1.0, 1.3, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(
          tester,
          flow: flow,
          info: info,
          metered: true,
          size: const Size(300, 560),
        );
        await tester.pump();
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.textContaining(RegExp(r'14\sMo')), findsOneWidget);
        expect(find.textContaining(RegExp(r'17\sMo')), findsNothing);
        expect(tester.takeException(), isNull, reason: 'text scale $scale');
        await _capture(tester, 'update-popup-v7a-cover-x$scale');
        await tester.tap(find.text('Mettre à jour'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(RegExp(r'utilise 14\sMo de données mobiles')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: 'text scale $scale');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('on mobile data it asks first; « Attendre le Wi-Fi »', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('breeze_pop_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final fake = _FakeDownloader();
      final result = await open(tester, flow: flow(fake, dir), metered: true);
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mettre à jour'));
      await tester.pumpAndSettle();
      expect(
        find.text('Le téléchargement utilise 17 Mo de données mobiles.'),
        findsOneWidget,
      );
      expect(find.text('Télécharger quand même'), findsOneWidget);
      await tester.tap(find.text('Attendre le Wi-Fi'));
      await tester.pumpAndSettle();
      expect((await result())!.choice, BreezePopupChoice.waitWifi);
      expect(fake.calls, 0);
    });

    testWidgets('downloads with a progress bar, then « Installer »', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('breeze_pop_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final fake = _FakeDownloader()..hold = Completer<void>();
      final f = flow(fake, dir);
      await open(tester, flow: f);
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mettre à jour'));
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('breeze-update-progress')),
        findsOneWidget,
      );
      expect(find.text('8,7 Mo sur 17 Mo'), findsOneWidget);
      expect(find.text('Annuler'), findsOneWidget);
      await tester.runAsync(() async {
        fake.hold!.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(f.value.phase, BreezeFlowPhase.ready);
      expect(find.text('Prête à installer'), findsOneWidget);
      expect(find.text('Installer'), findsOneWidget);
    });
  });
}

class _FakeDownloader extends BreezeUpdateDownloader {
  bool fail = false;
  int calls = 0;
  Completer<void>? hold;

  @override
  Future<void> download(
    Uri url,
    File target, {
    BreezeProgress? onProgress,
    BreezeCancelToken? cancel,
    int? expectedSize,
  }) async {
    calls++;
    onProgress?.call(8672839, expectedSize);
    if (hold != null) await hold!.future;
    if (fail) throw const SocketException('offline');
    target.writeAsBytesSync([1, 2, 3]);
    onProgress?.call(expectedSize ?? 3, expectedSize);
  }
}

// Breeze 3.1: captures for Orikami, only with
//   --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=<folder>
const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/breeze-update-shots',
);
bool _fontsLoaded = false;

Future<void> _loadFonts(WidgetTester tester) async {
  if (!_shots || _fontsLoaded) return;
  _fontsLoaded = true;
  await tester.runAsync(() async {
    final manifest = jsonDecode(
      await rootBundle.loadString('FontManifest.json'),
    );
    for (final font in manifest as List) {
      final loader = FontLoader(font['family'] as String);
      for (final asset in font['fonts'] as List) {
        loader.addFont(rootBundle.load(asset['asset'] as String));
      }
      await loader.load();
    }
  });
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_shots) return;
  await tester.runAsync(() async {
    // The whole screen: the pop-up is above the page, in the overlay.
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(view.paintBounds);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_shotsDir).create(recursive: true);
    await File('$_shotsDir/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
}
