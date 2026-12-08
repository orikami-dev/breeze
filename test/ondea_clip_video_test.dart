// Ondéa: which video stream a clip plays, when the picture is put back
// on the music, and which YouTube live belongs to a radio.

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/video/clip_streams.dart';
import 'package:musify/ongaku/video/radio_live.dart';

void main() {
  const vp9_1080 = ClipStreamOption(
    height: 1080,
    codec: 'vp9',
    mp4: false,
    bitrate: 4000000,
  );
  const avc720 = ClipStreamOption(
    height: 720,
    codec: 'avc1.4d401f',
    mp4: true,
    bitrate: 2000000,
  );
  const vp9_720 = ClipStreamOption(
    height: 720,
    codec: 'vp9',
    mp4: false,
    bitrate: 1500000,
  );
  const avc480 = ClipStreamOption(
    height: 480,
    codec: 'avc1.4d401e',
    mp4: true,
    bitrate: 900000,
  );
  const avc360 = ClipStreamOption(
    height: 360,
    codec: 'avc1.4d401e',
    mp4: true,
    bitrate: 500000,
  );

  group('stream', () {
    test('720p in H.264 on Wi-Fi', () {
      final all = [vp9_1080, vp9_720, avc720, avc480, avc360];
      expect(pickClipStream(all, 720), 2);
    });

    test('lower on mobile data, lowest with the data saver', () {
      expect(clipMaxHeight(metered: true, dataSaver: false), 480);
      expect(clipMaxHeight(metered: true, dataSaver: true), 360);
      expect(clipMaxHeight(metered: false, dataSaver: true), 720);
      final all = [vp9_1080, avc720, avc480, avc360];
      expect(pickClipStream(all, 480), 2);
      expect(pickClipStream(all, 360), 3);
    });

    test('only taller streams: the smallest; none: null', () {
      expect(pickClipStream([vp9_1080, avc720], 360), 1);
      expect(pickClipStream(const [], 720), isNull);
    });
  });

  group('clip', () {
    MediaItem item(Map<String, dynamic> extras) =>
        MediaItem(id: '1', title: 'T', extras: extras);

    test('a YouTube video, not a local file nor a live stream', () {
      expect(clipVideoIdOf(item({'ytid': 'dQw4w9WgXcQ'})), 'dQw4w9WgXcQ');
      expect(
        clipVideoIdOf(item({'ytid': 'dQw4w9WgXcQ', 'isLocal': true})),
        isNull,
      );
      expect(
        clipVideoIdOf(item({'ytid': 'dQw4w9WgXcQ', 'isLive': true})),
        isNull,
      );
      expect(clipVideoIdOf(item({'ytid': 'radio-fip'})), isNull);
      expect(clipVideoIdOf(null), isNull);
    });

    test('a small gap is caught up by speed, a big one by a rare seek', () {
      ClipSyncPlan decide(
        int audio,
        int video, {
        int since = 5000,
        bool b = false,
      }) => decideClipSync(
        audio: Duration(milliseconds: audio),
        video: Duration(milliseconds: video),
        buffering: b,
        sinceLastFix: Duration(milliseconds: since),
      );
      expect(decide(10000, 10050), (action: ClipSync.none, rate: 1.0));
      final late = decide(10000, 9700);
      expect(late.action, ClipSync.none);
      expect(late.rate, greaterThan(1));
      expect(late.rate, lessThanOrEqualTo(1.08));
      final early = decide(10000, 10400);
      expect(early.action, ClipSync.none);
      expect(early.rate, lessThan(1));
      expect(decide(10000, 8000).action, ClipSync.seek);
      expect(decide(10000, 8000, since: 1000).action, ClipSync.none);
      expect(decide(10000, 8000, b: true).action, ClipSync.none);
    });
  });

  group('radio live', () {
    test('the station’s own channel', () {
      expect(channelMatchesStation('Skyrock', 'Skyrock FM'), isTrue);
      expect(channelMatchesStation('FIP', 'FIP Radio'), isTrue);
      expect(channelMatchesStation('Mouv’', 'Mouv'), isTrue);
      expect(channelMatchesStation('franceinfo', 'France Info'), isTrue);
    });

    test('never another station or a fan channel', () {
      expect(channelMatchesStation('Lofi Girl', 'Radio Nova'), isFalse);
      expect(channelMatchesStation('NRJ Hits Fans 2024', 'NRJ'), isFalse);
      expect(channelMatchesStation('Radio', 'Radio FM'), isFalse);
    });
  });
}
