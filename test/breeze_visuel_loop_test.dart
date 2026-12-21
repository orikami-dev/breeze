// Breeze 2.4 « Pochette animée »: when the artwork may loop the clip,
// which part of the clip it loops and how that part is cut out of the
// clip's video file. No video, no network.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/video/clip_streams.dart';
import 'package:musify/ongaku/visuel/animated_artwork_player.dart';
import 'package:musify/ongaku/visuel/animated_artwork_rules.dart';
import 'package:musify/ongaku/visuel/loop_slice.dart';

AnimatedArtworkConditions _conditions({
  AnimatedArtworkChoice choice = AnimatedArtworkChoice.wifi,
  bool songHasVideoId = true,
  bool playerSettled = true,
  bool artworkVisible = true,
  bool appResumed = true,
  bool playing = true,
  bool clipModeOn = false,
  bool networkFree = true,
  bool savingData = false,
  bool offline = false,
  bool reduceMotion = false,
  bool batterySaver = false,
}) => AnimatedArtworkConditions(
  choice: choice,
  songHasVideoId: songHasVideoId,
  playerSettled: playerSettled,
  artworkVisible: artworkVisible,
  appResumed: appResumed,
  playing: playing,
  clipModeOn: clipModeOn,
  networkFree: networkFree,
  savingData: savingData,
  offline: offline,
  reduceMotion: reduceMotion,
  batterySaver: batterySaver,
);

Uint8List _box(String type, List<int> content) {
  final size = 8 + content.length;
  return Uint8List.fromList([
    size >> 24 & 255,
    size >> 16 & 255,
    size >> 8 & 255,
    size & 255,
    ...type.codeUnits,
    ...content,
  ]);
}

List<int> _u32(int value) => [
  value >> 24 & 255,
  value >> 16 & 255,
  value >> 8 & 255,
  value & 255,
];

/// A fragment: `moof` (with its decode time, 32 or 64 bits) and `mdat`.
Uint8List _fragment(int time, int payload, {bool wide = false}) {
  final tfdt = _box('tfdt', [
    if (wide) 1 else 0, 0, 0, 0, //
    if (wide) ..._u32(0),
    ..._u32(time),
  ]);
  final traf = _box('traf', [
    ..._box('tfhd', [0, 0, 0, 0, 0, 0, 0, 1]),
    ...tfdt,
    ..._box('trun', List.filled(12, 0)),
  ]);
  final moof = _box('moof', [
    ..._box('mfhd', [0, 0, 0, 0, 0, 0, 0, 1]),
    ...traf,
  ]);
  return Uint8List.fromList([
    ...moof,
    ..._box('mdat', List.filled(payload, time & 255)),
  ]);
}

/// A video file like YouTube's: head, index, [count] pieces of
/// [pieceSeconds] each. Timescale 1000.
({Uint8List bytes, int headEnd, List<Uint8List> fragments}) _file({
  int count = 12,
  int pieceSeconds = 5,
  int payload = 200,
  bool wide = false,
}) {
  final fragments = [
    for (var i = 0; i < count; i++)
      _fragment(i * pieceSeconds * 1000, payload + i, wide: wide),
  ];
  final sidx = _box('sidx', [
    0, 0, 0, 0, // version, flags
    ..._u32(1), // reference id
    ..._u32(1000), // timescale
    ..._u32(0), // earliest presentation time
    ..._u32(0), // first offset
    0, 0, count >> 8, count & 255,
    for (final fragment in fragments) ...[
      ..._u32(fragment.length),
      ..._u32(pieceSeconds * 1000),
      ..._u32(0x90000000),
    ],
  ]);
  final head = [
    ..._box('ftyp', 'isomiso5'.codeUnits),
    ..._box('moov', List.filled(300, 7)),
  ];
  return (
    bytes: Uint8List.fromList([
      ...head,
      ...sidx,
      for (final fragment in fragments) ...fragment,
    ]),
    headEnd: head.length,
    fragments: fragments,
  );
}

/// The decode times found in [bytes] (every `tfdt`, 32 bits).
List<int> _times(Uint8List bytes) {
  final times = <int>[];
  for (var i = 0; i + 16 <= bytes.length; i++) {
    if (String.fromCharCodes(bytes, i + 4, i + 8) == 'tfdt') {
      final data = ByteData.sublistView(bytes);
      final wide = bytes[i + 8] == 1;
      times.add(wide ? data.getUint64(i + 12) : data.getUint32(i + 12));
    }
  }
  return times;
}

void main() {
  group('when the loop may run', () {
    test('player open, visible, playing, on Wi-Fi: runs', () {
      expect(animatedArtworkState(_conditions()), AnimatedArtworkState.run);
    });

    test('paused: the picture holds; anything else missing: off', () {
      expect(
        animatedArtworkState(_conditions(playing: false)),
        AnimatedArtworkState.hold,
      );
      for (final c in [
        _conditions(playerSettled: false),
        _conditions(artworkVisible: false),
        _conditions(appResumed: false),
        _conditions(clipModeOn: true),
        _conditions(offline: true),
        _conditions(reduceMotion: true),
        _conditions(batterySaver: true),
        _conditions(songHasVideoId: false),
        _conditions(choice: AnimatedArtworkChoice.never),
        // Off wins over a pause: nothing is kept for a hidden artwork.
        _conditions(playing: false, appResumed: false),
        _conditions(playing: false, playerSettled: false),
      ]) {
        expect(animatedArtworkState(c), AnimatedArtworkState.off);
      }
    });

    test('Wi-Fi: never on a counted network', () {
      expect(
        animatedArtworkState(_conditions(networkFree: false)),
        AnimatedArtworkState.off,
      );
    });

    test('Toujours: on mobile data too, never while saving data', () {
      const always = AnimatedArtworkChoice.always;
      expect(
        animatedArtworkState(_conditions(choice: always, networkFree: false)),
        AnimatedArtworkState.run,
      );
      expect(
        animatedArtworkState(
          _conditions(choice: always, networkFree: false, savingData: true),
        ),
        AnimatedArtworkState.off,
      );
      expect(animatedArtworkAllowed(_conditions(savingData: true)), isFalse);
    });

    test('every combination: runs only when all the rules hold', () {
      var runs = 0;
      for (var bits = 0; bits < 1 << 11; bits++) {
        bool bit(int i) => bits & (1 << i) != 0;
        for (final choice in AnimatedArtworkChoice.values) {
          final c = _conditions(
            choice: choice,
            songHasVideoId: bit(0),
            playerSettled: bit(1),
            artworkVisible: bit(2),
            appResumed: bit(3),
            playing: bit(4),
            clipModeOn: bit(5),
            networkFree: bit(6),
            savingData: bit(7),
            offline: bit(8),
            reduceMotion: bit(9),
            batterySaver: bit(10),
          );
          final state = animatedArtworkState(c);
          final shown = state != AnimatedArtworkState.off;
          final expected =
              choice != AnimatedArtworkChoice.never &&
              bit(0) &&
              bit(1) &&
              bit(2) &&
              bit(3) &&
              !bit(5) &&
              (choice == AnimatedArtworkChoice.always || bit(6)) &&
              !bit(7) &&
              !bit(8) &&
              !bit(9) &&
              !bit(10);
          expect(shown, expected, reason: '$choice $bits');
          if (shown) {
            expect(state == AnimatedArtworkState.run, bit(4));
            runs++;
          }
        }
      }
      expect(runs, greaterThan(0));
    });

    test('the choice is kept by name; anything else is Wi-Fi', () {
      expect(animatedArtworkChoiceOf('never'), AnimatedArtworkChoice.never);
      expect(animatedArtworkChoiceOf('always'), AnimatedArtworkChoice.always);
      expect(animatedArtworkChoiceOf('wifi'), AnimatedArtworkChoice.wifi);
      expect(animatedArtworkChoiceOf(null), AnimatedArtworkChoice.wifi);
      expect(animatedArtworkChoiceOf(3), AnimatedArtworkChoice.wifi);
    });
  });

  group('loop window', () {
    test('ten seconds from 35 % of the clip', () {
      final window = artworkLoopWindow(const Duration(minutes: 4))!;
      expect(window.start, const Duration(seconds: 84));
      expect(window.length, const Duration(seconds: 10));
    });

    test('away from the intro and the end, whatever the length', () {
      for (var seconds = 24; seconds <= 900; seconds += 7) {
        final clip = Duration(seconds: seconds);
        final window = artworkLoopWindow(clip)!;
        expect(window.start, greaterThanOrEqualTo(Duration.zero));
        // Not in the last five seconds.
        expect(
          window.start + window.length,
          lessThanOrEqualTo(clip - const Duration(seconds: 5)),
          reason: '$seconds s',
        );
        if (seconds >= 60) {
          expect(
            window.start.inMilliseconds,
            greaterThanOrEqualTo(clip.inMilliseconds * 0.25),
          );
        }
      }
    });

    test('a clip too short has none', () {
      expect(artworkLoopWindow(const Duration(seconds: 12)), isNull);
      expect(artworkLoopWindow(Duration.zero), isNull);
      expect(artworkLoopWindow(const Duration(seconds: 23)), isNull);
    });

    test('steps over a non-music part of the clip', () {
      const clip = Duration(minutes: 4);
      // A spoken break from 1:20 to 1:40 covers the first choice (1:24).
      final window = artworkLoopWindow(
        clip,
        gaps: const [(start: 80, end: 100)],
      )!;
      expect(window.start, const Duration(seconds: 108)); // 45 %
      // Breaks everywhere: the first choice stays.
      final crowded = artworkLoopWindow(
        clip,
        gaps: const [(start: 0, end: 240)],
      )!;
      expect(crowded.start, const Duration(seconds: 84));
    });
  });

  group('pieces of the loop', () {
    List<ArtworkLoopPiece> pieces(int count, int seconds, {int bytes = 1000}) =>
        [
          for (var i = 0; i < count; i++)
            (
              start: Duration(seconds: i * seconds),
              length: Duration(seconds: seconds),
              bytes: bytes,
            ),
        ];

    const window = (
      start: Duration(seconds: 84),
      length: Duration(seconds: 10),
    );

    test('five second pieces: two, from the one playing at the start', () {
      final picked = pickArtworkLoopPieces(
        pieces(48, 5),
        window,
        maxBytes: 1 << 20,
      )!;
      expect(picked.first, 16); // 80 s to 85 s
      expect(picked.count, 2);
    });

    test('always between one piece and twelve seconds', () {
      for (final seconds in [1, 2, 3, 4, 5, 6, 8, 10, 15]) {
        final all = pieces(600 ~/ seconds, seconds);
        final picked = pickArtworkLoopPieces(all, window, maxBytes: 1 << 20)!;
        final length = seconds * picked.count;
        expect(length, lessThanOrEqualTo(seconds > 12 ? seconds : 12));
        if (seconds <= 6) expect(length, greaterThanOrEqualTo(8));
        expect(all[picked.first].start, lessThanOrEqualTo(window.start));
      }
    });

    test('never heavier than allowed', () {
      final picked = pickArtworkLoopPieces(
        pieces(48, 5, bytes: 600),
        window,
        maxBytes: 1000,
      )!;
      expect(picked.count, 1);
      expect(
        pickArtworkLoopPieces(
          pieces(48, 5, bytes: 2000),
          window,
          maxBytes: 1000,
        ),
        isNull,
      );
    });

    test('nothing at the window: none', () {
      expect(
        pickArtworkLoopPieces(pieces(4, 5), window, maxBytes: 1 << 20),
        isNull,
      );
      expect(pickArtworkLoopPieces(const [], window, maxBytes: 1000), isNull);
    });
  });

  group('cutting the loop out of the file', () {
    test('reads the head and the index', () {
      final file = _file();
      final head = readLoopSliceHead(file.bytes)!;
      expect(head.complete, isTrue);
      expect(head.init!.length, file.headEnd);
      expect(head.pieces.length, 12);
      expect(head.pieces[3].start, const Duration(seconds: 15));
      expect(head.pieces[3].length, const Duration(seconds: 5));
      var offset =
          file.bytes.length - file.fragments.fold(0, (a, f) => a + f.length);
      for (var i = 0; i < 12; i++) {
        expect(head.pieces[i].offset, offset);
        expect(head.pieces[i].bytes, file.fragments[i].length);
        offset += file.fragments[i].length;
      }
    });

    test('says how much more of the file it needs', () {
      final file = _file();
      final cut = readLoopSliceHead(
        Uint8List.sublistView(file.bytes, 0, file.headEnd + 20),
      )!;
      expect(cut.complete, isFalse);
      expect(cut.needBytes, greaterThan(file.headEnd + 20));
      final again = readLoopSliceHead(
        Uint8List.sublistView(file.bytes, 0, cut.needBytes),
      )!;
      expect(again.complete, isTrue);
    });

    test('a file of another kind, or a broken one, is refused', () {
      expect(readLoopSliceHead(Uint8List(0)), isNull);
      expect(readLoopSliceHead(Uint8List.fromList(List.filled(64, 0))), isNull);
      // WebM.
      expect(
        readLoopSliceHead(
          Uint8List.fromList([0x1A, 0x45, 0xDF, 0xA3, ...List.filled(60, 1)]),
        ),
        isNull,
      );
      // Pieces with no index before them.
      expect(
        readLoopSliceHead(
          Uint8List.fromList([
            ..._box('ftyp', 'isom'.codeUnits),
            ..._box('moov', List.filled(40, 0)),
            ..._fragment(0, 20),
          ]),
        ),
        isNull,
      );
      // An index before any head.
      final file = _file();
      expect(
        readLoopSliceHead(Uint8List.sublistView(file.bytes, file.headEnd)),
        isNull,
      );
      // Random bytes never throw.
      for (var seed = 0; seed < 200; seed++) {
        final noise = Uint8List.fromList([
          for (var i = 0; i < 300; i++) (i * 31 + seed * 97) % 256,
        ]);
        readLoopSliceHead(noise);
        buildLoopSlice(noise, noise);
      }
    });

    test('the pieces\' clock starts again at zero', () {
      for (final wide in [false, true]) {
        final file = _file(wide: wide);
        final head = readLoopSliceHead(file.bytes)!;
        final first = head.pieces[4], last = head.pieces[5];
        final body = Uint8List.sublistView(
          file.bytes,
          first.offset,
          last.offset + last.bytes,
        );
        expect(_times(body), [20000, 25000]);
        final slice = buildLoopSlice(head.init!, body)!;
        expect(slice.length, head.init!.length + body.length);
        expect(_times(slice), [0, 5000]);
        // The file itself was not touched.
        expect(_times(body), [20000, 25000]);
        // The head comes first, unchanged.
        expect(Uint8List.sublistView(slice, 0, file.headEnd), head.init);
      }
    });

    test('the head tells the loop\'s length, not the whole clip\'s', () {
      // A head like YouTube's: the movie in ms, the picture in 1/90000 s,
      // a 64-bit media header; everything says 4 minutes.
      List<int> u64(int value) => [
        ..._u32(value ~/ 0x100000000),
        ..._u32(value),
      ];
      final moov = _box('moov', [
        ..._box('mvhd', [
          0, 0, 0, 0, ..._u32(1), ..._u32(2), //
          ..._u32(1000), ..._u32(240000), ...List.filled(80, 0),
        ]),
        ..._box('mvex', [
          ..._box('mehd', [0, 0, 0, 0, ..._u32(240000)]),
          ..._box('trex', List.filled(24, 0)),
        ]),
        ..._box('trak', [
          ..._box('tkhd', [
            0, 0, 0, 3, ..._u32(1), ..._u32(2), ..._u32(1), ..._u32(0), //
            ..._u32(240000), ...List.filled(60, 0),
          ]),
          ..._box('mdia', [
            ..._box('mdhd', [
              1, 0, 0, 0, ...u64(1), ...u64(2), //
              ..._u32(90000), ...u64(240 * 90000), 0, 0, 0, 0,
            ]),
            ..._box('hdlr', List.filled(25, 0)),
          ]),
        ]),
      ]);
      final init = Uint8List.fromList([
        ..._box('ftyp', 'isomiso5'.codeUnits),
        ...moov,
      ]);
      final body = Uint8List.fromList([
        ..._fragment(80000, 40),
        ..._fragment(85000, 40),
      ]);
      int at(Uint8List bytes, String type) {
        for (var i = 0; i + 8 <= bytes.length; i++) {
          if (String.fromCharCodes(bytes, i + 4, i + 8) == type) return i + 8;
        }
        throw StateError(type);
      }

      final slice = buildLoopSlice(
        init,
        body,
        length: const Duration(seconds: 10),
      )!;
      final data = ByteData.sublistView(slice);
      expect(data.getUint32(at(slice, 'mvhd') + 16), 10000);
      expect(data.getUint32(at(slice, 'mehd') + 4), 10000);
      expect(data.getUint32(at(slice, 'tkhd') + 20), 10000);
      expect(data.getUint64(at(slice, 'mdhd') + 24), 10 * 90000);
      expect(_times(slice), [0, 5000]);
      // The head given is not touched.
      final kept = ByteData.sublistView(init);
      expect(kept.getUint32(at(init, 'mvhd') + 16), 240000);
      // Without a length, the head stays as it is.
      final same = buildLoopSlice(init, body)!;
      expect(Uint8List.sublistView(same, 0, init.length), init);
    });

    test('a loop that stopped is started again', () {
      const length = Duration(seconds: 10);
      bool stalled(Duration at, {int still = 0, bool playing = true}) =>
          artworkLoopStalled(
            position: at,
            length: length,
            stillFor: still,
            playing: playing,
          );
      // Moving: left alone, also around its end.
      expect(stalled(const Duration(seconds: 3)), isFalse);
      expect(stalled(const Duration(milliseconds: 10400)), isFalse);
      // The same picture for one second only (a slow phone): left alone.
      expect(stalled(const Duration(seconds: 3), still: 1), isFalse);
      // Frozen, past its end, or no longer playing: started again.
      expect(stalled(const Duration(seconds: 3), still: 2), isTrue);
      expect(stalled(const Duration(seconds: 12)), isTrue);
      expect(stalled(const Duration(seconds: 3), playing: false), isTrue);
      // A length not known: only a frozen picture counts.
      expect(
        artworkLoopStalled(
          position: const Duration(minutes: 3),
          length: Duration.zero,
          stillFor: 0,
          playing: true,
        ),
        isFalse,
      );
    });

    test('pieces that are not whole are refused', () {
      final file = _file();
      final head = readLoopSliceHead(file.bytes)!;
      final piece = head.pieces[2];
      expect(
        buildLoopSlice(
          head.init!,
          Uint8List.sublistView(
            file.bytes,
            piece.offset,
            piece.offset + piece.bytes - 5,
          ),
        ),
        isNull,
      );
      expect(buildLoopSlice(head.init!, Uint8List(0)), isNull);
    });

    test('fetches the head, then only the pieces of the loop', () async {
      final file = _file(count: 48, payload: 3000);
      final asked = <(int, int)>[];
      final slice = await cutArtworkLoop((start, end) async {
        asked.add((start, end));
        return Uint8List.sublistView(
          file.bytes,
          start,
          end > file.bytes.length ? file.bytes.length : end,
        );
      });
      expect(slice, isNotNull);
      // 4 minutes: the loop starts at 84 s, in the piece 80 s to 85 s.
      expect(_times(slice!), [0, 5000]);
      expect(asked.first, (0, 4096));
      final head = readLoopSliceHead(file.bytes)!;
      expect(asked.last, (
        head.pieces[16].offset,
        head.pieces[17].offset + head.pieces[17].bytes,
      ));
      expect(asked.length, 2);
      final fetched = asked.fold(0, (sum, range) => sum + range.$2 - range.$1);
      expect(fetched, lessThan(file.bytes.length ~/ 10));
    });

    test('a long index is read in a second, larger, request', () async {
      final file = _file(count: 400, pieceSeconds: 2, payload: 50);
      final asked = <(int, int)>[];
      final slice = await cutArtworkLoop((start, end) async {
        asked.add((start, end));
        return Uint8List.sublistView(file.bytes, start, end);
      });
      expect(slice, isNotNull);
      expect(asked.length, 3);
      expect(asked[1].$1, 0);
      expect(asked[1].$2, greaterThan(4096));
      expect(_times(slice!).first, 0);
    });

    test('no network, a short clip, heavy pieces: no loop', () async {
      expect(await cutArtworkLoop((_, _) async => null), isNull);
      final short = _file(count: 4);
      expect(
        await cutArtworkLoop(
          (start, end) async => Uint8List.sublistView(
            short.bytes,
            start,
            end > short.bytes.length ? short.bytes.length : end,
          ),
        ),
        isNull,
      );
      final heavy = _file(count: 48, payload: 5000);
      expect(
        await cutArtworkLoop(
          (start, end) async => Uint8List.sublistView(
            heavy.bytes,
            start,
            end > heavy.bytes.length ? heavy.bytes.length : end,
          ),
          maxBytes: 1000,
        ),
        isNull,
      );
    });
  });

  group('stream of the loop', () {
    const avc144 = ClipStreamOption(
      height: 144,
      codec: 'avc1.4d400c',
      mp4: true,
      bitrate: 90000,
    );
    const avc240 = ClipStreamOption(
      height: 240,
      codec: 'avc1.4d4015',
      mp4: true,
      bitrate: 200000,
    );
    const avc360 = ClipStreamOption(
      height: 360,
      codec: 'avc1.4d401e',
      mp4: true,
      bitrate: 450000,
    );
    const avc720 = ClipStreamOption(
      height: 720,
      codec: 'avc1.4d401f',
      mp4: true,
      bitrate: 2000000,
    );
    const vp9_360 = ClipStreamOption(
      height: 360,
      codec: 'vp9',
      mp4: false,
      bitrate: 300000,
    );
    const av1_360 = ClipStreamOption(
      height: 360,
      codec: 'av01.0.01M.08',
      mp4: true,
      bitrate: 250000,
    );

    test('360p on Wi-Fi, 240p on mobile data, H.264 in MP4 only', () {
      final all = [avc720, vp9_360, av1_360, avc360, avc240, avc144];
      expect(artworkLoopMaxHeight(metered: false), 360);
      expect(artworkLoopMaxHeight(metered: true), 240);
      expect(pickArtworkLoopStream(all, 360), 3);
      expect(pickArtworkLoopStream(all, 240), 4);
    });

    test('nothing small enough: the smallest up to 480p, else none', () {
      const avc480 = ClipStreamOption(
        height: 480,
        codec: 'avc1.4d401e',
        mp4: true,
        bitrate: 900000,
      );
      expect(pickArtworkLoopStream([avc720, avc480], 240), 1);
      expect(pickArtworkLoopStream([avc720, vp9_360, av1_360], 360), isNull);
      expect(pickArtworkLoopStream(const [], 360), isNull);
    });
  });
}
