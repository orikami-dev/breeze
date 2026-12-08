import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart';

void main() {
  group('check.json', () {
    test('what the release writes is accepted', () {
      final map = ondeaValidUpdateCheck({
        'version': '2.0.1',
        'url': 'https://github.com/o/r/releases/download/v2.0.1/Ondea.apk',
        'arm64url': 'https://github.com/o/r/releases/download/v2.0.1/a.apk',
        'announcementurl': null,
        'sha256': 'abc',
      });
      expect(map, isNotNull);
      expect(map!['version'], '2.0.1');
      expect(ondeaValidUpdateCheck({'version': 2}), isNotNull);
    });

    test('links that are not https refuse the whole file', () {
      for (final link in [
        'http://github.com/Ondea.apk',
        'file:///sdcard/evil.apk',
        'content://downloads/1',
        'intent://x#Intent;scheme=https;end',
        'javascript:alert(1)',
        'https://user:pass@github.com/Ondea.apk',
        'https:///no-host',
        'https://github.com/a b.apk',
        42,
      ]) {
        for (final key in ['url', 'arm64url', 'announcementurl']) {
          expect(
            ondeaValidUpdateCheck({'version': '2.1', key: link}),
            isNull,
            reason: '$key: $link',
          );
        }
      }
    });

    test('a version that is not dotted numbers is refused', () {
      for (final version in [null, '', '2.0-beta', 'v2', '1..2', [], {}]) {
        expect(
          ondeaValidUpdateCheck({'version': version}),
          isNull,
          reason: '$version',
        );
      }
      expect(ondeaValidUpdateCheck('2.0'), isNull);
      expect(ondeaValidUpdateCheck(['2.0']), isNull);
    });
  });

  group('download', () {
    late Directory dir;
    late File target;
    final url = Uri.parse('https://example.org/Ondea.apk');

    setUp(() {
      dir = Directory.systemTemp.createTempSync('ondea_update_');
      target = File('${dir.path}/ongaku-update.apk');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    MockClient serving(
      Stream<List<int>> body, {
      int status = 200,
      int? length,
    }) => MockClient.streaming(
      (request, _) async =>
          http.StreamedResponse(body, status, contentLength: length),
    );

    test('a complete answer becomes the update file', () async {
      await ondeaDownloadUpdate(
        url,
        target,
        client: serving(Stream.value([1, 2, 3])),
      );
      expect(target.readAsBytesSync(), [1, 2, 3]);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('a plain http link is never fetched', () async {
      var asked = false;
      final client = MockClient((request) async {
        asked = true;
        return http.Response('', 200);
      });
      await expectLater(
        ondeaDownloadUpdate(
          Uri.parse('http://example.org/Ondea.apk'),
          target,
          client: client,
        ),
        throwsArgumentError,
      );
      expect(asked, isFalse);
    });

    test('an error status leaves the checked file alone', () async {
      target.writeAsBytesSync([9, 9]);
      await expectLater(
        ondeaDownloadUpdate(
          url,
          target,
          client: serving(const Stream.empty(), status: 404),
        ),
        throwsA(isA<HttpException>()),
      );
      expect(target.readAsBytesSync(), [9, 9]);
    });

    test('too large, announced or not, is refused', () async {
      await expectLater(
        ondeaDownloadUpdate(
          url,
          target,
          maxBytes: 4,
          client: serving(Stream.value([1]), length: 100),
        ),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(
        ondeaDownloadUpdate(
          url,
          target,
          maxBytes: 4,
          client: serving(
            Stream.fromIterable([
              [1, 2, 3],
              [4, 5, 6],
            ]),
          ),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('a server that stops sending is given up', () async {
      final stalled = StreamController<List<int>>();
      addTearDown(stalled.close);
      stalled.add([1, 2]);
      await expectLater(
        ondeaDownloadUpdate(
          url,
          target,
          idleTimeout: const Duration(milliseconds: 50),
          client: serving(stalled.stream),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });
  });
}
