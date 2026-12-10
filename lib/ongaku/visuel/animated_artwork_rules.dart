/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « Pochette animée »: when the player's artwork may show a
/// short silent loop of the song's music video, and which part of the clip
/// it loops. Pure functions.
library;

/// The setting (Paramètres > Apparence), kept under its name.
enum AnimatedArtworkChoice { never, wifi, always }

/// The choice kept under [name]; Wi-Fi for anything else.
AnimatedArtworkChoice animatedArtworkChoiceOf(Object? name) =>
    AnimatedArtworkChoice.values.firstWhere(
      (choice) => choice.name == name,
      orElse: () => AnimatedArtworkChoice.wifi,
    );

/// What the artwork does now.
enum AnimatedArtworkState {
  /// The still cover; no video is loaded, the decoder is released.
  off,

  /// The music is paused: the picture freezes, then goes after a moment.
  hold,

  /// The loop plays.
  run,
}

/// Everything the decision looks at.
class AnimatedArtworkConditions {
  const AnimatedArtworkConditions({
    required this.choice,
    required this.songHasVideoId,
    required this.playerSettled,
    required this.artworkVisible,
    required this.appResumed,
    required this.playing,
    required this.clipModeOn,
    required this.networkFree,
    required this.savingData,
    required this.offline,
    required this.reduceMotion,
    this.batterySaver = false,
  });

  final AnimatedArtworkChoice choice;

  /// A song from YouTube: not a radio, a podcast, a song of another source
  /// (`src:` ids) nor a file of the phone.
  final bool songHasVideoId;

  /// The full player is open and its opening has ended (not opening,
  /// closing, nor dragged).
  final bool playerSettled;

  /// The big artwork is the one shown: no page, sheet nor full-screen clip
  /// over the player (the lyrics and the queue take the artwork away, so
  /// there is nothing to ask then).
  final bool artworkVisible;

  /// The app is in the foreground.
  final bool appResumed;

  /// The music plays.
  final bool playing;

  /// The clip itself is shown in place of the artwork (video mode): it has
  /// the one video decoder.
  final bool clipModeOn;

  /// Wi-Fi or another network that is not counted.
  final bool networkFree;

  /// « Économiser les données » applies now (on, on mobile data).
  final bool savingData;

  /// The app's offline mode.
  final bool offline;

  /// The system's "remove animations".
  final bool reduceMotion;

  /// The phone's battery saver, when known.
  final bool batterySaver;
}

/// Whether the rules allow a loop at all, whatever the player is doing:
/// the setting, the song, the network, the battery, the motion.
bool animatedArtworkAllowed(AnimatedArtworkConditions c) {
  if (c.choice == AnimatedArtworkChoice.never) return false;
  if (!c.songHasVideoId || c.offline || c.clipModeOn) return false;
  if (c.reduceMotion || c.batterySaver) return false;
  // Never while saving data, whatever the choice.
  if (c.savingData) return false;
  if (c.choice == AnimatedArtworkChoice.wifi && !c.networkFree) return false;
  return true;
}

/// What the artwork does under [c]. Anything but [AnimatedArtworkState.run]
/// asks for nothing from the network.
AnimatedArtworkState animatedArtworkState(AnimatedArtworkConditions c) {
  if (!animatedArtworkAllowed(c)) return AnimatedArtworkState.off;
  if (!c.playerSettled || !c.artworkVisible || !c.appResumed) {
    return AnimatedArtworkState.off;
  }
  return c.playing ? AnimatedArtworkState.run : AnimatedArtworkState.hold;
}

/// The part of a clip the artwork loops.
typedef ArtworkLoopWindow = ({Duration start, Duration length});

/// Shortest clip that gets a loop.
const artworkLoopShortestClip = Duration(seconds: 24);

/// How long the loop is asked to be, and the least and the most it may be
/// once cut on the video's own pieces.
const artworkLoopLength = Duration(seconds: 10);
const artworkLoopLeast = Duration(seconds: 8);
const artworkLoopMost = Duration(seconds: 12);

/// The part of a clip of [clipLength] to loop, or null when the clip is
/// too short: [artworkLoopLength] starting at 35 % of the clip, away from
/// the intro (titles, a scene before the music) and from the end credits.
/// When that part touches one of [gaps] (the clip's non-music parts, in
/// seconds), the next start that does not is taken: 45 %, 55 %, 25 %,
/// 65 %; the first choice stays when none is clear.
ArtworkLoopWindow? artworkLoopWindow(
  Duration clipLength, {
  List<({double start, double end})> gaps = const [],
}) {
  if (clipLength < artworkLoopShortestClip) return null;
  final total = clipLength.inMilliseconds;
  final length = artworkLoopLength.inMilliseconds;
  // Not in the last tenth, nor its last five seconds.
  final latest = total - length - (total ~/ 10).clamp(5000, 30000);
  if (latest < 0) return null;

  int startAt(double share) => (total * share).round().clamp(0, latest);
  bool clear(int start) => gaps.every(
    (gap) => gap.end * 1000 <= start || gap.start * 1000 >= start + length,
  );

  final first = startAt(0.35);
  var start = first;
  for (final share in const [0.35, 0.45, 0.55, 0.25, 0.65]) {
    final candidate = startAt(share);
    if (clear(candidate)) {
      start = candidate;
      break;
    }
  }
  return (start: Duration(milliseconds: start), length: artworkLoopLength);
}

/// One piece of a video file (a group of pictures that plays on its own).
typedef ArtworkLoopPiece = ({Duration start, Duration length, int bytes});

/// Which of a video's [pieces] (in order, each starting where the one
/// before ends) make the loop for [window]: from the piece playing at the
/// window's start, as many as it takes to reach [artworkLoopLeast], never
/// past [artworkLoopMost] nor [maxBytes] unless the first piece alone
/// already is. Null when there is nothing to loop (no piece there, a first
/// piece heavier than [maxBytes]). Gives the first index and the count.
({int first, int count})? pickArtworkLoopPieces(
  List<ArtworkLoopPiece> pieces,
  ArtworkLoopWindow window, {
  required int maxBytes,
}) {
  var first = -1;
  for (var i = 0; i < pieces.length; i++) {
    final piece = pieces[i];
    if (piece.length <= Duration.zero) continue;
    if (piece.start + piece.length > window.start) {
      first = i;
      break;
    }
  }
  if (first < 0) return null;
  if (pieces[first].bytes > maxBytes || pieces[first].bytes <= 0) return null;

  var count = 1;
  var length = pieces[first].length;
  var bytes = pieces[first].bytes;
  while (length < artworkLoopLeast && first + count < pieces.length) {
    final next = pieces[first + count];
    if (next.length <= Duration.zero || next.bytes <= 0) break;
    if (length + next.length > artworkLoopMost) break;
    if (bytes + next.bytes > maxBytes) break;
    count++;
    length += next.length;
    bytes += next.bytes;
  }
  return (first: first, count: count);
}
