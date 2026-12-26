// Breeze 3.3 (« faire un lien atoll, breeze et cirrus ») on a TV:
// - « Clip »: the video is looked for on the press only, Breeze pauses,
//   Cirrus opens at the song's moment, the song goes on once Breeze is back
//   (not a song that was paused, that changed, nor long after), the launcher
//   entry stays while Breeze is behind the clip;
// - nothing opens without a video, without a network or while YouTube limits
//   the requests (no search then);
// - « Écouter dans Breeze »: the song of a YouTube link plays, the last link
//   wins, anything else is ignored.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/l10n/tv_player_strings.dart';
import 'package:musify/ongaku/lecteur/youtube_calm.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_cirrus.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/video/clip_resolver.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:rxdart/rxdart.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show VideoId, VideoUnavailableException, WatchPageUnavailableException;

final _transport = _Transport();
final _opened = <Map<Object?, Object?>>[];
bool _cirrus = true;
int _searches = 0;
bool _noNetwork = false;
List<ClipCandidate> _found = [];
Completer<void>? _slow;

const _song = MediaItem(
  id: 'song',
  title: 'Nuit sur la ville',
  artist: 'Les Ondes',
  duration: Duration(seconds: 222),
  extras: {'ytid': 'songAudio01'},
);

ClipCandidate _video(String id, int seconds) => ClipCandidate(
  id: id,
  title: 'Les Ondes - Nuit sur la ville (Official Video)',
  author: 'Les Ondes',
  durationSeconds: seconds,
  views: 1000,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final clips = BreezeTvClips.instance;

  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('breeze_tv_cirrus');
    Hive.init(dir.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() {
    final resolver = OndeaClipResolver.instance;
    addTearDown(() {
      OndeaClipResolver.instance = resolver;
      BreezeTvTransport.instance = const BreezeTvTransport();
      BreezeTvClips.clock = DateTime.now;
      BreezeYoutubeCalm.reset();
      ondeaBehindClip = false;
      clips.forget();
    });
    OndeaClipResolver.instance = OndeaClipResolver(
      search: (query) async {
        _searches++;
        await _slow?.future;
        if (_noNetwork) throw StateError('no network');
        return _found;
      },
      lookup: (id) async => null,
      gapsOf: (id) async => const [],
      store: _Store(),
    );
    BreezeTvTransport.instance = _transport..reset();
    offlineMode.value = false;
    _opened.clear();
    _cirrus = true;
    _searches = 0;
    _noNetwork = false;
    _slow = null;
    _found = [_video('officialVid', 223)];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('ongaku_android/tv'),
      (call) async {
        if (call.method != 'openClip') return null;
        if (_cirrus) _opened.add(call.arguments as Map<Object?, Object?>);
        return _cirrus;
      },
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  void leave() => binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.paused);

  Future<void> comeBack() async {
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
  }

  group('« Clip »', () {
    test(
      'pauses, opens Cirrus at the song\'s moment, plays again after',
      () async {
        _transport
          ..start()
          ..at(const Duration(seconds: 61, milliseconds: 700));
        expect(await clips.open(_song), BreezeClipAnswer.opened);
        expect(_opened, [
          {'videoId': 'officialVid', 'seconds': 61},
        ]);
        expect(_transport.calls, ['pause']);
        expect(ondeaBehindClip, isTrue);
        leave();
        await pumpEventQueue();
        expect(_transport.calls, ['pause']);
        await comeBack();
        expect(_transport.calls, ['pause', 'play']);

        // Once: leaving again later changes nothing.
        await _transport.pause();
        leave();
        await comeBack();
        expect(_transport.calls, ['pause', 'play', 'pause']);
        // Known now: not looked for again.
        expect(await clips.open(_song), BreezeClipAnswer.opened);
        expect(_searches, 1);
      },
    );

    test('a paused song stays paused', () async {
      expect(await clips.open(_song), BreezeClipAnswer.opened);
      leave();
      await comeBack();
      expect(_transport.calls, isEmpty);
    });

    test('long after, or on another song, nothing starts', () async {
      var now = DateTime(2026, 12, 26, 18);
      BreezeTvClips.clock = () => now;
      _transport.start();
      await clips.open(_song);
      leave();
      now = now.add(const Duration(minutes: 21));
      await comeBack();
      expect(_transport.calls, ['pause']);

      _transport.start();
      await clips.open(_song);
      leave();
      _transport.now(_song.copyWith(id: 'x', extras: {'ytid': 'other'}));
      await comeBack();
      expect(_transport.calls, ['pause', 'pause']);
    });

    test('played and paused from elsewhere meanwhile: left as it is', () async {
      _transport.start();
      await clips.open(_song);
      leave();
      await pumpEventQueue();
      _transport.start();
      await pumpEventQueue();
      await _transport.pause();
      await comeBack();
      expect(_transport.calls, ['pause', 'pause']);
    });

    test('a video with an intro scene opens from its start', () async {
      _found = [_video('introVideo1', 262)];
      _transport
        ..start()
        ..at(const Duration(seconds: 61));
      expect(await clips.open(_song), BreezeClipAnswer.opened);
      expect(_opened.single['seconds'], 0);
      // The phone's picture, in step with the music, does not take it.
      final match = await OndeaClipResolver.instance.resolve(
        'songAudio01',
        clipSongOf(_song)!,
      );
      expect(match!.found, isFalse);
    });

    test('no video, no network, no Cirrus: the music goes on', () async {
      _transport.start();
      _noNetwork = true;
      expect(await clips.open(_song), BreezeClipAnswer.failed);
      // The next press looks again at once.
      _noNetwork = false;
      _found = [];
      expect(await clips.open(_song), BreezeClipAnswer.none);
      expect(_searches, 2);
      expect(_transport.calls, isEmpty);

      const other = MediaItem(
        id: 'b',
        title: 'Nuit sur la ville',
        artist: 'Les Ondes',
        duration: Duration(seconds: 222),
      );
      _transport.now(other);
      _found = [_video('officialVid', 222)];
      _cirrus = false;
      expect(await clips.open(other), BreezeClipAnswer.failed);
      expect(_transport.calls, ['pause', 'play']);
      expect(ondeaBehindClip, isFalse);
    });

    test('a radio has none, and is not looked for', () async {
      const radio = MediaItem(id: 'r', title: 'FIP', extras: {'isLive': true});
      _transport.now(radio);
      expect(await clips.open(radio), BreezeClipAnswer.none);
      expect(_searches, 0);
    });

    test('nothing is asked while YouTube limits the requests', () async {
      _transport.start();
      BreezeYoutubeCalm.refused();
      expect(await clips.open(_song), BreezeClipAnswer.limited);
      expect(_searches, 0);
      expect(_transport.calls, isEmpty);
    });

    test('the song changed, or Breeze was left, during the search', () async {
      _transport.start();
      _slow = Completer();
      final first = clips.open(_song);
      expect(clips.searching.value, isTrue);
      // A second press does not start another one.
      expect(await clips.open(_song), BreezeClipAnswer.dropped);
      _transport.now(_song.copyWith(id: 'x', extras: {'ytid': 'other'}));
      _slow!.complete();
      expect(await first, BreezeClipAnswer.dropped);
      expect(clips.searching.value, isFalse);

      _transport.now(_song);
      leave();
      expect(await clips.open(_song), BreezeClipAnswer.dropped);
      expect(_opened, isEmpty);
      expect(_transport.calls, isEmpty);
    });
  });

  group('« Écouter dans Breeze »', () {
    final asked = <String>[];
    final answers = <String, Completer<Map<String, dynamic>>>{};

    setUp(() {
      final songOf = breezeTvSongOf;
      addTearDown(() => breezeTvSongOf = songOf);
      asked.clear();
      answers.clear();
      breezeTvSongOf = (id) {
        asked.add(id);
        return answers[id]?.future ?? Future.value({'ytid': id});
      };
    });

    test('the song of a YouTube link plays; the rest is ignored', () async {
      await breezeTvPlayLink('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      await breezeTvPlayLink(' https://youtu.be/abcdefghijk?t=12 ');
      expect(_transport.calls, ['song dQw4w9WgXcQ', 'song abcdefghijk']);
      for (final other in [
        null,
        '',
        'https://example.com/watch?v=dQw4w9WgXcQ',
        'https://www.youtube.com/@channel',
        'musify://playlist/custom/x',
      ]) {
        await breezeTvPlayLink(other);
      }
      expect(asked, hasLength(2));
      expect(_transport.calls, hasLength(2));
    });

    test(
      'the last link wins, and the clip\'s song does not come back',
      () async {
        _transport.start();
        await clips.open(_song);
        leave();
        answers['aaaaaaaaaaa'] = Completer();
        final first = breezeTvPlayLink('https://youtu.be/aaaaaaaaaaa');
        final second = breezeTvPlayLink('https://youtu.be/bbbbbbbbbbb');
        await pumpEventQueue();
        // The player opens on screen only: it waits for the app.
        expect(_transport.calls, ['pause']);
        await comeBack();
        await second;
        answers['aaaaaaaaaaa']!.complete({'ytid': 'aaaaaaaaaaa'});
        await first;
        expect(_transport.calls, ['pause', 'song bbbbbbbbbbb']);
      },
    );

    testWidgets('a song that cannot be read says why, on screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NavigationManager.parentNavigatorKey,
          home: const SizedBox(),
        ),
      );
      Future<void> open(Object error) async {
        breezeTvSongOf = (id) => Future.error(error);
        await breezeTvPlayLink('https://youtu.be/aaaaaaaaaaa');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
      }

      await open(VideoUnavailableException('gone'));
      expect(find.text("Couldn't play this song."), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
      expect(find.text("Couldn't play this song."), findsNothing);

      // YouTube asks for a check: it limits the requests.
      await open(
        WatchPageUnavailableException(
          VideoId('aaaaaaaaaaa'),
          hint: 'bot-check',
        ),
      );
      final limited = TvPlayerStrings.of(
        tester.element(find.byType(SizedBox).first),
      ).clipLimited;
      expect(find.text(limited), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
      expect(_transport.calls, isEmpty);
    });
  });
}

class _Store implements ClipStore {
  final _kept = <String, Object>{};

  @override
  Future<Object?> read(String key) async => _kept[key];

  @override
  Future<void> write(String key, Object value) async => _kept[key] = value;
}

class _Transport extends BreezeTvTransport {
  final calls = <String>[];
  MediaItem? _item = _song;
  Duration _position = Duration.zero;
  final _playing = BehaviorSubject<bool>.seeded(false);

  void reset() {
    calls.clear();
    _item = _song;
    _position = Duration.zero;
    _playing.add(false);
  }

  void start() => _playing.add(true);
  void at(Duration position) => _position = position;
  void now(MediaItem item) => _item = item;

  @override
  bool get playing => _playing.value;

  @override
  MediaItem? get item => _item;

  @override
  Stream<bool> get playingChanges => _playing.distinct();

  @override
  PositionData get position =>
      PositionData(_position, _position, const Duration(seconds: 222));

  @override
  Future<void> play() async {
    calls.add('play');
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playing.add(false);
  }

  @override
  Future<void> playSong(Map song, {List<Map>? list, int index = 0}) async =>
      calls.add('song ${song['ytid']}');
}
