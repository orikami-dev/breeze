// Ondéa 2.0 Home and Explore data: YouTube Music answers read safely, the
// "Reprendre" shortcuts, the daily mix seeds and the new releases.

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_parser.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/home/home_widgets.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';

Map<String, dynamic> _runs(String text) => {
  'runs': [
    {'text': text},
  ],
};

Map<String, dynamic> _thumb(String url) => {
  'musicThumbnailRenderer': {
    'thumbnail': {
      'thumbnails': [
        {'url': url},
      ],
    },
  },
};

Map<String, dynamic> _twoRow(
  String title,
  String browseId, {
  String? pageType,
  String image = 'https://lh3.googleusercontent.com/a=w226',
}) => {
  'musicTwoRowItemRenderer': {
    'title': _runs(title),
    'subtitle': _runs('Album • Nami'),
    'thumbnailRenderer': _thumb(image),
    'navigationEndpoint': {
      'browseEndpoint': {
        'browseId': browseId,
        'browseEndpointContextSupportedConfigs': {
          'browseEndpointContextMusicConfig': {'pageType': ?pageType},
        },
      },
    },
  },
};

Map<String, dynamic> _songRow(String title, String videoId) => {
  'musicResponsiveListItemRenderer': {
    'thumbnail': _thumb('https://i.ytimg.com/vi/$videoId/hq.jpg'),
    'playlistItemData': {'videoId': videoId},
    'flexColumns': [
      {
        'musicResponsiveListItemFlexColumnRenderer': {'text': _runs(title)},
      },
      {
        'musicResponsiveListItemFlexColumnRenderer': {'text': _runs('Kazu')},
      },
    ],
  },
};

Map<String, dynamic> _song(String id, String artist, {String? title}) => {
  'ytid': id,
  'title': title ?? 'Song $id',
  'artist': artist,
  'image': 'https://i.ytimg.com/vi/$id/hq.jpg',
};

void main() {
  group('YouTube Music browse answers', () {
    final page = {
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicCarouselShelfRenderer': {
                          'header': {
                            'musicCarouselShelfBasicHeaderRenderer': {
                              'title': _runs('New albums & singles'),
                            },
                          },
                          'contents': [
                            _twoRow(
                              'Paper Moons',
                              'MPREb_abc123',
                              pageType: 'MUSIC_PAGE_TYPE_ALBUM',
                            ),
                            _twoRow('Top 100 France', 'VLPLtop100fr'),
                            _twoRow('Nami', 'UCnami000001'),
                            // Rejected: odd id, http artwork.
                            _twoRow('Bad', r'MPRE$../x'),
                            _twoRow(
                              'Plain http',
                              'MPREb_http01',
                              image: 'http://example.com/a.jpg',
                            ),
                            _twoRow('Paper Moons', 'MPREb_abc123'),
                          ],
                        },
                      },
                      {
                        'musicShelfRenderer': {
                          'title': _runs('Top songs'),
                          'contents': [
                            _songRow('Tokyo Rain', 'abcdefghijk'),
                            {'somethingElse': {}},
                          ],
                        },
                      },
                      {
                        'gridRenderer': {
                          'header': {
                            'gridHeaderRenderer': {'title': _runs('Empty')},
                          },
                          'items': [
                            {'unknown': 1},
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };

    test('sections and items, kinds and ids', () {
      final sections = parseExploreSections(page);
      expect(sections.map((s) => s.title), [
        'New albums & singles',
        'Top songs',
      ]);
      final items = sections.first.items;
      expect(items.map((i) => i.kind), [
        ExploreKind.album,
        ExploreKind.playlist,
        ExploreKind.artist,
        ExploreKind.album,
      ]);
      // VL is dropped from playlist ids; duplicates and unsafe ids go.
      expect(items[1].id, 'PLtop100fr');
      expect(items.where((i) => i.id.contains(r'$')), isEmpty);
      expect(items.first.subtitle, 'Album • Nami');
      // Artwork over plain http is dropped, the entry kept.
      expect(items[3].title, 'Plain http');
      expect(items[3].image, isNull);
      final song = sections[1].items.single;
      expect(song.kind, ExploreKind.song);
      expect(song.id, 'abcdefghijk');
      expect(song.subtitle, 'Kazu');
      expect(song.toSongMap()['ytid'], 'abcdefghijk');
    });

    test('garbage gives nothing, never throws', () {
      expect(parseExploreSections(null), isEmpty);
      expect(parseExploreSections('nope'), isEmpty);
      expect(parseExploreSections({'a': []}), isEmpty);
      expect(parseMoodsAndGenres(42), isEmpty);
    });

    test('moods and genres buttons with their group and colour', () {
      Map<String, dynamic> button(String title, String params, int color) => {
        'musicNavigationButtonRenderer': {
          'buttonText': _runs(title),
          'solid': {'leftStripeColor': color},
          'clickCommand': {
            'browseEndpoint': {
              'browseId': 'FEmusic_moods_and_genres_category',
              'params': params,
            },
          },
        },
      };
      final categories = parseMoodsAndGenres({
        'sections': [
          {
            'gridRenderer': {
              'header': {
                'gridHeaderRenderer': {'title': _runs('Moods & moments')},
              },
              'items': [
                button('Chill', 'ggMPOg1uX1', 0xFF00AAFF),
                button('Commute', 'ggMPOg1uX2', 0xFF112233),
                button('Bad', 'has spaces!', 0),
              ],
            },
          },
          {
            'gridRenderer': {
              'header': {
                'gridHeaderRenderer': {'title': _runs('Genres')},
              },
              'items': [button('Rock', 'ggMPOg1uX3', 0xFFFF0000)],
            },
          },
        ],
      });
      expect(categories.map((c) => c.title), ['Chill', 'Commute', 'Rock']);
      expect(categories.first.group, 'Moods & moments');
      expect(categories.last.group, 'Genres');
      expect(categories.first.color, 0xFF00AAFF);

      // The Home chips find their category in the English titles.
      final relax = ondeaMoodByKey('relax')!;
      final commute = ondeaMoodByKey('commute')!;
      expect(matchMoodCategory(relax, categories)?.title, 'Chill');
      expect(matchMoodCategory(commute, categories)?.title, 'Commute');
      expect(matchMoodCategory(ondeaMoodByKey('focus')!, categories), isNull);
    });

    test('cache round trip keeps only valid entries', () {
      const section = ExploreSection(
        title: 'X',
        items: [
          ExploreItem(kind: ExploreKind.album, id: 'MPREb_1', title: 'A'),
        ],
      );
      final back = ExploreSection.fromJson(section.toJson());
      expect(back?.items.single.id, 'MPREb_1');
      expect(
        ExploreItem.fromJson({'kind': 'album', 'id': '../x', 'title': 'A'}),
        isNull,
      );
      expect(
        ExploreItem.fromJson({
          'kind': 'song',
          'id': 'abcdefghijk',
          'title': 'A',
          'image': 'javascript:alert(1)',
        })?.image,
        isNull,
      );
    });
  });

  group('Home', () {
    test('greeting of the hour', () {
      final strings = NavigationStrings.forLanguage('fr');
      expect(greetingFor(DateTime(2026, 1, 1, 8), strings), 'Bonjour');
      expect(greetingFor(DateTime(2026, 1, 1, 14), strings), 'Bon après-midi');
      expect(greetingFor(DateTime(2026, 1, 1, 21), strings), 'Bonsoir');
      expect(greetingFor(DateTime(2026, 1, 1, 2), strings), 'Bonsoir');
      expect(
        NavigationStrings.forLanguage('xx').greetingMorning,
        'Good morning',
      );
    });

    test('Reprendre: liked first, playlists heard lately, then songs', () {
      final recent = [
        _song('aaaaaaaaaa1', 'Nami'),
        _song('aaaaaaaaaa2', 'Kazu'),
        _song('aaaaaaaaaa3', 'Nami'),
      ];
      final shortcuts = buildResumeShortcuts(
        liked: [recent.first],
        recent: recent,
        topSongs: [
          {'ytid': 'aaaaaaaaaa3', 'title': 'Short copy'},
        ],
        customPlaylists: [
          {'ytid': 'customId-old', 'title': 'Old', 'list': []},
          {
            'ytid': 'customId-heard',
            'title': 'Heard',
            'list': [recent[1]],
          },
        ],
        likedPlaylists: [
          {'ytid': 'UCartist', 'title': 'Artist', 'source': 'youtube-artist'},
          {'ytid': 'PLnew', 'title': 'New', 'list': []},
        ],
        localCount: 2,
      );
      // Albums and playlists only, six at most (Orikami).
      expect(shortcuts.length, 4);
      expect(shortcuts.first.kind, ResumeKind.liked);
      expect(shortcuts[1].id, 'customId-heard');
      expect(
        shortcuts.skip(1).every((s) => s.kind == ResumeKind.playlist),
        isTrue,
      );
      expect(shortcuts.where((s) => s.id == 'UCartist'), isEmpty);
      expect(shortcuts.map((s) => s.id).toSet().length, shortcuts.length);
    });

    test('Reprendre shows a playlist once (saved and imported)', () {
      final song = _song('aaaaaaaaaa1', 'Nami');
      final shortcuts = buildResumeShortcuts(
        liked: [],
        recent: [song],
        topSongs: [],
        customPlaylists: [
          {
            'ytid': 'customId-1',
            'title': 'Été',
            'list': [song],
          },
          {'ytid': 'customId-2', 'title': 'été ', 'list': []},
        ],
        likedPlaylists: [
          {
            'ytid': 'PLsame',
            'title': 'Summer',
            'list': [song],
          },
        ],
        localCount: 0,
      );
      expect(shortcuts.length, 1);
    });

    test('Reprendre is empty for a new user', () {
      expect(
        buildResumeShortcuts(
          liked: [],
          recent: [],
          topSongs: [],
          customPlaylists: [],
          likedPlaylists: [],
          localCount: 0,
        ),
        isEmpty,
      );
    });

    test('daily mixes grow from distinct artists, never local files', () {
      final candidates = mixCandidates(
        topSongs: [
          _song('aaaaaaaaaa1', 'Nami'),
          _song('aaaaaaaaaa2', 'Kazu'),
          {'ytid': 'local_x', 'title': 'Local', 'artist': 'Me'},
        ],
        recent: [
          _song('aaaaaaaaaa1', 'Nami'),
          _song('aaaaaaaaaa3', 'Hikari'),
          _song('aaaaaaaaaa4', 'Nami'),
          _song('aaaaaaaaaa5', 'Sora'),
        ],
      );
      expect(candidates.map((s) => s['ytid']), [
        'aaaaaaaaaa1',
        'aaaaaaaaaa2',
        'aaaaaaaaaa3',
        'aaaaaaaaaa4',
        'aaaaaaaaaa5',
      ]);
      final groups = mixSeedGroups(candidates);
      expect(groups.length, 3);
      // Nami (and Sora, the fourth artist) in the first mix.
      expect(groups[0].map((s) => s['artist']).toSet(), {'Nami', 'Sora'});
      expect(groups[1].single['artist'], 'Kazu');
      expect(groups[2].single['artist'], 'Hikari');
      expect(mixSeedGroups(const []), isEmpty);
    });

    test('a mix weaves seeds into the related songs', () {
      final seeds = [_song('seedseed001', 'A'), _song('seedseed002', 'B')];
      final related = [for (var i = 0; i < 8; i++) _song('relrelrel0$i', 'C')];
      final mix = weaveMix(seeds, related);
      expect(mix.first['ytid'], 'seedseed001');
      expect(mix[5]['ytid'], 'seedseed002');
      expect(mix.length, 10);
    });

    test('new releases: recent years first, a few per artist', () {
      final releases = latestReleases([
        {
          'title': 'Nami',
          'releases': [
            {'ytid': 'MPREb_n1', 'title': 'Old', 'year': '2019'},
            {'ytid': 'MPREb_n2', 'title': 'Last year', 'year': '2025'},
            {'ytid': 'MPREb_n3', 'title': 'This year', 'year': '2026'},
            {'ytid': 'MPREb_n4', 'title': 'No year'},
          ],
        },
        {
          'title': 'Kazu',
          'releases': [
            {'ytid': 'MPREb_k1', 'title': 'K new', 'year': '2026'},
            {'ytid': '../bad', 'title': 'Bad', 'year': '2026'},
          ],
        },
      ], year: 2026);
      expect(releases.map((r) => r['ytid']), [
        'MPREb_n3',
        'MPREb_k1',
        'MPREb_n2',
      ]);
      expect(releases.first['artist'], 'Nami');
    });

    test('feed cache round trip drops unsafe songs', () {
      final feed = HomeFeed.fromJson({
        'v': 1,
        'mixDay': '2026-12-07',
        'mixes': [
          {
            'id': 'mix-2026-12-07-1',
            'number': 1,
            'artists': ['Nami'],
            'songs': [
              _song('aaaaaaaaaa1', 'Nami'),
              {'ytid': 'local_1', 'title': 'Local'},
              {'ytid': 'aaaaaaaaaa2', 'title': ''},
              {
                ..._song('aaaaaaaaaa3', 'Kazu'),
                'image': 'http://insecure.example/a.jpg',
              },
            ],
          },
        ],
      });
      final songs = feed!.mixes.single.songs;
      expect(songs.map((s) => s['ytid']), ['aaaaaaaaaa1', 'aaaaaaaaaa3']);
      expect(songs.last.containsKey('image'), isFalse);
      expect(HomeFeed.fromJson(feed.toJson())?.mixes.single.songs.length, 2);
      expect(HomeFeed.fromJson({'v': 2}), isNull);
    });

    test('a refresh without a connection keeps the saved parts', () async {
      final previous = HomeFeed(
        mixDay: '2026-12-06',
        mixes: [
          HomeMix(
            id: 'mix-old-1',
            number: 1,
            artists: const [],
            songs: [_song('aaaaaaaaaa1', 'Nami')],
          ),
        ],
      );
      final result = await buildHomeFeed(
        source: _Failing(),
        topSongs: const [],
        recent: [_song('aaaaaaaaaa1', 'Nami')],
        now: DateTime(2026, 12, 7),
        previous: previous,
      );
      expect(result.asked, isTrue);
      expect(result.answered, isFalse);
      expect(result.feed.mixes.single.id, 'mix-old-1');
    });

    test('a refresh builds mixes, because and releases', () async {
      final recent = [
        {..._song('aaaaaaaaaa1', 'Nami'), 'artistId': 'UCnami'},
        {..._song('aaaaaaaaaa2', 'Kazu'), 'artistId': 'UCkazu'},
      ];
      final result = await buildHomeFeed(
        source: _Working(),
        topSongs: const [],
        recent: recent,
        now: DateTime(2026, 12, 7),
      );
      expect(result.answered, isTrue);
      final feed = result.feed;
      expect(feed.mixDay, '2026-12-07');
      expect(feed.mixes.length, 2);
      expect(feed.mixes.first.artists, ['Nami']);
      expect(feed.because?.seed['ytid'], isNotNull);
      expect(feed.releases.single['ytid'], 'MPREb_new');
    });
  });
}

class _Failing implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) => Future.error('x');

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) =>
      Future.error('x');
}

class _Working implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) async => id == 'UCnami'
      ? {
          'title': name,
          'releases': [
            {'ytid': 'MPREb_new', 'title': 'New', 'year': '2026'},
          ],
        }
      : null;

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) async => [
    for (var i = 0; i < 6; i++)
      _song('${'rel${key.length}'.padRight(9, 'x')}0$i', 'X'),
  ];
}
