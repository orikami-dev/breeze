import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/decouverte/travel_planner.dart';

Map<String, dynamic> _s(String id, {int duration = 240}) => {
  'ytid': id,
  'title': 'T $id',
  'artist': 'A',
  'duration': duration,
};

void main() {
  // 1 000 000 bytes per song in most tests.
  int fixed(Map song, String quality) =>
      song['size'] is int ? song['size'] as int : 1000000;

  final groups = [
    TravelGroup(
      source: TravelSource.liked,
      songs: [_s('l1'), _s('l2'), _s('dup')],
    ),
    TravelGroup(
      source: TravelSource.dailyMix,
      songs: [_s('dup'), _s('m1'), _s('local_x'), _s('src:jf:9')],
    ),
    TravelGroup(source: TravelSource.homeMixes, songs: [_s('h1')]),
    TravelGroup(source: TravelSource.mostPlayed, songs: [_s('p1')]),
    TravelGroup(
      source: TravelSource.playlist,
      id: 'pl1',
      title: 'Route',
      songs: [_s('r1'), _s('l1')],
    ),
  ];
  final all = {for (final g in groups) g.key};

  test('order, no duplicates, only downloadable songs', () {
    final plan = planTravel(
      groups: groups,
      enabled: all,
      isDownloaded: (_) => false,
      budget: 100000000,
      quality: 'high',
      estimate: fixed,
    );
    expect(plan.songs.map((s) => s['ytid']), [
      'l1',
      'l2',
      'dup',
      'm1',
      'h1',
      'p1',
      'r1',
    ]);
    expect(plan.bytes, 7000000);
    expect(plan.groups['liked']!.songs, 3);
    expect(plan.groups['dailyMix']!.songs, 1);
    expect(plan.groups['playlist:pl1']!.songs, 1);
  });

  test('already downloaded songs are counted, not downloaded', () {
    final plan = planTravel(
      groups: groups,
      enabled: all,
      isDownloaded: (id) => id == 'l2' || id == 'h1',
      budget: 100000000,
      quality: 'high',
      estimate: fixed,
    );
    expect(plan.songs.map((s) => s['ytid']), isNot(contains('l2')));
    expect(plan.already, 2);
    expect(plan.groups['homeMixes']!.already, 1);
    expect(plan.groups['homeMixes']!.songs, 0);
  });

  test('never over the budget; liked songs first', () {
    final plan = planTravel(
      groups: groups,
      enabled: all,
      isDownloaded: (_) => false,
      budget: 2500000,
      quality: 'high',
      estimate: fixed,
    );
    expect(plan.songs.map((s) => s['ytid']), ['l1', 'l2']);
    expect(plan.bytes, lessThanOrEqualTo(2500000));
    expect(plan.leftOut, 5);
  });

  test('a big song left out does not block smaller ones', () {
    final plan = planTravel(
      groups: [
        TravelGroup(
          source: TravelSource.liked,
          songs: [
            {..._s('big'), 'size': 5000000},
            _s('small'),
          ],
        ),
      ],
      enabled: {'liked'},
      isDownloaded: (_) => false,
      budget: 2000000,
      quality: 'high',
      estimate: fixed,
    );
    expect(plan.songs.map((s) => s['ytid']), ['small']);
    expect(plan.groups['liked']!.leftOut, 1);
  });

  test('unticked groups and playlists are left out', () {
    final plan = planTravel(
      groups: groups,
      enabled: {'liked', 'mostPlayed'},
      isDownloaded: (_) => false,
      budget: 100000000,
      quality: 'high',
      estimate: fixed,
    );
    expect(plan.songs.map((s) => s['ytid']), ['l1', 'l2', 'dup', 'p1']);
    expect(plan.groups.containsKey('playlist:pl1'), isFalse);
  });

  test('sizes follow the download quality', () {
    final song = _s('a', duration: 3600);
    TravelPlan plan(String quality) => planTravel(
      groups: [
        TravelGroup(source: TravelSource.liked, songs: [song]),
      ],
      enabled: {'liked'},
      isDownloaded: (_) => false,
      budget: 1000000000,
      quality: quality,
    );
    expect(plan('high').bytes, 3600 * 160 * 1000 ~/ 8);
    expect(plan('eco').bytes, lessThan(plan('high').bytes));
  });

  test('budget under the download limit', () {
    expect(travelEffectiveBudget(chosen: 1000, cap: 0, used: 5000), (
      budget: 1000,
      capLower: false,
    ));
    expect(travelEffectiveBudget(chosen: 1000, cap: 5000, used: 1000), (
      budget: 1000,
      capLower: false,
    ));
    expect(travelEffectiveBudget(chosen: 1000, cap: 1500, used: 1000), (
      budget: 500,
      capLower: true,
    ));
    expect(travelEffectiveBudget(chosen: 1000, cap: 1500, used: 3000), (
      budget: 0,
      capLower: true,
    ));
  });

  test('hours of music', () {
    // 1 Go at 160 kbit/s: about 13.9 hours.
    expect(travelHours(1000000000, 'high'), closeTo(13.9, 0.1));
    expect(travelHours(1000000000, 'eco'), greaterThan(30));
  });

  test('after the trip: only songs not liked nor kept since', () {
    const plain = (liked: false, kept: false);
    final remove = planTravelRemoval(
      added: {
        'a': plain,
        'likedSince': plain,
        'likedBefore': (liked: true, kept: false),
        'keptSince': plain,
        'inPlaylistBefore': (liked: false, kept: true),
        'playing': plain,
        'gone': plain,
      },
      likedIds: {'likedSince', 'likedBefore'},
      keptIds: {'keptSince', 'inPlaylistBefore'},
      protectedIds: {'playing'},
      isDownloaded: (id) => id != 'gone',
    );
    expect(remove, ['a', 'likedBefore', 'inPlaylistBefore']);
  });

  test('kept record round trip', () {
    final added = {
      'a': (liked: true, kept: false),
      'b': (liked: false, kept: true),
    };
    expect(readTravelAdded(travelAddedToJson(added)), added);
    expect(readTravelAdded('junk'), isEmpty);
    expect(readTravelAdded({3: 'x', 'c': 'y'}), {
      'c': (liked: false, kept: false),
    });
  });
}
