// Breeze 2.4 « Pochette animée »: the player's artwork shows the still
// cover unless every rule allows the loop, asks for the video only then,
// and lets go of it as soon as one stops holding. A fake video: no
// decoder, no network.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/visuel/animated_artwork.dart';
import 'package:musify/ongaku/visuel/animated_artwork_rules.dart';
import 'package:ondea_storage/ondea_storage.dart';

class _FakeLoop implements ArtworkLoopPlayer {
  _FakeLoop(this.videoId, this.log);

  final String videoId;
  final _Log log;
  final _moving = ValueNotifier<bool>(false);
  bool playing = false;
  bool disposed = false;

  @override
  ValueListenable<bool> get moving => _moving;

  @override
  Size get size => const Size(640, 360);

  @override
  Widget buildView() =>
      ColoredBox(key: ValueKey('video-$videoId'), color: Colors.teal);

  @override
  Future<void> play() async {
    playing = true;
    log.plays++;
  }

  @override
  Future<void> pause() async {
    playing = false;
    log.pauses++;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
    log.alive--;
  }

  /// The first pictures are seen.
  void start() => _moving.value = true;
}

class _Log {
  int searches = 0;
  int opens = 0;
  int plays = 0;
  int pauses = 0;
  int alive = 0;
  int mostAlive = 0;
  final loops = <_FakeLoop>[];
}

/// The app's state, as the artwork reads it.
class _World {
  final choice = ValueNotifier(AnimatedArtworkChoice.wifi);
  final playing = ValueNotifier(true);
  final clipMode = ValueNotifier(false);
  final networkFree = ValueNotifier(true);
  final saving = ValueNotifier(false);
  final offline = ValueNotifier(false);
  final battery = ValueNotifier(false);

  late final probe = AnimatedArtworkProbe(
    changes: Listenable.merge([
      choice,
      playing,
      clipMode,
      networkFree,
      saving,
      offline,
      battery,
    ]),
    choice: () => choice.value,
    playing: () => playing.value,
    clipModeOn: () => clipMode.value,
    networkFree: () => networkFree.value,
    savingData: () => saving.value,
    offline: () => offline.value,
    batterySaver: () => battery.value,
  );
}

const _clipId = 'dQw4w9WgXcQ';

MediaItem _song(String id, {Map<String, dynamic>? extras}) => MediaItem(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  duration: const Duration(minutes: 3),
  extras: extras ?? {'ytid': id},
);

const _cover = SizedBox.square(
  key: ValueKey('cover'),
  dimension: 300,
  child: ColoredBox(color: Colors.indigo),
);

void main() {
  late _Log log;
  late _World world;
  late OndeaAnimatedArtworkEngine engine;
  ClipMatch? Function(MediaItem item) clipOf = (_) => null;

  setUp(() {
    log = _Log();
    world = _World();
    clipOf = (_) => const ClipMatch(videoId: _clipId);
    engine = OndeaAnimatedArtworkEngine(
      findClip: (item) async {
        log.searches++;
        return clipOf(item);
      },
      open: (videoId, gaps) async {
        log.opens++;
        final loop = _FakeLoop(videoId, log);
        log.loops.add(loop);
        log.alive++;
        if (log.alive > log.mostAlive) log.mostAlive = log.alive;
        return loop;
      },
    );
  });

  Widget frame(MediaItem song) => Center(
    child: OndeaAnimatedArtworkFrame(
      metadata: song,
      probe: world.probe,
      engine: engine,
      child: _cover,
    ),
  );

  Widget app(MediaItem song, {bool reduceMotion = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(body: frame(song)),
    ),
  );

  Finder video() => find.byKey(const ValueKey('video-$_clipId'));

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.byKey(const ValueKey('breeze-animated-artwork')),
      )
      .opacity;

  /// Past the start delay, and the loads' own awaits.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
  }

  test('Wi-Fi: a network that is not counted, and known on Android', () {
    const wifi = NetworkState(NetworkKind.wifi);
    const hotspot = NetworkState(NetworkKind.wifi, metered: true);
    const mobile = NetworkState(NetworkKind.cellular);
    const none = NetworkState(NetworkKind.none);
    expect(artworkNetworkIsFree(wifi, android: true), isTrue);
    expect(artworkNetworkIsFree(hotspot, android: true), isFalse);
    expect(artworkNetworkIsFree(mobile, android: true), isFalse);
    expect(artworkNetworkIsFree(none, android: true), isFalse);
    expect(artworkNetworkIsFree(null, android: true), isFalse);
    expect(artworkNetworkIsFree(null, android: false), isTrue);
  });

  testWidgets('allowed: asks once, the cover stays until pictures move', (
    tester,
  ) async {
    await tester.pumpWidget(app(_song(_clipId)));
    // Nothing in the first frames (the player has just opened).
    await tester.pump(const Duration(milliseconds: 200));
    expect(log.searches, 0);
    expect(log.opens, 0);
    final size = tester.getSize(find.byType(OndeaAnimatedArtworkFrame));
    expect(size, const Size(300, 300));

    await settle(tester);
    expect(log.searches, 1);
    expect(log.opens, 1);
    expect(log.plays, 1);
    // The video is there, unseen: the cover is the poster.
    expect(find.byKey(const ValueKey('cover')), findsOneWidget);
    expect(video(), findsOneWidget);
    expect(opacity(tester), 0);

    log.loops.single.start();
    await tester.pump();
    expect(opacity(tester), 1);
    await tester.pumpAndSettle();
    // Cropped to the cover's square, the cover still under it.
    expect(tester.getSize(find.byType(OndeaAnimatedArtworkFrame)), size);
    expect(
      tester.getRect(find.byType(ClipRRect).last),
      tester.getRect(find.byKey(const ValueKey('cover'))),
    );
    expect(find.byKey(const ValueKey('cover')), findsOneWidget);
    expect(
      tester.widget<ClipRRect>(find.byType(ClipRRect).last).borderRadius,
      BorderRadius.circular(12),
    );

    // Nothing more is asked while it plays.
    await tester.pump(const Duration(minutes: 2));
    expect(log.searches, 1);
    expect(log.opens, 1);
    expect(log.mostAlive, 1);
  });

  testWidgets('not allowed: the still cover, nothing asked', (tester) async {
    final cases = <String, void Function()>{
      'Jamais': () => world.choice.value = AnimatedArtworkChoice.never,
      'Wi-Fi on mobile data': () => world.networkFree.value = false,
      'saving data': () {
        world.choice.value = AnimatedArtworkChoice.always;
        world.networkFree.value = false;
        world.saving.value = true;
      },
      'offline mode': () => world.offline.value = true,
      'battery saver': () => world.battery.value = true,
      'clip shown': () => world.clipMode.value = true,
      'paused': () => world.playing.value = false,
    };
    for (final entry in cases.entries) {
      world = _World();
      entry.value();
      await tester.pumpWidget(app(_song(_clipId)));
      await settle(tester);
      await tester.pump(const Duration(seconds: 20));
      expect(log.searches, 0, reason: entry.key);
      expect(log.opens, 0, reason: entry.key);
      expect(video(), findsNothing, reason: entry.key);
      expect(find.byKey(const ValueKey('cover')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('never for a radio, a podcast, another source, a file', (
    tester,
  ) async {
    final songs = [
      _song('radio', extras: {'ytid': _clipId, 'isLive': true}),
      _song('file', extras: {'ytid': _clipId, 'isLocal': true}),
      _song('src:podcast:42', extras: {'ytid': 'src:podcast:42'}),
      _song(
        'src:jamendo:7',
        extras: {'ytid': 'src:jamendo:7', 'source': 'jamendo'},
      ),
      _song('noid', extras: const {}),
    ];
    for (final song in songs) {
      await tester.pumpWidget(app(song));
      await settle(tester);
      expect(log.searches, 0, reason: song.id);
      expect(log.opens, 0, reason: song.id);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('"remove animations": the still cover', (tester) async {
    await tester.pumpWidget(app(_song(_clipId), reduceMotion: true));
    await settle(tester);
    expect(log.searches, 0);
    expect(log.opens, 0);
  });

  testWidgets('a song without an official clip: asked once, no video', (
    tester,
  ) async {
    clipOf = (_) => const ClipMatch.none();
    await tester.pumpWidget(app(_song(_clipId)));
    await settle(tester);
    expect(log.searches, 1);
    expect(log.opens, 0);
    // Pausing and playing again does not ask again.
    world.playing.value = false;
    await tester.pump();
    world.playing.value = true;
    await settle(tester);
    expect(log.searches, 1);
    expect(log.opens, 0);
  });

  testWidgets('pause: the picture freezes, then the decoder is released', (
    tester,
  ) async {
    await tester.pumpWidget(app(_song(_clipId)));
    await settle(tester);
    final loop = log.loops.single..start();
    await tester.pump();

    world.playing.value = false;
    await tester.pump();
    expect(loop.playing, isFalse);
    expect(loop.disposed, isFalse);
    expect(video(), findsOneWidget);

    // Played again soon: the same loop goes on.
    await tester.pump(const Duration(seconds: 5));
    world.playing.value = true;
    await tester.pump();
    expect(loop.playing, isTrue);
    expect(log.opens, 1);

    // A long pause: released, the cover alone.
    world.playing.value = false;
    await tester.pump(const Duration(seconds: 13));
    await tester.pump();
    expect(loop.disposed, isTrue);
    expect(video(), findsNothing);
    expect(find.byKey(const ValueKey('cover')), findsOneWidget);
    expect(log.alive, 0);

    world.playing.value = true;
    await settle(tester);
    expect(log.opens, 2);
    expect(log.mostAlive, 1);
  });

  testWidgets('released at once: background, clip shown, data, setting', (
    tester,
  ) async {
    final stops = <String, List<VoidCallback>>{
      'background': [
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        ),
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      ],
      'clip shown': [
        () => world.clipMode.value = true,
        () => world.clipMode.value = false,
      ],
      'mobile data': [
        () => world.networkFree.value = false,
        () => world.networkFree.value = true,
      ],
      'Jamais': [
        () => world.choice.value = AnimatedArtworkChoice.never,
        () => world.choice.value = AnimatedArtworkChoice.wifi,
      ],
    };
    await tester.pumpWidget(app(_song(_clipId)));
    await settle(tester);
    var opens = 1;
    for (final entry in stops.entries) {
      expect(log.opens, opens, reason: entry.key);
      final loop = log.loops.last..start();
      await tester.pump();
      entry.value[0]();
      await tester.pump();
      expect(loop.disposed, isTrue, reason: entry.key);
      expect(video(), findsNothing, reason: entry.key);
      await tester.pump(const Duration(seconds: 5));
      expect(log.opens, opens, reason: entry.key);
      // Back: loaded again.
      entry.value[1]();
      await settle(tester);
      opens++;
    }
    expect(log.mostAlive, 1);
  });

  testWidgets('a page or a sheet over the player releases the loop', (
    tester,
  ) async {
    await tester.pumpWidget(app(_song(_clipId)));
    await settle(tester);
    final loop = log.loops.single..start();
    await tester.pump();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    // ignore: unawaited_futures, cascade_invocations
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pump();
    await tester.pump();
    expect(loop.disposed, isTrue);
    await tester.pumpAndSettle();
    expect(log.opens, 1);

    navigator.pop();
    await tester.pumpAndSettle();
    await settle(tester);
    expect(log.opens, 2);
  });

  testWidgets('waits for the player to have opened; goes when it closes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    // ignore: unawaited_futures, cascade_invocations
    navigator.push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(seconds: 1),
        reverseTransitionDuration: const Duration(seconds: 1),
        pageBuilder: (_, _, _) => Scaffold(body: frame(_song(_clipId))),
      ),
    );
    // Opening: nothing, however long the delay.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(log.searches, 0);
    // Open.
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester);
    expect(log.opens, 1);
    final loop = log.loops.single..start();
    await tester.pump();

    // Closing: released as the motion starts.
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(loop.disposed, isTrue);
    await tester.pumpAndSettle();
    expect(log.alive, 0);
    expect(log.opens, 1);
  });

  testWidgets('another song: its own loop, one decoder at most', (
    tester,
  ) async {
    const other = 'abcdefghijk';
    clipOf = (item) => ClipMatch(videoId: item.id);
    await tester.pumpWidget(app(_song(_clipId)));
    await settle(tester);
    final first = log.loops.single..start();
    await tester.pump();

    await tester.pumpWidget(app(_song(other)));
    await tester.pump();
    // The last song's picture is gone at once, the new cover shows.
    expect(first.disposed, isTrue);
    expect(video(), findsNothing);
    expect(log.opens, 1);
    await settle(tester);
    expect(log.opens, 2);
    expect(log.loops.last.videoId, other);
    expect(find.byKey(const ValueKey('video-$other')), findsOneWidget);
    expect(log.mostAlive, 1);

    // Skipping through songs: only the one that stays is loaded.
    for (final id in ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc']) {
      await tester.pumpWidget(app(_song(id)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester);
    expect(log.opens, 3);
    expect(log.loops.last.videoId, 'ccccccccccc');
    expect(log.mostAlive, 1);
  });

  testWidgets('the last song\'s artwork, fading out, asks for nothing', (
    tester,
  ) async {
    const other = 'abcdefghijk';
    clipOf = (item) => ClipMatch(videoId: item.id);
    // As in the player: each song has its own artwork widget, and the
    // last one stays a moment under the new one.
    Widget both({required bool old, required bool next}) => MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            if (old)
              KeyedSubtree(
                key: const ValueKey('old'),
                child: frame(_song(_clipId)),
              ),
            if (next)
              KeyedSubtree(
                key: const ValueKey('new'),
                child: frame(_song(other)),
              ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(both(old: true, next: false));
    await settle(tester);
    expect(log.loops.single.videoId, _clipId);

    await tester.pumpWidget(both(old: true, next: true));
    await tester.pump();
    expect(log.loops.single.disposed, isTrue);
    // The music stutters between the songs: both artworks hear of it.
    world.playing.value = false;
    await tester.pump(const Duration(milliseconds: 100));
    world.playing.value = true;
    await settle(tester);
    expect(log.opens, 2);
    expect(log.loops.last.videoId, other);

    await tester.pumpWidget(both(old: false, next: true));
    await tester.pump(const Duration(seconds: 2));
    expect(log.opens, 2);
    expect(log.loops.last.disposed, isFalse);
    expect(log.mostAlive, 1);
  });

  testWidgets('the artwork going away releases the loop', (tester) async {
    await tester.pumpWidget(app(_song(_clipId)));
    await settle(tester);
    final loop = log.loops.single;
    // The lyrics or the queue take the artwork's place.
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await tester.pump();
    expect(loop.disposed, isTrue);
    expect(log.alive, 0);
  });

  testWidgets('a video that fails to load leaves the cover, once', (
    tester,
  ) async {
    final failing = OndeaAnimatedArtworkEngine(
      findClip: (_) async => const ClipMatch(videoId: _clipId),
      open: (_, _) async {
        log.opens++;
        throw StateError('no decoder');
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OndeaAnimatedArtworkFrame(
            metadata: _song(_clipId),
            probe: world.probe,
            engine: failing,
            child: _cover,
          ),
        ),
      ),
    );
    await settle(tester);
    expect(log.opens, 1);
    expect(find.byKey(const ValueKey('cover')), findsOneWidget);
    world.playing.value = false;
    await tester.pump();
    world.playing.value = true;
    await settle(tester);
    expect(log.opens, 1);
  });
}
