/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/constants/clients.dart' show streamPlaybackHeaders;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/dj/dj_decks.dart';
import 'package:musify/ongaku/dj/dj_mix.dart';
import 'package:musify/ongaku/dj/dj_plan.dart';
import 'package:musify/ongaku/lecteur/player_fader.dart';
import 'package:musify/ongaku/lecteur/smart_sleep.dart';
import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/sound/music_bounds.dart';
import 'package:musify/ongaku/sound/playback_effects.dart';
import 'package:musify/ongaku/sound/player_bridge.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart'
    show fetchSongStreamUrl, getOfflineSongByYtid;
import 'package:musify/services/settings_manager.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

/// "Mode doux": songs that end on their own fade into the next one.
///
/// Musify's player and queue stay in charge. Near the end, a second player
/// loads the ending song; a few seconds before the fade it carries on the
/// ending song while Musify moves, muted, to the next one. The next song
/// is thus loaded before the fade: at the fade point it goes back to its
/// start and the two volumes cross, with no gap if the network is slow.

/// Seconds the next song gets to load before the fade (finding its stream
/// can take a few seconds on a slow network).
const _lead = Duration(seconds: 8);

class OngakuCrossfade {
  OngakuCrossfade._();

  static MusifyAudioHandler? _handler;
  static AudioPlayer? _ghost;
  static String? _preparedFor;
  static bool _fading = false;

  /// Musify is switching to the next song: its player may stop briefly.
  static bool _switching = false;
  static double _base = 1;

  /// Usual loudness of the current song, and since when it has been well
  /// below it (Auto: the song is fading out on its own).
  static double? _typicalLoudness;
  static DateTime? _quietSince;
  static String? _loudnessFor;

  /// The fade in progress, 0 to 1, for the player's indicator.
  static final progress = ValueNotifier<double?>(null);

  /// Ondéa: where the music of each song really starts and ends, measured
  /// on the end of the song playing and the start of the next one
  /// (smart transitions). Keyed by media id.
  static final _tails = <String, MusicBounds?>{};
  static final _heads = <String, MusicBounds?>{};
  static final _measuring = <String>{};

  /// Breeze 2.2: a fade between two songs is running (the pause and
  /// resume fades leave the gain alone meanwhile).
  static bool get busy => _fading;

  static void start(MusifyAudioHandler handler) {
    if (_handler != null) return;
    _handler = handler;
    handler.audioPlayer.positionStream.listen(_onPosition);
    handler.audioPlayer.playingStream.listen((playing) {
      if (!playing && _fading && !_switching) _abort();
    });
  }

  static AudioPlayer get _main => _handler!.audioPlayer;

  /// The song after the current one in Musify's queue, if any.
  static MediaItem? _nextItem() {
    final handler = _handler!;
    final current = handler.mediaItem.valueOrNull;
    final queue = handler.queue.valueOrNull ?? const <MediaItem>[];
    if (current == null || queue.isEmpty) return null;
    final index = queue.indexWhere((item) => item.id == current.id);
    if (index < 0) return null;
    if (index + 1 < queue.length) return queue[index + 1];
    return repeatNotifier.value == AudioServiceRepeatMode.all
        ? queue.first
        : null;
  }

  /// Seconds of fade between [current] and [next] (0: no fade).
  static double _fadeLength(
    MediaItem current,
    MediaItem next,
    Duration length,
  ) {
    final seconds = length.inMilliseconds / 1000;
    // Ondéa: Enchaînement off still joins the songs without a hole: the
    // end of the song plays on to its last moment while the next one is
    // already loaded, with a quarter of a second between them.
    if (_seamless) return _joint;
    if (crossfadeMode.value == CrossfadeMode.manual) {
      return math.min(crossfadeSeconds.value, seconds / 4);
    }
    // Auto: long enough for the two songs to really mix.
    if (seconds < 90) return 4;
    return 8;
  }

  /// Enchaînement off: only the short joint between songs.
  static bool get _seamless => crossfadeMode.value == CrossfadeMode.off;

  /// Breeze 3.0: Auto, or « Mix DJ » (Auto when it cannot beat-match).
  static bool get _auto =>
      crossfadeMode.value == CrossfadeMode.auto ||
      crossfadeMode.value == CrossfadeMode.dj;

  /// The id the mix measures a song by.
  static String _songId(MediaItem item) =>
      item.extras?['ytid']?.toString() ?? item.id;

  static DjSongRef _djRef(MediaItem item) => DjSongRef(
    id: _songId(item),
    title: item.extras?['ondeaRawTitle']?.toString() ?? item.title,
    album: item.album ?? '',
    artist: item.extras?['ondeaRawArtist']?.toString() ?? item.artist ?? '',
    length: item.duration,
    isLive: item.extras?['isLive'] == true,
  );

  /// The ghost player's effects (its equalizer, for the bass swap).
  static ExtraPlayerEffects? _ghostEffects;

  /// Seconds the songs overlap when Enchaînement is off.
  static const _joint = 0.25;

  /// How early the next song is loaded: Musify's player shows it from
  /// then, so the joint keeps it short.
  static Duration get _leadTime =>
      _seamless ? const Duration(milliseconds: 2500) : _lead;

  static bool _eligible() {
    final handler = _handler!;
    if (handler.sleepTimerEndOfSong) return false;
    // Breeze 2.2: the sleep timer ends soon, its own fade goes alone.
    if (OndeaSmartSleep.blocksCrossfade) return false;
    if (repeatNotifier.value == AudioServiceRepeatMode.one) return false;
    final item = handler.mediaItem.valueOrNull;
    if (item == null || item.extras?['isLive'] == true) return false;
    // Songs with skipped segments (SponsorBlock) are left as they are.
    return _main.audioSource is UriAudioSource && _main.sequence.length == 1;
  }

  static void _onPosition(Duration position) {
    final handler = _handler;
    if (handler == null || _fading || !_main.playing) return;
    final length = _main.duration;
    if (length == null || length < const Duration(seconds: 30)) return;
    if (!_eligible()) return;
    final current = handler.mediaItem.valueOrNull!;
    final next = _nextItem();
    if (next == null) return;
    var fade = _fadeLength(current, next, length);
    if (fade <= 0) return;

    // Ondéa: fade on the music, not on the silence after it, and start the
    // next song on its first sound.
    final smart = smartTransitions.value && !_seamless;
    // Breeze 3.0: « Mix DJ » measures the two songs itself (tempo, beats
    // and where the music is), once (lib/ongaku/dj/).
    final djOn = OndeaDjMix.on;
    if (length - position <= const Duration(seconds: 90)) {
      if (djOn) {
        _prepareDj(current, next, length);
      } else if (smart) {
        _measure(current, next, length);
      }
    }
    final plan = planCrossfade(
      length: length,
      fadeSeconds: fade,
      auto: _auto,
      current: smart
          ? _tails[current.id] ?? OndeaDjMix.tailBounds(_songId(current))
          : null,
      next: smart
          ? _heads[next.id] ?? OndeaDjMix.headBounds(_songId(next))
          : null,
    );
    // Breeze 3.0: two songs whose beats can be matched.
    final dj = djOn
        ? OndeaDjMix.transitionFor(_songId(current), _songId(next))
        : null;
    fade = dj != null
        ? (dj.mixEnd - dj.fadeAt).inMilliseconds / 1000
        : plan.seconds;
    final musicEnd = dj?.mixEnd ?? plan.fadeEnd;
    final remaining = musicEnd - position;
    final fadeAt = dj?.fadeAt ?? plan.fadeAt;
    final nextStart = dj?.inStart ?? plan.nextStart;

    // Auto: a song that is already fading out starts the transition there.
    if (_auto && dj == null) {
      final level = OngakuSoundEngine.loudness.value;
      if (_loudnessFor != current.id) {
        _loudnessFor = current.id;
        _typicalLoudness = null;
        _quietSince = null;
      }
      final typical = _typicalLoudness;
      if (level != null) {
        if (remaining > const Duration(seconds: 25)) {
          // The usual level, not the loudest moment: a single peak made
          // every outro look quiet and the fade start too early.
          _typicalLoudness = typical == null
              ? level
              : typical * 0.98 + level * 0.02;
        } else if (remaining > Duration(milliseconds: (fade * 1000).round()) &&
            typical != null &&
            level < typical - 12 &&
            _preparedFor == current.id) {
          // Quiet for two seconds in a row, not a short break.
          final since = _quietSince ??= DateTime.now();
          if (DateTime.now().difference(since) >= const Duration(seconds: 2)) {
            fade = math.min(10, remaining.inMilliseconds / 1000);
            unawaited(
              _begin(fade, position, fadeEnd: musicEnd, nextStart: nextStart),
            );
            return;
          }
        } else {
          _quietSince = null;
        }
      }
    }

    // Load the ending song in the second player a bit before.
    final prepareFrom = _auto
        ? const Duration(seconds: 32)
        : Duration(milliseconds: (fade * 1000).round()) +
              _leadTime +
              _leadTime +
              const Duration(seconds: 2);
    if (remaining <= prepareFrom && _preparedFor != current.id) {
      _preparedFor = current.id;
      unawaited(_prepare(fadeAt - _leadTime));
    }
    // The next song starts loading a few seconds before the fade.
    if (position >= fadeAt - _leadTime &&
        _ghost != null &&
        _preparedFor == current.id) {
      unawaited(
        _begin(
          fade,
          position,
          fadeAt: fadeAt,
          fadeEnd: musicEnd,
          nextStart: nextStart,
          dj: dj,
        ),
      );
    }
  }

  /// Breeze 3.0: « Mix DJ » measures the end of [current] and the start
  /// of [next] (once; nothing for radios, podcasts, live recordings...).
  static void _prepareDj(MediaItem current, MediaItem next, Duration length) {
    unawaited(
      OndeaDjMix.prepare(
        current: _djRef(current),
        next: _djRef(next),
        currentLength: length,
        tailSource: () async {
          final source = _main.audioSource;
          return source is UriAudioSource
              ? (source.uri.toString(), source.headers)
              : null;
        },
        headSource: () => _sourceOf(next),
      ),
    );
  }

  /// Measures, once, the end of [current] and the start of [next].
  static void _measure(MediaItem current, MediaItem next, Duration length) {
    if (!_tails.containsKey(current.id) && _measuring.add('t${current.id}')) {
      final source = _main.audioSource;
      if (source is UriAudioSource) {
        unawaited(
          _envelope(source.uri.toString(), source.headers, tail: true).then((
            tail,
          ) {
            _remember(
              _tails,
              current.id,
              tail == null
                  ? null
                  : MusicBounds.measure(tail: tail, length: length),
            );
            _measuring.remove('t${current.id}');
          }),
        );
      }
    }
    if (!_heads.containsKey(next.id) && _measuring.add('h${next.id}')) {
      unawaited(
        _sourceOf(next)
            .then(
              (found) => found == null
                  ? null
                  : _envelope(found.$1, found.$2, tail: false),
            )
            .then((head) {
              _remember(
                _heads,
                next.id,
                head == null
                    ? null
                    : MusicBounds.measure(
                        head: head,
                        length: next.duration ?? const Duration(minutes: 3),
                      ),
              );
              _measuring.remove('h${next.id}');
            }),
      );
    }
  }

  static Future<AudioEnvelope?> _envelope(
    String source,
    Map<String, String>? headers, {
    required bool tail,
  }) async {
    try {
      return await OndeaPlayerBridge.envelope(
        source,
        headers: headers,
        tail: tail,
        span: tail ? const Duration(seconds: 30) : const Duration(seconds: 12),
      );
    } catch (e) {
      logger.log('Breeze crossfade: measure failed', error: e);
      return null;
    }
  }

  /// Where the next song will play from: its file, or its stream (Musify
  /// has usually resolved it in advance).
  static Future<(String, Map<String, String>?)?> _sourceOf(
    MediaItem item,
  ) async {
    final ytid = item.extras?['ytid']?.toString();
    if (ytid == null || ytid.isEmpty || item.extras?['isLive'] == true) {
      return null;
    }
    final localPath = item.extras?['audioPath']?.toString();
    if (isLocalSongId(ytid)) {
      return localPath == null || localPath.isEmpty ? null : (localPath, null);
    }
    final offline = getOfflineSongByYtid(ytid)['audioPath']?.toString();
    if (offline != null && offline.isNotEmpty) return (offline, null);
    if (offlineMode.value) return null;
    final url = await fetchSongStreamUrl(
      ytid,
      false,
    ).timeout(const Duration(seconds: 10), onTimeout: () => null);
    if (url == null || url.isEmpty) return null;
    // Breeze 2.1: songs of a server keep their own headers (plain HTTP
    // through the 127.0.0.1 proxy, none over HTTPS).
    if (isOndeaSourceId(ytid)) {
      final uri = Uri.tryParse(url);
      if (uri == null) return null;
      return (url, ondeaSourceStreamHeaders({'ytid': ytid}, uri));
    }
    return (url, streamPlaybackHeaders(ytid));
  }

  static void _remember(
    Map<String, MusicBounds?> cache,
    String id,
    MusicBounds? bounds,
  ) {
    if (cache.length >= 64) cache.remove(cache.keys.first);
    cache[id] = bounds;
  }

  static Future<void> _prepare(Duration at, {bool withEqualizer = true}) async {
    await _disposeGhost();
    final source = _main.audioSource;
    if (source is! UriAudioSource) return;
    try {
      // Ondéa: the same effects as Musify's player (even volume, its
      // equalizer, skipped silences), so the ending song sounds the same.
      final effects = OndeaPlaybackEffects.forExtraPlayer(
        withEqualizer: withEqualizer,
      );
      _ghostEffects = effects;
      final ghost = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        audioPipeline: effects?.pipeline,
      );
      _ghost = ghost;
      await ghost.setAudioSource(
        AudioSource.uri(source.uri, headers: source.headers),
        initialPosition: at,
      );
      await OndeaPlaybackEffects.mirrorOn(ghost, effects, from: _main);
      // The calibrated sound applies to the ending song too.
      ghost.androidAudioSessionIdStream
          .where((id) => id != null)
          .first
          .then((id) => OngakuSound.attachExtra(id!))
          .ignore();
    } catch (e) {
      if (withEqualizer) {
        // Once more without the equalizer, whose native part can be
        // missing (the transition matters more than the equalizer).
        await _disposeGhost();
        return _prepare(at, withEqualizer: false);
      }
      logger.log('Breeze crossfade: prepare failed', error: e);
      await _disposeGhost();
    }
  }

  /// Hands the ending song to the second player and moves Musify to the
  /// next song; the volumes cross from [fadeAt] (now when null), once the
  /// next song is ready.
  static Future<void> _begin(
    double fadeSeconds,
    Duration position, {
    Duration? fadeAt,
    Duration? fadeEnd,
    Duration nextStart = Duration.zero,
    DjTransition? dj,
  }) async {
    final ghost = _ghost;
    if (ghost == null || _fading) return;
    _fading = true;
    _switching = true;
    // Breeze 3.0: the user's speed, kept around the mix's stretch.
    final speed = _main.speed;
    // Breeze 2.2: the gain the user had, should a pause or resume fade
    // hold it lower right now.
    final base = OndeaPlayerFader.handBack(_main);
    _base = base;
    try {
      // Ondéa: hand the ending song over without a hole. The second player
      // starts silent, is lined up on Musify's player once it really plays,
      // then the two (same song, same place) cross in a fraction of a
      // second. Muting Musify's player at once left the time the second
      // one takes to start as a short cut.
      await _handOver(ghost, base);
      await _handler!.skipToNext();

      // Breeze 3.0: « Mix DJ »: the two songs on the same beats.
      if (dj != null && await _mixDj(ghost, dj, base, speed)) return;

      // The ending song fades out on its own clock, from the fade point to
      // its last second, so it never stops short even if the next song is
      // late. The next song fades in from the moment it really plays,
      // restarted from its top: the two overlap for the whole fade.
      final total = (fadeSeconds * 1000).round();
      // Ondéa: the ending song is silent from the end of its music.
      final end =
          fadeEnd ??
          ghost.duration ??
          (position + Duration(milliseconds: total));
      final outFrom = fadeAt ?? position;
      final outLength = math.max(1, (end - outFrom).inMilliseconds);
      final started = DateTime.now();
      DateTime? nextPlaying;
      final shown = !_seamless;
      if (shown) progress.value = 0;
      while (_fading) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ghostDone =
            ghost.processingState == ProcessingState.completed ||
            ghost.position >= end;
        final atFade = ghost.position >= outFrom;
        if (nextPlaying == null &&
            (atFade || ghostDone) &&
            _main.playing &&
            _main.processingState == ProcessingState.ready) {
          // Ondéa: from its first sound when it opens on silence.
          if ((_main.position - nextStart).abs() >
              const Duration(milliseconds: 300)) {
            await _main.seek(nextStart);
            // Ondéa: the fade-in starts once the next song really sounds
            // again after the seek (it buffers again), not before: the
            // first fraction of it no longer comes in at full level.
            await _untilRunning(_main);
          }
          nextPlaying = DateTime.now();
          _switching = false;
        }
        final out = ghostDone
            ? 1.0
            : ((ghost.position - outFrom).inMilliseconds / outLength).clamp(
                0.0,
                1.0,
              );
        final elapsed = nextPlaying == null
            ? 0
            : DateTime.now().difference(nextPlaying).inMilliseconds;
        final into = (elapsed / total).clamp(0.0, 1.0);
        if (shown) progress.value = into;
        await ghost.setVolume(base * ongakuFadeOut(out));
        await _main.setVolume(base * ongakuFadeIn(into));
        final waited = DateTime.now().difference(started).inMilliseconds;
        if ((into >= 1 && (out >= 1 || ghostDone)) ||
            waited > total + _leadTime.inMilliseconds + 20000) {
          break;
        }
      }
      await _main.setVolume(base);
    } catch (e) {
      logger.log('Breeze crossfade failed', error: e);
      await _main.setVolume(base);
    } finally {
      _fading = false;
      _switching = false;
      progress.value = null;
      await _disposeGhost();
    }
  }

  /// Breeze 3.0: the beat-matched transition (lib/ongaku/dj/). False when
  /// the next song was not ready in time: the usual fade goes on.
  static Future<bool> _mixDj(
    AudioPlayer ghost,
    DjTransition dj,
    double base,
    double speed,
  ) async {
    final equalizer = _ghostEffects?.equalizer;
    final handler = _handler!;
    // A skip during the mix: the next song is no longer this one.
    final next = handler.mediaItem.valueOrNull?.id;
    final handled = await OndeaDjMix.mix(
      out: JustAudioDjDeck(
        ghost,
        equalizer: equalizer == null
            ? null
            : () => equalizer.parameters.then<AndroidEqualizerParameters?>(
                (p) => p,
              ),
      ),
      into: _DjMainDeck(_main, handler.getEqualizerParameters, () {
        _switching = false;
      }),
      plan: dj,
      volume: base,
      speed: speed,
      cancelled: () => !_fading || handler.mediaItem.valueOrNull?.id != next,
      onProgress: (p) => progress.value = p,
    );
    if (!handled) {
      // Back to the usual fade, at the user's speed.
      await _main.setSpeed(speed);
    }
    return handled;
  }

  static Future<void> _handOver(AudioPlayer ghost, double base) async {
    await ghost.setVolume(0);
    if ((ghost.position - _main.position).abs() >
        const Duration(milliseconds: 40)) {
      await ghost.seek(_main.position + const Duration(milliseconds: 80));
    }
    unawaited(ghost.play());
    await _untilRunning(ghost);
    // Started late or early: line it up once more, still silent.
    final gap = _main.position - ghost.position;
    if (gap.abs() > const Duration(milliseconds: 40)) {
      await ghost.seek(_main.position + const Duration(milliseconds: 60));
      await _untilRunning(ghost);
    }
    // Ondéa: the two copies play the same music, so their sound adds up
    // like one: a linear cross keeps the level even (the equal power cross
    // made a small bump), and a short one leaves no time to hear the few
    // milliseconds between them.
    const steps = 4;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      await ghost.setVolume(base * t);
      await _main.setVolume(base * (1 - t));
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    await _main.setVolume(0);
    await ghost.setVolume(base);
  }

  /// Until [player] really plays (its clock moves), at most 1.5 s.
  static Future<void> _untilRunning(AudioPlayer player) async {
    final from = player.position;
    for (var i = 0; i < 75; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (player.playing &&
          player.processingState == ProcessingState.ready &&
          player.position - from > const Duration(milliseconds: 30)) {
        return;
      }
    }
  }

  /// Paused or skipped during a fade: stop the ending song, full volume.
  static void _abort() {
    _fading = false;
    unawaited(_main.setVolume(_base));
    unawaited(_disposeGhost());
  }

  static Future<void> _disposeGhost() async {
    final ghost = _ghost;
    _ghost = null;
    _ghostEffects = null;
    if (ghost == null) return;
    final session = ghost.androidAudioSessionId;
    try {
      await ghost.stop();
      await ghost.dispose();
      if (session != null) await OngakuSound.detachExtra(session);
    } catch (_) {}
  }
}

/// Breeze 3.0: Musify's player in the mix; tells the crossfade once it
/// plays the next song (a pause from then stops the mix).
class _DjMainDeck extends JustAudioDjDeck {
  _DjMainDeck(
    super.player,
    Future<AndroidEqualizerParameters?> Function() eq,
    this.onRunning,
  ) : super(equalizer: eq);

  final void Function() onRunning;
  bool _told = false;

  @override
  bool get running {
    final value = super.running;
    if (value && !_told) {
      _told = true;
      onRunning();
    }
    return value;
  }
}

/// Volume of the ending song along its fade (0 to 1): equal power, so the
/// mix keeps the same loudness, with a soft start.
double ongakuFadeOut(double t) {
  final u = t.clamp(0.0, 1.0);
  return math.cos(u * u * (3 - 2 * u) * math.pi / 2);
}

/// Volume of the next song along its fade (0 to 1): rises early, so both
/// songs are clearly heard together in the middle.
double ongakuFadeIn(double t) {
  final u = t.clamp(0.0, 1.0);
  return math.sin(u * math.pi / 2);
}
