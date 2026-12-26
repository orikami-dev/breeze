import 'dart:convert';
import 'dart:isolate';

import 'package:meta/meta.dart';

import '../../../youtube_explode_dart.dart';
import '../../extensions/helpers_extension.dart';
import '../../retry.dart';
import '../pages/watch_page.dart';

@internal
class RelatedVideosClient {
  final List<Map<String, dynamic>> contents;

  Iterable<Video> relatedVideos() sync* {
    for (final video in contents) {
      Video? result;
      if (video['compactVideoRenderer'] != null) {
        result = _parseCompactVideo(video['compactVideoRenderer']);
      } else if (video['lockupViewModel'] != null) {
        result = _parseLockupView(video['lockupViewModel']);
      }
      if (result != null) yield result;
    }
  }

  Video? _parseLockupView(Map<String, dynamic> data) {
    final videoId = data.getJson(
        'rendererContext/commandContext/onTap/innertubeCommand/watchEndpoint/videoId');
    final title =
        data.getJson<String>('metadata/lockupMetadataViewModel/title/content');
    final channelId = data.getJson<String>(
        'metadata/lockupMetadataViewModel/image/decoratedAvatarViewModel/rendererContext/commandContext/onTap/innertubeCommand/browseEndpoint/browseId');

    if (videoId == null || title == null || channelId == null) {
      return null;
    }

    final duration = data.getJson<String>(
        'contentImage/thumbnailViewModel/overlays/0/thumbnailBottomOverlayViewModel/badges/0/thumbnailBadgeViewModel/text');
    final uploadDate = data.getJson<String>(
        'metadata/lockupMetadataViewModel/metadata/contentMetadataViewModel/metadataRows/1/metadataParts/1/text/content');
    final views = data.getJson<String>(
        'metadata/lockupMetadataViewModel/metadata/contentMetadataViewModel/metadataRows/1/metadataParts/0/text/content');
    final author = data.getJson<String>(
        'metadata/lockupMetadataViewModel/metadata/contentMetadataViewModel/metadataRows/0/metadataParts/0/text/content');

    return Video(
        VideoId(videoId),
        title,
        author ?? '',
        ChannelId(channelId),
        uploadDate?.toDateTime(),
        uploadDate,
        uploadDate?.toDateTime(),
        '',
        duration?.toDuration(),
        ThumbnailSet(videoId),
        [],
        Engagement(
            views?.parseViewCount() ?? views.parseInt() ?? 0, null, null),
        duration == 'LIVE');
  }

  Video? _parseCompactVideo(Map<String, dynamic> data) {
    if (data
        case {
          'videoId': final String videoId,
          'title': {'simpleText': final String title},
          'longBylineText': {
            'runs': [
              {
                'text': final String author,
                'navigationEndpoint': {
                  'browseEndpoint': {'browseId': final String channelId}
                }
              }
            ]
          },
          'publishedTimeText': {
            'simpleText': final String uploadDate,
          },
          'lengthText': {
            'simpleText': final String duration,
          },
          'viewCountText': {
            'simpleText': final String videoCount,
          }
        }) {
      return Video(
        VideoId(videoId),
        title,
        author,
        ChannelId(channelId),
        uploadDate.toDateTime(),
        uploadDate,
        uploadDate.toDateTime(),
        '',
        duration.toDuration(),
        ThumbnailSet(videoId),
        [],
        Engagement(
          videoCount.parseViewCount() ?? videoCount.parseInt() ?? 0,
          null,
          null,
        ),
        false,
      );
    }
    return null;
  }

  String? getContinuationToken() {
    return switch (contents) {
      [
        ...,
        {
          'continuationItemRenderer': {
            'continuationEndpoint': {
              'continuationCommand': {'token': final String token}
            }
          }
        }
      ] =>
        token,
      _ => null,
    };
  }

  const RelatedVideosClient(this.contents);

  Future<RelatedVideosClient?> nextPage(YoutubeHttpClient client) async {
    final continuation = getContinuationToken();
    if (continuation == null) {
      return null;
    }
    final response =
        await client.sendPost('next', {'continuation': continuation});
    if (response
        case {
          'onResponseReceivedEndpoints': [
            {
              'appendContinuationItemsAction': {
                'continuationItems': final List<dynamic> contents,
              }
            }
          ]
        }) {
      return RelatedVideosClient(contents.cast<Map<String, dynamic>>());
    }
    return null;
  }

  static Future<RelatedVideosClient?> get(
    YoutubeHttpClient httpClient,
    Video video,
  ) async {
    final watchPage = video.watchPage ??
        await retry<WatchPage>(
          httpClient,
          () async => WatchPage.get(httpClient, video.id.value),
        );

    final contents = watchPage.initialData.getRelatedVideosContent();
    if (contents == null) {
      return null;
    }
    return RelatedVideosClient(contents);
  }

  /// Breeze 3.3: the videos YouTube suggests after [videoId], the light
  /// way: the `next` request (about 50 KB to download) instead of the watch
  /// page (1 MB of HTML, whose reading held the UI thread for up to half a
  /// second on a TV), and the answer read in another isolate. The page is
  /// only asked when `next` brings nothing.
  static Future<List<Video>> fetch(
    YoutubeHttpClient httpClient,
    VideoId videoId,
  ) async {
    try {
      final answer = await httpClient.sendPostRaw(
        'next',
        {'videoId': videoId.value},
        hl: 'en',
      );
      final videos = await Isolate.run(() => videosOfNext(answer));
      if (videos.isNotEmpty) return videos;
    } on HttpClientClosedException {
      rethrow;
    } on Exception {
      // The page below.
    }
    final page = await httpClient.getString(
      WatchPage.urlOf(videoId.value),
      headers: WatchPage.requestHeaders,
    );
    return Isolate.run(() => videosOfPage(page, videoId));
  }

  /// The suggestions in an answer of `next`; empty when there are none.
  static List<Video> videosOfNext(String answer) {
    final root = json.decode(answer);
    if (root is! Map<String, dynamic>) return const [];
    return _videosOf(WatchPageInitialData(root));
  }

  /// The suggestions in a watch page; empty when there are none.
  static List<Video> videosOfPage(String page, VideoId videoId) =>
      _videosOf(WatchPage.parse(page, videoId, const {}).initialData);

  static List<Video> _videosOf(WatchPageInitialData data) {
    final contents = data.getRelatedVideosContent();
    if (contents == null) return const [];
    return RelatedVideosClient(contents).relatedVideos().toList();
  }
}

extension _RelatedVideosExtInitialData on WatchPageInitialData {
  List<Map<String, dynamic>>? getRelatedVideosContent() {
    return switch (root) {
      {
        'contents': {
          'twoColumnWatchNextResults': {
            'secondaryResults': {
              'secondaryResults': {
                'results': [
                      _,
                      {
                        'itemSectionRenderer': {
                          'contents': final List<dynamic> results,
                        }
                      },
                      ...
                    ] ||
                    [
                      {
                        'itemSectionRenderer': {
                          'contents': final List<dynamic> results,
                        }
                      },
                      ...
                    ] ||
                    final List<dynamic> results
              }
            }
          },
        }
      } =>
        results.cast<Map<String, dynamic>>(),
      _ => null,
    };
  }
}
