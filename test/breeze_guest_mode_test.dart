import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/invite/guest_session.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/scrobble/scrobble_binding.dart';
import 'package:musify/ongaku/scrobble/scrobble_queue.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';
import 'package:musify/ongaku/search/search_history.dart';
import 'package:musify/ongaku/stats/monthly_service.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/settings_manager.dart';

Map<String, dynamic> _song(String id) => {
  'ytid': id,
  'title': 'Titre $id',
  'artist': 'Nami',
  'duration': 200,
  'image': 'https://i.ytimg.com/vi/$id/hq.jpg',
};

class _CountingScrobbler extends OndeaScrobbler {
  _CountingScrobbler() : super(store: MemoryScrobbleStore());

  int nowPlayingCalls = 0;
  int scrobbles = 0;

  @override
  bool get active => true;

  @override
  void nowPlaying(ScrobbleTrack track) => nowPlayingCalls++;

  @override
  Future<void> scrobble(ScrobbleTrack track) async => scrobbles++;
}

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('breeze_guest');
    Hive.init(dir.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    await BreezeGuestSession.resetForTests();
    await Hive.box('userNoBackup').clear();
  });

  tearDown(BreezeGuestSession.resetForTests);

  group('timer', () {
    final since = DateTime(2026, 12, 10, 20);

    test('ends after 2 h or 6 h; « Jusqu\'à l\'arrêt » has no time', () {
      expect(
        guestEndsAt(since, GuestLength.twoHours),
        DateTime(2026, 12, 10, 22),
      );
      expect(
        guestEndsAt(since, GuestLength.sixHours),
        DateTime(2026, 12, 11, 2),
      );
      expect(guestEndsAt(since, GuestLength.untilStop), isNull);
      expect(GuestLength.parse(null), GuestLength.sixHours);
    });

    test('a restart within the time keeps it, after the time ends it', () {
      final until = DateTime(2026, 12, 11, 2);
      bool on(DateTime now, {DateTime? end}) =>
          guestStillOnAtStart(since: since, until: end ?? until, now: now);
      expect(on(DateTime(2026, 12, 10, 23)), isTrue);
      expect(on(DateTime(2026, 12, 11, 3)), isFalse);
      // « Jusqu'à l'arrêt »: the next start ends it.
      expect(
        guestStillOnAtStart(since: since, until: null, now: since),
        isFalse,
      );
      // The clock went back before the start.
      expect(on(DateTime(2026, 12, 9)), isFalse);
    });
  });

  group('session', () {
    late DateTime now;
    late List<String> history;
    var restores = 0;

    setUp(() {
      now = DateTime(2026, 12, 10, 20);
      history = ['owner-1', 'owner-2'];
      restores = 0;
      BreezeGuestSession.clock = () => now;
      BreezeGuestSession.keepers = [
        GuestKeeper(
          name: 'history',
          capture: () => List.of(history),
          restore: (value) async {
            restores++;
            history = List<String>.from(value! as List);
          },
        ),
      ];
    });

    test('enter, a guest changes things, exit puts them back', () async {
      await BreezeGuestSession.enter(chosen: GuestLength.twoHours);
      expect(OndeaGuestMode.isGuest, isTrue);
      expect(BreezeGuestSession.until.value, DateTime(2026, 12, 10, 22));
      history.insert(0, 'guest-song');
      await BreezeGuestSession.exit();
      expect(OndeaGuestMode.isGuest, isFalse);
      expect(history, ['owner-1', 'owner-2']);
      expect(restores, 1);
      expect(Hive.box('userNoBackup').get('breezeGuest'), isNull);
    });

    test('nothing changed: nothing is rewritten', () async {
      await BreezeGuestSession.enter();
      await BreezeGuestSession.exit();
      expect(restores, 0);
    });

    test('ends by itself when its time is over', () async {
      await BreezeGuestSession.enter(chosen: GuestLength.twoHours);
      now = DateTime(2026, 12, 10, 21, 59);
      await BreezeGuestSession.check();
      expect(OndeaGuestMode.isGuest, isTrue);
      now = DateTime(2026, 12, 10, 22, 1);
      await BreezeGuestSession.check();
      expect(OndeaGuestMode.isGuest, isFalse);
    });

    test('survives a restart within its time', () async {
      await BreezeGuestSession.enter(chosen: GuestLength.sixHours);
      history.insert(0, 'guest-song');
      // The app is killed and starts again an hour later.
      OndeaGuestMode.active.value = false;
      now = DateTime(2026, 12, 10, 21);
      await BreezeGuestSession.start();
      expect(OndeaGuestMode.isGuest, isTrue);
      expect(BreezeGuestSession.length.value, GuestLength.sixHours);
      await BreezeGuestSession.exit();
      expect(history, ['owner-1', 'owner-2']);
    });

    test('ends at the next start after its time, and puts back', () async {
      await BreezeGuestSession.enter(chosen: GuestLength.twoHours);
      history.insert(0, 'guest-song');
      OndeaGuestMode.active.value = false;
      now = DateTime(2026, 12, 11, 9);
      await BreezeGuestSession.start();
      expect(OndeaGuestMode.isGuest, isFalse);
      expect(history, ['owner-1', 'owner-2']);
    });

    test('« Jusqu\'à l\'arrêt » ends at the next start', () async {
      await BreezeGuestSession.enter(chosen: GuestLength.untilStop);
      expect(BreezeGuestSession.until.value, isNull);
      OndeaGuestMode.active.value = false;
      now = now.add(const Duration(minutes: 10));
      await BreezeGuestSession.start();
      expect(OndeaGuestMode.isGuest, isFalse);
    });
  });

  group('every recorder writes nothing while a guest plays', () {
    test('taste signals', () async {
      await OndeaReco.resetForTests();
      OndeaReco.statsEnabled = () => true;
      OndeaReco.priors = (_) => TastePriors.empty;
      OndeaGuestMode.active.value = true;
      expect(OndeaReco.recording, isFalse);
      OndeaReco.record(
        TasteEvent.play(
          _song('aaaaaaaaaa1'),
          at: DateTime(2026, 12, 10),
          listened: const Duration(seconds: 200),
          duration: const Duration(seconds: 200),
          end: PlayEnd.natural,
        ),
      );
      expect(OndeaReco.store.events, isEmpty);
      OndeaGuestMode.active.value = false;
      expect(OndeaReco.recording, isTrue);
      await OndeaReco.resetForTests();
    });

    test('« Ne plus proposer », « Moins comme ça », blocked artists', () async {
      OndeaFiltres.resetForTests();
      await OndeaReco.resetForTests();
      OndeaGuestMode.active.value = true;
      final song = _song('bbbbbbbbbb1');
      OndeaFiltres.hideSong(song);
      OndeaFiltres.hideArtist('Nami');
      OndeaReco.lessLikeThis(song);
      expect(OndeaFiltres.isSongHidden(song), isFalse);
      expect(OndeaFiltres.isArtistHidden('Nami'), isFalse);
      expect(OndeaReco.store.lessLiked, isEmpty);
      OndeaGuestMode.active.value = false;
      OndeaFiltres.hideSong(song);
      expect(OndeaFiltres.isSongHidden(song), isTrue);
      OndeaFiltres.resetForTests();
      await OndeaReco.resetForTests();
    });

    test('listening statistics and monthly statistics', () async {
      wrappedEnabled.value = true;
      var now = DateTime(2026, 12, 10, 20);
      final stats = ListeningStatsService(now: () => now);
      final monthlyBefore = ondeaMonthlyStats.version;
      OndeaGuestMode.active.value = true;
      final song = _song('cccccccccc1');
      stats
        ..startListeningSession(song)
        ..handlePlayerStateForListeningStats(
          PlayerState(true, ProcessingState.ready),
          currentSong: song,
        );
      now = now.add(const Duration(seconds: 150));
      stats
        ..recordListeningSessionProgress(wasPlaying: true)
        ..recordListening(song, const Duration(seconds: 150))
        ..recordListeningTime(const Duration(seconds: 150));
      expect(stats.monthStats('2026-12')?['totalSeconds'] ?? 0, 0);
      expect(ondeaMonthlyStats.version, monthlyBefore);
      OndeaGuestMode.active.value = false;
      stats.recordListeningTime(const Duration(seconds: 10));
      expect(stats.monthStats('2026-12')?['totalSeconds'], 10);
      await stats.flush();
    });

    test('« Récemment écoutés »', () async {
      userRecentlyPlayed.value = [_song('owner00001')];
      OndeaGuestMode.active.value = true;
      await updateRecentlyPlayed(
        'guest00001',
        songFallback: _song('guest00001'),
      );
      expect(userRecentlyPlayed.value.map((s) => s['ytid']), ['owner00001']);
      OndeaGuestMode.active.value = false;
      await updateRecentlyPlayed(
        'owner00002',
        songFallback: _song('owner00002'),
      );
      expect(userRecentlyPlayed.value.first['ytid'], 'owner00002');
    });

    test('search history', () {
      searchHistoryNotifier.value = ['jazz'];
      OndeaGuestMode.active.value = true;
      rememberSearch('reggaeton');
      expect(searchHistoryNotifier.value, ['jazz']);
      OndeaGuestMode.active.value = false;
      rememberSearch('piano');
      expect(searchHistoryNotifier.value, ['piano', 'jazz']);
    });

    test('recent radios', () {
      ondeaRadioRecents.value = ['owner-radio'];
      OndeaGuestMode.active.value = true;
      ondeaRememberRecentRadio('guest-radio');
      expect(ondeaRadioRecents.value, ['owner-radio']);
      OndeaGuestMode.active.value = false;
      ondeaRememberRecentRadio('other');
      expect(ondeaRadioRecents.value.first, 'other');
    });

    test('scrobbling (ListenBrainz, Last.fm)', () async {
      final items = StreamController<MediaItem?>.broadcast();
      final states = StreamController<PlayerState>.broadcast();
      var now = DateTime(2026, 12, 10, 20);
      final scrobbler = _CountingScrobbler();
      const item = MediaItem(
        id: 'q1',
        title: 'Titre',
        artist: 'Nami',
        duration: Duration(minutes: 3),
        extras: {'ytid': 'dddddddddd1'},
      );
      final binding = OndeaScrobbleBinding(
        items: items.stream,
        states: states.stream,
        currentItem: () => item,
        speed: () => 1,
        scrobbler: scrobbler,
        clock: () => now,
      );
      addTearDown(() {
        binding.dispose();
        items.close();
        states.close();
      });
      OndeaGuestMode.active.value = true;
      items.add(item);
      states.add(PlayerState(true, ProcessingState.ready));
      await Future<void>.delayed(Duration.zero);
      now = now.add(const Duration(minutes: 3));
      states.add(PlayerState(false, ProcessingState.completed));
      await Future<void>.delayed(Duration.zero);
      expect(scrobbler.nowPlayingCalls, 0);
      expect(scrobbler.scrobbles, 0);

      OndeaGuestMode.active.value = false;
      items.add(item);
      states.add(PlayerState(true, ProcessingState.ready));
      await Future<void>.delayed(Duration.zero);
      now = now.add(const Duration(minutes: 3));
      states.add(PlayerState(false, ProcessingState.completed));
      await Future<void>.delayed(Duration.zero);
      expect(scrobbler.scrobbles, 1);
    });
  });
}
