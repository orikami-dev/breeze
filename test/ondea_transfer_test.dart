import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/import/track_matcher.dart' show MatchResult;
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_entry.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_page.dart';
import 'package:musify/ongaku/transfert/transfer_queue.dart';
import 'package:musify/ongaku/transfert/transfer_readers.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/transfert/transfer_store.dart';

const _spotifyA = 'https://open.spotify.com/playlist/AAAAAAAAAAAAAAAAAAAAAA';
const _spotifyB = 'https://open.spotify.com/playlist/BBBBBBBBBBBBBBBBBBBBBB';
const _deezer = 'https://www.deezer.com/fr/playlist/908622995';

List<ImportedTrack> _tracks(String prefix, int n) => [
  for (var i = 0; i < n; i++) ImportedTrack('$prefix$i', 'Artist'),
];

Map<String, dynamic> _song(ImportedTrack track) => {
  'ytid': 'yt-${track.title}',
  'title': track.title,
  'artist': track.artist,
};

/// Reads playlists from a map; a link can be held until released.
class FakeReader implements TransferReader {
  final sources = <String, TransferSource>{};
  final shortLinks = <String, String>{};
  final failures = <String, ImportError>{};
  final holds = <String, Completer<void>>{};
  final reads = <String>[];

  void add(String url, String name, List<ImportedTrack> tracks) {
    final link = parsePlaylistUrl(url)!;
    sources[link.key] = TransferSource(link: link, name: name, tracks: tracks);
  }

  Completer<void> hold(String url) =>
      holds[parsePlaylistUrl(url)!.key] = Completer<void>();

  @override
  Future<PlaylistLink> resolve(PlaylistLink link) async {
    if (!link.short) return link;
    final target = shortLinks[link.url];
    if (target == null) {
      throw const PlaylistImportException(ImportError.invalidLink);
    }
    return parsePlaylistUrl(target)!;
  }

  @override
  Future<TransferSource> read(PlaylistLink link) async {
    reads.add(link.key);
    await holds[link.key]?.future;
    final error = failures.remove(link.key);
    if (error != null) throw PlaylistImportException(error);
    final source = sources[link.key];
    if (source == null)
      throw const PlaylistImportException(ImportError.notFound);
    return source;
  }
}

/// Finds every song whose title does not start with "?"; can rate-limit
/// after a number of calls.
class FakeMatcher {
  int calls = 0;
  int? rateLimitAfter;
  final batches = <int>[];

  Future<MatchResult> call(
    List<ImportedTrack> tracks, {
    required void Function(int done, int total) onProgress,
  }) async {
    calls++;
    batches.add(tracks.length);
    if (rateLimitAfter != null && calls > rateLimitAfter!) {
      return MatchResult(const [], tracks, rateLimited: true);
    }
    onProgress(tracks.length ~/ 2, tracks.length);
    onProgress(tracks.length, tracks.length);
    return MatchResult(
      [
        for (final t in tracks)
          if (!t.title.startsWith('?')) _song(t),
      ],
      [
        for (final t in tracks)
          if (t.title.startsWith('?')) t,
      ],
      rateLimited: false,
    );
  }
}

class FakeLibrary implements TransferLibrary {
  final playlists = <String, List<Map<String, dynamic>>>{};
  final names = <String, String>{};
  final images = <String, String?>{};

  @override
  String create(String name, String? image, List<Map<String, dynamic>> songs) {
    final id = 'p${playlists.length + 1}';
    playlists[id] = [...songs];
    names[id] = name;
    images[id] = image;
    return id;
  }

  @override
  int addSongs(String playlistId, List<Map<String, dynamic>> songs) {
    final list = playlists[playlistId]!;
    var added = 0;
    for (final song in songs) {
      if (list.any((s) => s['ytid'] == song['ytid'])) continue;
      list.add(song);
      added++;
    }
    return added;
  }

  @override
  bool exists(String playlistId) => playlists.containsKey(playlistId);
}

/// Lets microtasks run and animations (300 ms) end; never waits for an
/// endless progress indicator.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  late FakeReader reader;
  late FakeMatcher matcher;
  late FakeLibrary library;
  late MemoryTransferStore store;
  late TransferQueue queue;

  setUp(() {
    reader = FakeReader();
    matcher = FakeMatcher();
    library = FakeLibrary();
    store = MemoryTransferStore();
    queue = TransferQueue(
      reader: reader,
      matcher: matcher.call,
      library: library,
      store: store,
      fallbackName: (link) => '${link.service.label} Playlist',
      chunkSize: 4,
    );
  });

  PlaylistLink link(String url) => parsePlaylistUrl(url)!;

  group('queue', () {
    test('several shares are imported one after the other', () async {
      reader
        ..add(_spotifyA, 'Road Trip', _tracks('a', 10))
        ..add(_deezer, 'Focus', [
          ..._tracks('d', 3),
          const ImportedTrack('?x', 'y'),
        ]);
      final release = reader.hold(_spotifyA);

      expect(queue.submit(link(_spotifyA)), SubmitResult.added);
      expect(queue.submit(link(_deezer)), SubmitResult.added);
      await Future<void>.delayed(Duration.zero);
      // The second waits for the first.
      expect(queue.jobs.map((j) => j.stage), [
        TransferStage.reading,
        TransferStage.waiting,
      ]);
      expect(reader.reads, [link(_spotifyA).key]);

      release.complete();
      await queue.idle;

      expect(queue.jobs.map((j) => j.stage), [
        TransferStage.done,
        TransferStage.done,
      ]);
      final road = queue.jobs.first;
      expect((road.found, road.total, road.name), (10, 10, 'Road Trip'));
      // Ten songs, four at a time.
      expect(matcher.batches.take(3), [4, 4, 2]);
      final focus = queue.jobs.last;
      expect((focus.found, focus.total), (3, 4));
      expect(focus.missing.single.title, '?x');
      expect(library.names.values, ['Road Trip', 'Focus']);
      expect(store.record(link(_deezer).key)?.playlistId, focus.playlistId);
    });

    test('a cover that is not an https address is left out', () async {
      final spotify = link(_spotifyA);
      final deezer = link(_deezer);
      reader.sources[spotify.key] = TransferSource(
        link: spotify,
        name: 'Local',
        image: 'file:///data/data/dev.orikami.breeze/files/secret.png',
        tracks: _tracks('a', 2),
      );
      reader.sources[deezer.key] = TransferSource(
        link: deezer,
        name: 'Web',
        image: 'https://e-cdns-images.dzcdn.net/images/cover/1/500x500.jpg',
        tracks: _tracks('d', 2),
      );
      queue
        ..submit(spotify)
        ..submit(deezer);
      await queue.idle;
      expect(library.images.values, [
        null,
        'https://e-cdns-images.dzcdn.net/images/cover/1/500x500.jpg',
      ]);
      expect(queue.jobs.first.image, isNull);
    });

    test('the found count moves while the songs are looked up', () async {
      reader.add(_spotifyA, 'Long', _tracks('a', 10));
      final seen = <(int, int)>[];
      queue
        ..addListener(() {
          final job = queue.jobs.single;
          if (job.stage == TransferStage.matching) {
            seen.add((job.found, job.searched));
          }
        })
        ..submit(link(_spotifyA));
      await queue.idle;
      expect(seen.map((s) => s.$1).toSet(), containsAll([0, 4, 8, 10]));
      expect(seen.map((s) => s.$2), contains(2));
      expect(seen.last, (10, 10));
      expect(queue.jobs.single.progress, isNull);
    });

    test('the same playlist shared twice is imported once', () async {
      reader.add(_spotifyA, 'Mix', _tracks('a', 3));
      final release = reader.hold(_spotifyA);
      expect(queue.submit(link('$_spotifyA?si=one')), SubmitResult.added);
      expect(
        queue.submit(
          recognizePlaylistLink('Écoute ça : $_spotifyA?si=two&utm_source=x')!,
        ),
        SubmitResult.alreadyQueued,
      );
      expect(
        queue.submit(link('spotify:playlist:AAAAAAAAAAAAAAAAAAAAAA')),
        SubmitResult.alreadyQueued,
      );
      expect(queue.jobs, hasLength(1));
      release.complete();
      await queue.idle;
      expect(library.playlists, hasLength(1));
      expect(reader.reads, hasLength(1));
    });

    test('a playlist imported before is offered as an update', () async {
      reader.add(_spotifyA, 'Mix', _tracks('a', 3));
      queue.submit(link(_spotifyA));
      await queue.idle;
      expect(library.playlists['p1'], hasLength(3));

      // Two more songs at the source since.
      reader.add(_spotifyA, 'Mix (new name)', _tracks('a', 5));
      expect(queue.submit(link(_spotifyA)), SubmitResult.alreadyImported);
      final job = queue.jobs.single;
      expect(job.stage, TransferStage.known);
      expect(job.name, 'Mix');
      // Shared once more while the question is asked: still one card.
      expect(queue.submit(link(_spotifyA)), SubmitResult.alreadyQueued);

      queue.confirmUpdate(job);
      await queue.idle;
      expect(job.stage, TransferStage.done);
      expect(job.added, 2);
      expect(library.playlists, hasLength(1));
      expect(library.playlists['p1'], hasLength(5));
      // The library keeps the name it had.
      expect(library.names['p1'], 'Mix');
    });

    test(
      '"Ignorer" drops the question; a quiet share changes nothing',
      () async {
        reader.add(_spotifyA, 'Mix', _tracks('a', 2));
        queue.submit(link(_spotifyA));
        await queue.idle;
        queue.clearFinished();

        queue
          ..submit(link(_spotifyA))
          ..cancel(queue.jobs.single);
        expect(queue.jobs, isEmpty);

        expect(
          queue.submit(link(_spotifyA), quietIfKnown: true),
          SubmitResult.alreadyImported,
        );
        expect(queue.jobs, isEmpty);
        expect(reader.reads, hasLength(1));
      },
    );

    test('a playlist deleted from the library is imported again', () async {
      reader.add(_spotifyA, 'Mix', _tracks('a', 2));
      queue.submit(link(_spotifyA));
      await queue.idle;
      library.playlists.clear();
      expect(queue.knows(link(_spotifyA)), isFalse);
      expect(queue.submit(link(_spotifyA)), SubmitResult.added);
      await queue.idle;
      expect(library.playlists, hasLength(1));
    });

    test('short links: followed, then checked for duplicates', () async {
      reader
        ..add(_spotifyA, 'Mix', _tracks('a', 2))
        ..add(_spotifyB, 'Other', _tracks('b', 2))
        ..shortLinks['https://spotify.link/firstShare'] = _spotifyA
        ..shortLinks['https://spotify.link/secondShare'] = '$_spotifyA?si=z'
        ..shortLinks['https://spotify.link/third'] = _spotifyB;
      final release = reader.hold(_spotifyA);

      queue.submit(link('https://spotify.link/firstShare'));
      await Future<void>.delayed(Duration.zero);
      // Another share link to the same playlist: dropped once followed.
      expect(
        queue.submit(link('https://spotify.link/secondShare')),
        SubmitResult.added,
      );
      release.complete();
      await queue.idle;
      expect(queue.jobs, hasLength(1));
      expect(queue.jobs.single.link.key, link(_spotifyA).key);
      expect(library.playlists, hasLength(1));

      // A share link to a playlist imported before: the update question.
      queue.submit(link('https://spotify.link/secondShare'));
      await queue.idle;
      expect(queue.jobs.single.stage, TransferStage.known);
      expect(library.playlists, hasLength(1));

      // A share link that leads nowhere.
      queue.submit(link('https://spotify.link/broken'));
      await queue.idle;
      expect(queue.jobs.last.stage, TransferStage.failed);
      expect(queue.jobs.last.error, ImportError.invalidLink);
    });

    test(
      'YouTube rate limit: what was found is kept, the rest is missing',
      () async {
        reader.add(_spotifyA, 'Big', _tracks('a', 10));
        matcher.rateLimitAfter = 1;
        queue.submit(link(_spotifyA));
        await queue.idle;
        final job = queue.jobs.single;
        expect(job.stage, TransferStage.done);
        expect(job.rateLimited, isTrue);
        expect(job.found, 4);
        expect(job.missing, hasLength(6));
        expect(matcher.calls, 2);
        expect(library.playlists['p1'], hasLength(4));
      },
    );

    test('failures, retry, cancel', () async {
      reader
        ..add(_spotifyA, 'Mix', _tracks('a', 2))
        ..failures[link(_spotifyA).key] = ImportError.network;
      queue.submit(link(_spotifyA));
      await queue.idle;
      final job = queue.jobs.single;
      expect(job.stage, TransferStage.failed);
      expect(job.error, ImportError.network);
      expect(library.playlists, isEmpty);

      queue.retry(job);
      await queue.idle;
      expect(job.stage, TransferStage.done);

      // Nothing found at all: no empty playlist.
      reader.add(_deezer, 'Ghosts', [const ImportedTrack('?a', 'b')]);
      queue.submit(link(_deezer));
      await queue.idle;
      expect(queue.jobs.last.stage, TransferStage.failed);
      expect(queue.jobs.last.error, ImportError.privateOrEmpty);
      expect(library.playlists, hasLength(1));

      // Cancelled while reading: nothing saved.
      reader.add(_spotifyB, 'Later', _tracks('b', 2));
      final release = reader.hold(_spotifyB);
      queue.submit(link(_spotifyB));
      await Future<void>.delayed(Duration.zero);
      queue.cancel(queue.jobs.last);
      release.complete();
      await queue.idle;
      expect(queue.jobs.last.stage, TransferStage.cancelled);
      expect(library.playlists, hasLength(1));
    });

    test('a YouTube playlist needs no lookup', () async {
      final yt = link(
        'https://music.youtube.com/playlist?list=PLabcdefghijkl123',
      );
      reader.sources[yt.key] = TransferSource(
        link: yt,
        name: 'From YT',
        songs: [_song(const ImportedTrack('x', 'y'))],
      );
      queue.submit(yt);
      await queue.idle;
      expect(queue.jobs.single.stage, TransferStage.done);
      expect((queue.jobs.single.found, queue.jobs.single.total), (1, 1));
      expect(matcher.calls, 0);
    });

    test('a playlist without a name gets the service name', () async {
      final l = link(_deezer);
      reader.sources[l.key] = TransferSource(link: l, tracks: _tracks('d', 1));
      queue.submit(l);
      await queue.idle;
      expect(library.names['p1'], 'Deezer Playlist');
    });
  });

  group('app detection', () {
    const channel = MethodChannel('ondea/transfer');
    final calls = <MethodCall>[];

    void fakeChannel(Future<Object?> Function(MethodCall call) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) {
            calls.add(call);
            return handler(call);
          });
    }

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls.clear();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('lists the installed apps in the catalogue order', () async {
      fakeChannel(
        (call) async => call.method == 'installed'
            ? ['com.qobuz.music', 'com.spotify.music', 'com.example.other']
            : null,
      );
      final detector = MusicAppDetector(supportedOverride: true);
      final apps = await detector.installed();
      expect(apps.map((a) => a.service), [
        MusicService.spotify,
        MusicService.qobuz,
      ]);
      final asked = (calls.single.arguments as Map)['packages'] as List;
      expect(asked, [for (final app in musicApps) app.packageName]);
      expect(asked, hasLength(8));
    });

    test('opens an app by its package', () async {
      fakeChannel((call) async => call.method == 'open');
      final detector = MusicAppDetector(supportedOverride: true);
      expect(await detector.open(musicApps.first), isTrue);
      expect(calls.single.arguments, {'package': 'com.spotify.music'});
    });

    test('no app on errors, without the plugin, or off Android', () async {
      fakeChannel((call) async => throw PlatformException(code: 'x'));
      expect(
        await MusicAppDetector(supportedOverride: true).installed(),
        isEmpty,
      );
      expect(
        await MusicAppDetector(supportedOverride: true).open(musicApps[1]),
        isFalse,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      expect(
        await MusicAppDetector(supportedOverride: true).installed(),
        isEmpty,
      );

      calls.clear();
      fakeChannel((call) async => ['com.spotify.music']);
      expect(
        await MusicAppDetector(supportedOverride: false).installed(),
        isEmpty,
      );
      expect(calls, isEmpty);
    });
  });

  group('shares and clipboard', () {
    late String? clipboard;
    late OndeaTransfer transfer;

    setUp(() {
      clipboard = null;
      transfer = OndeaTransfer(
        store: store,
        detector: MusicAppDetector(supportedOverride: false),
        queue: (_) => queue,
        readClipboard: () async => clipboard,
      );
      reader.add(_spotifyA, 'Mix', _tracks('a', 2));
    });

    test(
      'a shared playlist starts an import; other texts are left alone',
      () async {
        expect(
          transfer.handleSharedText('Écoute : $_spotifyA?si=abc'),
          SubmitResult.added,
        );
        expect(
          transfer.handleSharedText('https://youtu.be/dQw4w9WgXcQ'),
          isNull,
        );
        expect(transfer.handleSharedText('bonjour'), isNull);
        await queue.idle;
        expect(queue.jobs.single.stage, TransferStage.done);
        // Given again when the app is reopened from the recent apps.
        expect(
          transfer.handleSharedText(_spotifyA, initial: true),
          SubmitResult.alreadyImported,
        );
        expect(queue.jobs, hasLength(1));
      },
    );

    test('a YouTube song from a playlist asks first', () {
      const shared =
          'https://youtube.com/watch?v=dQw4w9WgXcQ&list=PLabcdefghijkl123&si=q';
      expect(transfer.handleSharedText(shared), isNull);
      expect(queue.jobs, isEmpty);
      expect(transfer.offer.value?.id, 'PLabcdefghijkl123');
      transfer.submit(transfer.offer.value!);
      expect(transfer.offer.value, isNull);
      expect(queue.jobs, hasLength(1));
    });

    test('copied playlists start by themselves, each once', () async {
      reader
        ..add(_deezer, 'Focus', _tracks('d', 2))
        ..add(_spotifyB, 'Later', _tracks('b', 1));
      clipboard =
          'https://deezer.com/playlist/908622995?utm_source=x\n$_spotifyA\n'
          'https://youtube.com/watch?v=dQw4w9WgXcQ&list=PLabcdefghijkl123';
      expect(await transfer.importCopied(), isTrue);
      await queue.idle;
      expect(queue.jobs.map((j) => j.name), ['Focus', 'Mix']);
      expect(queue.jobs.first.origin, TransferOrigin.clipboard);

      // Still in the clipboard: nothing starts again, even when the
      // playlist was deleted from the library since.
      expect(await transfer.importCopied(), isFalse);
      library.playlists.clear();
      expect(await transfer.importCopied(), isFalse);
      expect(queue.jobs, hasLength(2));

      // Pasted by hand, then cancelled: it does not come back by itself.
      reader.hold(_spotifyB);
      clipboard = _spotifyB;
      transfer.submit(link(_spotifyB));
      queue.cancel(queue.jobs.last);
      expect(await transfer.importCopied(), isFalse);

      clipboard = 'just some text';
      expect(await transfer.importCopied(), isFalse);
      clipboard = null;
      expect(await transfer.importCopied(), isFalse);
    });

    test('an unreadable clipboard imports nothing', () async {
      final broken = OndeaTransfer(
        store: store,
        detector: MusicAppDetector(supportedOverride: false),
        queue: (_) => queue,
        readClipboard: () async => throw PlatformException(code: 'x'),
      );
      expect(await broken.importCopied(), isFalse);
      expect(await broken.copiedText(), isNull);
    });

    test('a file is imported in line, no service asked', () async {
      final file = ImportedPlaylist('Rock', _tracks('f', 3));
      transfer
        ..submit(link(_spotifyA))
        ..submitFile(file);
      expect(queue.jobs.last.name, 'Rock');
      expect(queue.jobs.last.stage, TransferStage.waiting);
      await queue.idle;
      expect(reader.reads, [link(_spotifyA).key]);
      expect(queue.jobs.last.stage, TransferStage.done);
      expect((queue.jobs.last.found, queue.jobs.last.total), (3, 3));
      expect(library.names.values, ['Mix', 'Rock']);

      // The same file again is a playlist already there; another list of
      // the same name is not.
      expect(transfer.submitFile(file), SubmitResult.alreadyImported);
      expect(
        transfer.submitFile(ImportedPlaylist('Rock', _tracks('g', 1))),
        SubmitResult.added,
      );
      await queue.idle;
      expect(library.playlists, hasLength(3));
    });

    test('a file whose songs are not found can be tried again', () async {
      transfer.submitFile(
        const ImportedPlaylist('Ghosts', [ImportedTrack('?a', 'b')]),
      );
      await queue.idle;
      final job = queue.jobs.single;
      expect(job.error, ImportError.privateOrEmpty);
      queue.retry(job);
      await queue.idle;
      expect(matcher.calls, 2);
      expect(reader.reads, isEmpty);
    });
  });

  group('widgets', () {
    const channel = MethodChannel('ondea/transfer');
    final opened = <String>[];
    String? clipboard;

    OndeaTransfer makeTransfer() => OndeaTransfer(
      store: store,
      detector: MusicAppDetector(supportedOverride: true),
      queue: (_) => queue,
      readClipboard: () async => clipboard,
    );

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      opened.clear();
      clipboard = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'installed') {
              return ['com.spotify.music', 'deezer.android.app'];
            }
            opened.add((call.arguments as Map)['package'] as String);
            return true;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<void> open(
      WidgetTester tester,
      OndeaTransfer transfer, {
      bool importCopied = true,
      Future<ImportedPlaylist?> Function()? pickFile,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OndeaTransferPage(
            transfer: transfer,
            importCopied: importCopied,
            pickFile: pickFile ?? () async => null,
          ),
        ),
      );
      await _settle(tester);
    }

    testWidgets('page: the apps, the link field, the paste button', (
      tester,
    ) async {
      await open(tester, makeTransfer());
      expect(find.text('Import a Playlist'), findsOneWidget);
      expect(find.text('Deezer'), findsOneWidget);
      expect(find.text('Text or CSV file'), findsOneWidget);
      expect(find.textContaining('then Share > Breeze'), findsOneWidget);

      await tester.tap(find.text('Spotify'));
      await _settle(tester);
      expect(opened, ['com.spotify.music']);

      // Nothing copied yet.
      final paste = find.widgetWithText(FilledButton, 'Paste');
      await tester.tap(paste);
      await _settle(tester);
      expect(find.text('No playlist link copied.'), findsOneWidget);

      // One tap: the import starts.
      reader.add(_spotifyA, 'Mix', _tracks('a', 2));
      final release = reader.hold(_spotifyA);
      clipboard = '$_spotifyA?si=1';
      await tester.tap(paste);
      await tester.pump();
      await tester.pump();
      expect(find.text('No playlist link copied.'), findsNothing);
      expect(queue.jobs, hasLength(1));
      expect(find.text('Reading the playlist…'), findsOneWidget);
      release.complete();
      await _settle(tester);
      expect(find.text('Done · 2 of 2 songs'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('page: a link pasted into the field starts at once', (
      tester,
    ) async {
      reader
        ..add(_spotifyA, 'Mix', _tracks('a', 2))
        ..add(_deezer, 'Focus', _tracks('d', 2));
      await open(tester, makeTransfer());
      final field = find.byType(TextField);

      // Typed, or not a playlist: the button says « Import » and answers.
      await tester.enterText(field, 'deezer.com');
      await tester.pump();
      expect(find.widgetWithText(FilledButton, 'Paste'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await _settle(tester);
      expect(find.text('Unsupported playlist or album link.'), findsOneWidget);
      expect(queue.jobs, isEmpty);

      // Two links on two lines: two imports, the field is empty again.
      await tester.enterText(field, '$_spotifyA\n$_deezer');
      await _settle(tester);
      expect(queue.jobs.map((j) => j.name), ['Mix', 'Focus']);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(find.text('Unsupported playlist or album link.'), findsNothing);
    });

    testWidgets('page: a link just copied starts as it opens and on return', (
      tester,
    ) async {
      reader
        ..add(_deezer, 'Focus', _tracks('d', 2))
        ..add(_spotifyA, 'Mix', _tracks('a', 2));
      clipboard = 'Écoute ça sur Deezer $_deezer';
      await open(tester, makeTransfer());
      expect(queue.jobs.single.origin, TransferOrigin.clipboard);
      expect(find.text('Done · 2 of 2 songs'), findsOneWidget);

      // Off to Spotify, a playlist copied, and back.
      clipboard = _spotifyA;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _settle(tester);
      expect(queue.jobs.map((j) => j.name), ['Focus', 'Mix']);
    });

    testWidgets('page: opened to look at the imports, nothing starts', (
      tester,
    ) async {
      clipboard = _deezer;
      await open(tester, makeTransfer(), importCopied: false);
      expect(queue.jobs, isEmpty);
    });

    testWidgets('page: a file, and one without songs', (tester) async {
      ImportedPlaylist? file;
      await open(
        tester,
        makeTransfer(),
        pickFile: () async =>
            file ?? (throw const PlaylistImportException(ImportError.badFile)),
      );
      final row = find.text('Text or CSV file');
      await tester.tap(row);
      await _settle(tester);
      expect(
        find.text('No song list in this file (text or CSV).'),
        findsOneWidget,
      );
      expect(queue.jobs, isEmpty);
      await tester.pump(const Duration(seconds: 10));

      file = ImportedPlaylist('Rock', _tracks('f', 3));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await _settle(tester);
      expect(find.text('Rock'), findsOneWidget);
      expect(find.text('Done · 3 of 3 songs'), findsOneWidget);
    });

    testWidgets('card above the app while importing, hidden on the assistant', (
      tester,
    ) async {
      final transfer = makeTransfer();
      reader.add(_spotifyA, 'Road Trip', _tracks('a', 2));
      final release = reader.hold(_spotifyA);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              OndeaTransferHost(transfer: transfer, child: child!),
          home: const Scaffold(body: Text('Home')),
        ),
      );
      expect(find.text('Playlist import'), findsNothing);

      transfer.handleSharedText(_spotifyA);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Playlist import'), findsOneWidget);
      expect(find.text('Reading the playlist…'), findsOneWidget);

      // Folds into a line after a few seconds.
      await tester.pump(const Duration(seconds: 7));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 import in progress'), findsOneWidget);

      release.complete();
      await _settle(tester);
      expect(find.text('1 playlist imported'), findsOneWidget);

      transfer.assistantOpen.value = 1;
      await _settle(tester);
      expect(find.text('1 playlist imported'), findsNothing);
    });

    testWidgets('library card: shown when an app is found, can be hidden', (
      tester,
    ) async {
      final transfer = makeTransfer();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OndeaTransferCard(transfer: transfer)),
        ),
      );
      await _settle(tester);
      expect(
        find.text('Import your Spotify and Deezer playlists'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Hide'));
      await _settle(tester);
      expect(find.textContaining('Import your'), findsNothing);
      expect(store.cardHidden, isTrue);
    });

    testWidgets('library card: nothing once a playlist was transferred', (
      tester,
    ) async {
      await store.saveRecord(
        TransferRecord(
          key: 'spotify:playlist:x',
          playlistId: 'p1',
          name: 'Mix',
          service: MusicService.spotify,
          at: DateTime(2026),
        ),
      );
      final transfer = makeTransfer();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OndeaTransferCard(transfer: transfer)),
        ),
      );
      await _settle(tester);
      expect(find.textContaining('Import your'), findsNothing);
    });
  });

  group('Hive store', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('ondea_transfer');
      Hive.init(root.path);
      await Future.wait([
        Hive.openBox('user'),
        Hive.openBox('userNoBackup'),
        Hive.openBox('settings'),
      ]);
    });

    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    test('records, offered links and the hidden card survive', () async {
      final hive = HiveTransferStore();
      await Hive.box('user').put('likedSongs', ['kept']);
      await hive.saveRecord(
        TransferRecord(
          key: 'deezer:playlist:1',
          playlistId: 'p1',
          name: 'Focus',
          service: MusicService.deezer,
          at: DateTime(2026, 12, 2),
          found: 9,
          total: 10,
        ),
      );
      // A damaged entry is skipped, not fatal.
      final raw = Map.of(
        Hive.box('user').get(HiveTransferStore.importsKey) as Map,
      )..['bad'] = 'x';
      await Hive.box('user').put(HiveTransferStore.importsKey, raw);
      final record = hive.record('deezer:playlist:1')!;
      expect(
        (record.playlistId, record.name, record.found),
        ('p1', 'Focus', 9),
      );
      expect(record.service, MusicService.deezer);
      expect(hive.records, hasLength(1));
      expect(Hive.box('user').get('likedSongs'), ['kept']);

      for (var i = 0; i < 60; i++) {
        await hive.markOffered('k$i');
      }
      expect(hive.wasOffered('k59'), isTrue);
      expect(hive.wasOffered('k0'), isFalse);
      expect(
        (Hive.box(
          'userNoBackup',
        ).get(HiveTransferStore.offeredKey) as List).length,
        50,
      );

      expect(hive.cardHidden, isFalse);
      await hive.hideCard();
      expect(HiveTransferStore().cardHidden, isTrue);
    });
  });

  group('layouts', () {
    const channel = MethodChannel('ondea/transfer');

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => [for (final app in musicApps) app.packageName],
          );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    for (final (name, size, scale) in [
      ('small phone, large text', const Size(320, 568), 2.0),
      ('phone', const Size(393, 852), 1.0),
      ('open foldable', const Size(840, 900), 1.3),
      ('tablet landscape', const Size(1280, 800), 1.0),
    ]) {
      testWidgets('assistant and card fit: $name', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final transfer = OndeaTransfer(
          store: store,
          detector: MusicAppDetector(supportedOverride: true),
          queue: (_) => queue,
          readClipboard: () async =>
              'https://music.apple.com/fr/playlist/x/pl.u-abcdef123',
        );
        reader
          ..add(_spotifyA, 'A very long playlist name that goes on', [
            ..._tracks('a', 3),
            const ImportedTrack('?missing', 'x'),
          ])
          ..add(_deezer, 'Focus', _tracks('d', 2))
          ..hold(_deezer);
        transfer
          ..submit(parsePlaylistUrl(_spotifyA)!)
          ..submit(parsePlaylistUrl(_deezer)!);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: OndeaTransferHost(transfer: transfer, child: child!),
            ),
            home: Scaffold(
              body: ListView(children: [OndeaTransferCard(transfer: transfer)]),
            ),
          ),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: OndeaTransferPage(transfer: transfer),
          ),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
        // The copied Apple Music link is in line after the two others.
        expect(queue.jobs.last.origin, TransferOrigin.clipboard);
        final page = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Text or CSV file'),
          200,
          scrollable: page,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.textContaining("can't see your other apps"),
          200,
          scrollable: page,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
