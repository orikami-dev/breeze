import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/decouverte/sorties_checker.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';

const _a = (id: 'UCartistA', name: 'Artiste A');
const _b = (id: 'UCartistB', name: 'Artiste B');

Map<String, dynamic> _page(String id, {String? year = '2026'}) => {
  'ytid': id,
  'title': 'Titre $id',
  'year': ?year,
  'releaseType': 'Single',
  'image': 'https://lh3.googleusercontent.com/$id',
};

class _FakeFetcher extends SortiesFetcher {
  _FakeFetcher(this.pages);

  final Map<String, Object?> pages;
  final asked = <String>[];

  @override
  Future<List?> releasesOf(FollowedArtist artist) async {
    asked.add(artist.id);
    final page = pages[artist.id];
    if (page is Exception) throw page;
    if (page is Completer<List?>) return page.future;
    return page as List?;
  }
}

void main() {
  final now = DateTime(2026, 12, 10, 9);

  group('followed artists', () {
    test('keeps artists only, once, with safe ids', () {
      final artists = followedArtistsFrom([
        {'ytid': 'UCa', 'title': 'A', 'isArtist': true},
        {'ytid': 'UCa', 'title': 'A again', 'isArtist': true},
        {'ytid': 'PLplaylist', 'title': 'Playlist'},
        {'ytid': 'UCb', 'title': 'B', 'source': 'youtube-artist'},
        {'ytid': '../bad', 'title': 'Bad', 'isArtist': true},
        'junk',
      ]);
      expect(artists.map((a) => a.id), ['UCa', 'UCb']);
    });

    test('rotates when more than the cap', () {
      final all = [for (var i = 0; i < 5; i++) (id: 'UC$i', name: '$i')];
      final first = artistsToCheck(all, offset: 0, limit: 2);
      expect(first.artists.map((a) => a.id), ['UC0', 'UC1']);
      expect(first.nextOffset, 2);
      final wrap = artistsToCheck(all, offset: 4, limit: 2);
      expect(wrap.artists.map((a) => a.id), ['UC4', 'UC0']);
      expect(wrap.nextOffset, 1);
      expect(artistsToCheck(all, offset: 3, limit: 10).nextOffset, 0);
    });

    test('checks at most every 12 hours', () {
      expect(shouldCheckSorties(lastCheck: null, now: now), isTrue);
      expect(
        shouldCheckSorties(
          lastCheck: now.subtract(const Duration(hours: 11)),
          now: now,
        ),
        isFalse,
      );
      expect(
        shouldCheckSorties(
          lastCheck: now.subtract(const Duration(hours: 12)),
          now: now,
        ),
        isTrue,
      );
      expect(
        shouldCheckSorties(
          lastCheck: now.add(const Duration(days: 1)),
          now: now,
        ),
        isTrue,
      );
    });
  });

  group('diff', () {
    SortieRelease r(String id, {int? year = 2026}) => SortieRelease(
      id: id,
      title: id,
      artist: 'A',
      artistId: 'UCa',
      foundAt: now,
      year: year,
    );

    test('first check only records', () {
      final diff = diffArtistReleases(
        seen: null,
        fetched: [r('MPREb_1'), r('MPREb_2')],
        now: now,
      );
      expect(diff.fresh, isEmpty);
      expect(diff.seen, ['MPREb_1', 'MPREb_2']);
    });

    test('new ids are fresh, old years are not, seen ids kept', () {
      final diff = diffArtistReleases(
        seen: ['MPREb_1', 'MPREb_gone'],
        fetched: [
          r('MPREb_new'),
          r('MPREb_1'),
          r('MPREb_old', year: 2019),
          r('MPREb_noyear', year: null),
          r('MPREb_new'),
        ],
        now: now,
      );
      expect(diff.fresh.map((x) => x.id), ['MPREb_new', 'MPREb_noyear']);
      expect(diff.seen, [
        'MPREb_new',
        'MPREb_1',
        'MPREb_old',
        'MPREb_noyear',
        'MPREb_gone',
      ]);
    });

    test('seen list is capped', () {
      final diff = diffArtistReleases(
        seen: [for (var i = 0; i < 10; i++) 'MPREb_s$i'],
        fetched: [r('MPREb_x')],
        now: now,
        keep: 4,
      );
      expect(diff.seen, ['MPREb_x', 'MPREb_s0', 'MPREb_s1', 'MPREb_s2']);
    });

    test('merge: newest first, no duplicates, capped', () {
      final old = SortieRelease(
        id: 'MPREb_old',
        title: 'old',
        artist: 'A',
        artistId: 'UCa',
        foundAt: now.subtract(const Duration(days: 3)),
      );
      final merged = mergeSorties(
        [old, r('MPREb_a')],
        [r('MPREb_a'), r('MPREb_b')],
        keep: 2,
      );
      expect(merged.map((x) => x.id), ['MPREb_a', 'MPREb_b']);
    });
  });

  group('state', () {
    test('round trip and bad data', () {
      final state = SortiesState(
        seen: {
          'UCa': ['MPREb_1'],
        },
        releases: [
          SortieRelease(
            id: 'MPREb_1',
            title: 'T',
            artist: 'A',
            artistId: 'UCa',
            foundAt: now,
            image: 'https://x.y/z.jpg',
            year: 2026,
            type: 'Album',
          ),
        ],
        lastCheck: now,
        offset: 3,
      );
      final back = SortiesState.fromJson(state.toJson());
      expect(back.seen, state.seen);
      expect(back.releases.single.image, 'https://x.y/z.jpg');
      expect(back.lastCheck, now);
      expect(back.offset, 3);
      expect(back.unopened, 1);
      expect(back.opened('MPREb_1').unopened, 0);

      final bad = SortiesState.fromJson({
        'v': 1,
        'seen': {
          '../x': ['a'],
          'UCa': ['ok', 3, '<script>'],
        },
        'releases': [
          {'id': 'MPREb_1', 'title': 'T', 'artistId': 'UCa', 'foundAt': 1},
          {'id': 'MPREb_2', 'title': 'T', 'artistId': 'UCa'},
          {
            'id': 'MPREb_3',
            'title': 'T',
            'artistId': 'UCa',
            'foundAt': 1,
            'image': 'http://insecure/x.jpg',
          },
        ],
        'offset': -4,
      });
      expect(bad.seen, {
        'UCa': ['ok'],
      });
      expect(bad.releases.map((r) => r.id), ['MPREb_1', 'MPREb_3']);
      expect(bad.releases.last.image, isNull);
      expect(bad.offset, 0);
      expect(SortiesState.fromJson('junk').releases, isEmpty);
    });
  });

  group('notifications', () {
    SortieRelease r(String id, String artist) => SortieRelease(
      id: id,
      title: 'T$id',
      artist: artist,
      artistId: 'UCa',
      foundAt: now,
    );

    String single(String t, String a) => 'Nouveau : $t de $a';
    String several(int n) => '$n nouvelles sorties';
    String detail(SortieRelease r) => r.type ?? '';

    test('one release: one notification, no summary', () {
      final plan = planSortieNotices(
        [r('MPREb_1', 'A')],
        single: single,
        several: several,
        detail: detail,
      );
      expect(plan.items.single.title, 'Nouveau : TMPREb_1 de A');
      expect(plan.items.single.payload, 'MPREb_1');
      expect(plan.summary, isNull);
    });

    test('several: grouped with a summary, capped', () {
      final plan = planSortieNotices(
        [for (var i = 0; i < 7; i++) r('MPREb_$i', i.isEven ? 'A' : 'B')],
        single: single,
        several: several,
        detail: detail,
        max: 3,
      );
      expect(plan.items, hasLength(3));
      expect(plan.summary!.title, '7 nouvelles sorties');
      expect(plan.summary!.body, 'A, B');
      expect(plan.items.map((n) => n.id).toSet(), hasLength(3));
      expect(
        plan.items.map((n) => n.id),
        isNot(contains(sortiesSummaryNotificationId)),
      );
    });

    test('nothing: nothing', () {
      final plan = planSortieNotices(
        const [],
        single: single,
        several: several,
        detail: detail,
      );
      expect(plan.items, isEmpty);
      expect(plan.summary, isNull);
    });
  });

  group('checker', () {
    test('first pass records, second finds the new release', () async {
      final fetcher = _FakeFetcher({
        _a.id: [_page('MPREb_a1'), _page('MPREb_a2')],
        _b.id: [_page('MPREb_b1')],
      });
      final first = await checkSorties(
        followed: [_a, _b],
        state: const SortiesState(),
        fetcher: fetcher,
        now: now,
      );
      expect(first.fresh, isEmpty);
      expect(first.checked, 2);
      expect(first.state.seen.keys, {_a.id, _b.id});
      expect(first.state.lastCheck, now);

      fetcher.pages[_a.id] = [_page('MPREb_a3'), _page('MPREb_a1')];
      final later = now.add(const Duration(hours: 13));
      final second = await checkSorties(
        followed: [_a, _b],
        state: first.state,
        fetcher: fetcher,
        now: later,
      );
      expect(second.fresh.map((r) => r.id), ['MPREb_a3']);
      expect(second.fresh.single.artist, 'Artiste A');
      expect(second.fresh.single.artistId, _a.id);
      expect(second.state.releases.map((r) => r.id), ['MPREb_a3']);
      expect(second.state.unopened, 1);
    });

    test('failures and empty pages keep what was seen', () async {
      final state = SortiesState(
        seen: {
          _a.id: ['MPREb_a1'],
          _b.id: ['MPREb_b1'],
          'UCunfollowed': ['MPREb_z'],
        },
      );
      final result = await checkSorties(
        followed: [_a, _b],
        state: state,
        fetcher: _FakeFetcher({_a.id: Exception('network'), _b.id: <Map>[]}),
        now: now,
      );
      expect(result.fresh, isEmpty);
      expect(result.checked, 0);
      expect(result.state.seen, {
        _a.id: ['MPREb_a1'],
        _b.id: ['MPREb_b1'],
      });
    });

    test('a slow artist times out, the others still count', () async {
      final slow = Completer<List?>();
      final result = await checkSorties(
        followed: [_a, _b],
        state: SortiesState(seen: {_a.id: const [], _b.id: const []}),
        fetcher: _FakeFetcher({
          _a.id: slow,
          _b.id: [_page('MPREb_b9')],
        }),
        now: now,
        artistTimeout: const Duration(milliseconds: 50),
      );
      expect(result.fresh.map((r) => r.id), ['MPREb_b9']);
      // Late answer after the pass: ignored.
      slow.complete([_page('MPREb_late')]);
      await Future<void>.delayed(Duration.zero);
      expect(result.state.seen[_a.id], isEmpty);
    });

    test('stops when told to', () async {
      final fetcher = _FakeFetcher({
        _a.id: [_page('MPREb_a1')],
      });
      final result = await checkSorties(
        followed: [_a],
        state: const SortiesState(),
        fetcher: fetcher,
        now: now,
        canContinue: () => false,
      );
      expect(fetcher.asked, isEmpty);
      expect(result.checked, 0);
    });

    test('more than the cap: the next pass goes on', () async {
      final many = [
        for (var i = 0; i < sortiesArtistsPerCheck + 20; i++)
          (id: 'UCmany$i', name: 'n$i'),
      ];
      final fetcher = _FakeFetcher({});
      final result = await checkSorties(
        followed: many,
        state: const SortiesState(),
        fetcher: fetcher,
        now: now,
        parallel: 10,
      );
      expect(fetcher.asked, hasLength(sortiesArtistsPerCheck));
      expect(result.state.offset, sortiesArtistsPerCheck);
    });
  });
}
