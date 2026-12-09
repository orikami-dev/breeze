// Breeze 2.2: the clip shown is the music video of the song, or none.

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/video/clip_resolver.dart';

ClipCandidate _video(
  String id,
  String title,
  String author,
  int seconds, {
  bool live = false,
  int views = 0,
}) => ClipCandidate(
  id: id,
  title: title,
  author: author,
  durationSeconds: seconds,
  isLive: live,
  views: views,
);

void main() {
  const stromae = ClipSong(
    title: 'Alors on danse',
    artist: 'Stromae',
    durationSeconds: 206,
  );

  group('scoring', () {
    test('the official video wins over lyric, live, cover, audio', () {
      final candidates = [
        _video(
          'lyricVideo1',
          'Stromae - Alors on danse (Lyrics)',
          'Lyrics Hub',
          206,
        ),
        _video(
          'liveVideo01',
          'Stromae - Alors on danse (Live)',
          'Stromae',
          240,
        ),
        _video('coverVideo1', 'Alors on danse - Cover', 'Some Singer', 205),
        _video('topicAudio1', 'Alors on danse', 'Stromae - Topic', 206),
        _video(
          'audioOnly01',
          'Stromae - Alors on danse (Official Audio)',
          'Stromae',
          206,
        ),
        _video(
          'reaction001',
          'REACTING to Stromae - Alors on danse',
          'Fan',
          400,
        ),
        _video(
          'officialVid',
          'Stromae - Alors On Danse (Official Music Video)',
          'StromaeVEVO',
          208,
          views: 1,
        ),
      ];
      expect(pickClip(stromae, candidates)?.id, 'officialVid');
      for (final c in candidates.take(6)) {
        expect(scoreClipCandidate(stromae, c), isNull, reason: c.title);
      }
    });

    test('nothing sure: no clip', () {
      expect(pickClip(stromae, const []), isNull);
      expect(
        pickClip(stromae, [
          _video(
            'otherSong01',
            'Stromae - Papaoutai (Official Video)',
            'StromaeVEVO',
            206,
          ),
          // Not the artist's channel and not "official".
          _video(
            'reupload001',
            'Stromae - Alors on danse',
            'Random Uploads',
            206,
          ),
          // Another song with the same words in it.
          _video(
            'part2Video1',
            'Stromae - Alors on danse Part 2 (Clip)',
            'Stromae',
            206,
          ),
        ]),
        isNull,
      );
    });

    test('accents, case and apostrophes do not matter', () {
      const song = ClipSong(
        title: 'Désolé',
        artist: "Sexion d'Assaut",
        durationSeconds: 230,
      );
      final pick = pickClip(song, [
        _video(
          'desoleClip1',
          "SEXION D'ASSAUT - DESOLE (Clip Officiel)",
          'SexionDassautVEVO',
          231,
        ),
      ]);
      expect(pickClip(song, [])?.id, isNull);
      expect(pick?.id, 'desoleClip1');
    });

    test('feat. guests, in the song or in the video, are fine', () {
      const song = ClipSong(
        title: 'Get Lucky (feat. Pharrell Williams & Nile Rodgers)',
        artist: 'Daft Punk',
        durationSeconds: 248,
      );
      expect(
        pickClip(song, [
          _video(
            'getLucky001',
            'Daft Punk - Get Lucky (Official Video) ft. Pharrell Williams, Nile Rodgers',
            'Daft Punk',
            250,
          ),
        ])?.id,
        'getLucky001',
      );
      const ronson = ClipSong(
        title: 'Uptown Funk',
        artist: 'Mark Ronson feat. Bruno Mars',
        durationSeconds: 270,
      );
      expect(
        pickClip(ronson, [
          _video(
            'uptownFunk1',
            'Mark Ronson - Uptown Funk (Official Video) ft. Bruno Mars',
            'Mark Ronson',
            271,
          ),
        ])?.id,
        'uptownFunk1',
      );
    });

    test('a remastered song finds the original clip', () {
      const song = ClipSong(
        title: 'Take On Me (Remastered 2015)',
        artist: 'a-ha',
        durationSeconds: 225,
      );
      expect(
        pickClip(song, [
          _video(
            'takeOnMe001',
            'a-ha - Take On Me (Official Video) [Remastered in 4K]',
            'a-ha',
            227,
          ),
        ])?.id,
        'takeOnMe001',
      );
    });

    test('a live song wants the live video, not the studio clip', () {
      const song = ClipSong(
        title: 'Hotel California (Live)',
        artist: 'Eagles',
        durationSeconds: 400,
      );
      expect(
        scoreClipCandidate(
          song,
          _video(
            'studioClip1',
            'Eagles - Hotel California (Official Video)',
            'Eagles',
            400,
          ),
        ),
        isNull,
      );
      expect(
        pickClip(song, [
          _video(
            'liveClip001',
            'Eagles - Hotel California (Live) (Official Video)',
            'Eagles',
            401,
          ),
        ])?.id,
        'liveClip001',
      );
    });

    test('duration: 5 s shorter to 90 s longer, known on both sides', () {
      ClipCandidate at(int seconds) => _video(
        'durationVid',
        'Stromae - Alors on danse (Official Video)',
        'StromaeVEVO',
        seconds,
      );
      expect(scoreClipCandidate(stromae, at(206 - 5)), isNotNull);
      expect(scoreClipCandidate(stromae, at(206 - 6)), isNull);
      expect(scoreClipCandidate(stromae, at(206 + 90)), isNotNull);
      expect(scoreClipCandidate(stromae, at(206 + 91)), isNull);
      expect(scoreClipCandidate(stromae, at(0)), isNull);
      const noLength = ClipSong(title: 'Alors on danse', artist: 'Stromae');
      expect(scoreClipCandidate(noLength, at(206)), isNull);
      // Same length scores above a little off.
      expect(
        scoreClipCandidate(stromae, at(206))!,
        greaterThan(scoreClipCandidate(stromae, at(210))!),
      );
    });

    test('another channel needs the artist and "official video"', () {
      expect(
        pickClip(stromae, [
          _video(
            'labelUpload',
            'Stromae - Alors on danse (Official Video)',
            'Mosaert Label',
            206,
          ),
        ])?.id,
        'labelUpload',
      );
      expect(
        pickClip(stromae, [
          _video(
            'labelNoOffi',
            'Stromae - Alors on danse (Video)',
            'Mosaert Label',
            206,
          ),
        ]),
        isNull,
      );
    });

    test('a running live and a visualizer are not clips', () {
      expect(
        scoreClipCandidate(
          stromae,
          _video(
            'liveNow0001',
            'Stromae - Alors on danse (Official Video)',
            'StromaeVEVO',
            206,
            live: true,
          ),
        ),
        isNull,
      );
      expect(
        scoreClipCandidate(
          stromae,
          _video(
            'visualizer1',
            'Stromae - Alors on danse (Official Visualizer)',
            'Stromae',
            206,
          ),
        ),
        isNull,
      );
    });

    test('the song played from its own video keeps it, any length', () {
      const song = ClipSong(
        title: 'Alors on danse',
        artist: 'Stromae',
        durationSeconds: 206,
        ownVideoId: 'ownVideo001',
      );
      final own = ClipCandidate(
        id: 'ownVideo001',
        title: 'Stromae - Alors on danse (Official Video)',
        author: 'StromaeVEVO',
      );
      expect(pickClip(song, [own])?.id, 'ownVideo001');
    });

    test('the search query is artist then clean title', () {
      expect(
        clipSearchQuery(
          const ClipSong(
            title: 'Alors on danse (Official Video)',
            artist: 'StromaeVEVO',
          ),
        ),
        'Stromae Alors on danse',
      );
    });
  });

  group('timeline', () {
    test('same length: same clock', () {
      final t = clipTimelineFor(songSeconds: 206, clipSeconds: 208);
      expect(t, isNotNull);
      expect(
        t!.videoAt(const Duration(seconds: 30)),
        const Duration(seconds: 30),
      );
    });

    test('longer without known gaps: no sync, so no clip', () {
      expect(clipTimelineFor(songSeconds: 206, clipSeconds: 240), isNull);
      expect(
        clipTimelineFor(
          songSeconds: 206,
          clipSeconds: 240,
          gaps: const [(start: 0, end: 10)],
        ),
        isNull,
      );
    });

    test('an intro and an outro that explain the length are jumped', () {
      final t = clipTimelineFor(
        songSeconds: 206,
        clipSeconds: 240,
        gaps: const [(start: 220, end: 240), (start: 0, end: 14)],
      );
      expect(t, isNotNull);
      expect(t!.videoAt(Duration.zero), const Duration(seconds: 14));
      expect(
        t.videoAt(const Duration(seconds: 100)),
        const Duration(seconds: 114),
      );
    });

    test('gaps are cleaned', () {
      expect(
        cleanClipGaps(const [
          (start: 5, end: 10),
          (start: 8, end: 12),
          (start: -1, end: 3),
          (start: 30, end: 20),
          (start: 50, end: 80),
        ], 60),
        const [(start: 5.0, end: 12.0), (start: 50.0, end: 60.0)],
      );
    });
  });

  group('cache entries', () {
    final now = DateTime(2026, 12, 9);

    test('a found clip is kept 60 days', () {
      const match = ClipMatch(
        videoId: 'officialVid',
        gaps: [(start: 0, end: 4)],
      );
      final stored = encodeClipMatch(match, now);
      final back = decodeClipMatch(stored, now.add(const Duration(days: 59)));
      expect(back?.videoId, 'officialVid');
      expect(back?.gaps, const [(start: 0.0, end: 4.0)]);
      expect(
        decodeClipMatch(stored, now.add(const Duration(days: 61))),
        isNull,
      );
    });

    test('"no clip" is kept 7 days', () {
      final stored = encodeClipMatch(const ClipMatch.none(), now);
      expect(
        decodeClipMatch(stored, now.add(const Duration(days: 6)))?.found,
        isFalse,
      );
      expect(decodeClipMatch(stored, now.add(const Duration(days: 8))), isNull);
    });

    test('malformed entries are ignored', () {
      expect(decodeClipMatch(null, now), isNull);
      expect(decodeClipMatch('x', now), isNull);
      expect(
        decodeClipMatch({'v': 'short', 't': now.millisecondsSinceEpoch}, now),
        isNull,
      );
      expect(decodeClipMatch({'v': 'officialVid', 't': 'x'}, now), isNull);
      expect(
        decodeClipMatch({
          'v': 'officialVid',
          't': now.millisecondsSinceEpoch,
          'g': ['bad'],
        }, now),
        isNull,
      );
    });
  });

  group('resolver', () {
    late _MemoryStore store;
    late int searches;
    late List<ClipCandidate> results;
    late List<ClipGap> gaps;
    late bool fail;

    OndeaClipResolver resolver() => OndeaClipResolver(
      search: (query) async {
        searches++;
        if (fail) throw StateError('offline');
        return results;
      },
      lookup: (id) async => null,
      gapsOf: (id) async => gaps,
      store: store,
      now: () => DateTime(2026, 12, 9),
    );

    setUp(() {
      store = _MemoryStore();
      searches = 0;
      results = [];
      gaps = [];
      fail = false;
    });

    test('finds, remembers and stores the clip', () async {
      results = [
        _video(
          'officialVid',
          'Stromae - Alors on danse (Official Video)',
          'StromaeVEVO',
          206,
        ),
      ];
      final r = resolver();
      expect((await r.resolve('song1', stromae))?.videoId, 'officialVid');
      expect(r.known('song1')?.found, isTrue);
      await r.resolve('song1', stromae);
      expect(searches, 1);
      // A new start reads it from the store.
      final again = resolver();
      expect((await again.resolve('song1', stromae))?.videoId, 'officialVid');
      expect(searches, 1);
    });

    test('"no clip" is remembered too', () async {
      final r = resolver();
      expect((await r.resolve('song1', stromae))?.found, isFalse);
      expect(store.values['song1'], isNotNull);
      expect(OndeaClipResolverTestView(r).availableFor('song1'), isFalse);
    });

    test('a failed search is not stored, a blocked one is not made', () async {
      fail = true;
      final r = resolver();
      expect(await r.resolve('song1', stromae), isNull);
      expect(store.values, isEmpty);
      expect(
        await resolver().resolve('song2', stromae, maySearch: false),
        isNull,
      );
      expect(searches, 1);
    });

    test('a longer clip is kept only when its gaps explain it', () async {
      results = [
        _video(
          'longerClip1',
          'Stromae - Alors on danse (Official Video)',
          'StromaeVEVO',
          236,
        ),
      ];
      expect((await resolver().resolve('a', stromae))?.found, isFalse);
      gaps = const [(start: 0, end: 30)];
      final match = await resolver().resolve('b', stromae);
      expect(match?.videoId, 'longerClip1');
      expect(
        match?.timeline.videoAt(Duration.zero),
        const Duration(seconds: 30),
      );
    });

    test('SponsorBlock answers are validated', () {
      expect(parseClipGaps('nope'), isEmpty);
      expect(
        parseClipGaps([
          {
            'segment': [0, 12.5],
          },
          {
            'segment': [5],
          },
          {
            'segment': ['a', 'b'],
          },
          {
            'segment': [20, 10],
          },
          'junk',
        ]),
        const [(start: 0.0, end: 12.5)],
      );
    });
  });
}

class _MemoryStore implements ClipStore {
  final values = <String, Object>{};

  @override
  Future<Object?> read(String key) async => values[key];

  @override
  Future<void> write(String key, Object value) async => values[key] = value;
}

/// What the artwork asks the resolver.
extension type OndeaClipResolverTestView(OndeaClipResolver r) {
  bool availableFor(String key) => r.known(key)?.found ?? false;
}
