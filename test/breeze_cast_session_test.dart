// Breeze 3.0 « Diffuser »: casting as a state machine, with a fake player
// and a fake device; the DLNA connection against a fake renderer
// (MockClient); the Google Cast connection against a fake device speaking
// CASTV2; and how a song becomes what the receiver fetches.
// ignore_for_file: cascade_invocations

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/cast/cast_controller.dart';
import 'package:musify/ongaku/cast/cast_media.dart';
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/cast_proxy.dart';
import 'package:musify/ongaku/cast/castv2_protocol.dart';
import 'package:musify/ongaku/cast/chromecast_connection.dart';
import 'package:musify/ongaku/cast/dlna_connection.dart';

final tv = CastDevice(
  id: 'cc:tv',
  name: 'Salon',
  kind: CastKind.chromecast,
  type: CastDeviceType.tv,
  host: '127.0.0.1',
  port: 8009,
);

final renderer = CastDevice(
  id: 'dlna:uuid:1',
  name: 'Cuisine',
  kind: CastKind.dlna,
  type: CastDeviceType.speaker,
  host: '192.168.1.30',
  port: 9197,
  dlna: DlnaEndpoints(
    avTransport: Uri.parse('http://192.168.1.30:9197/av'),
    renderingControl: Uri.parse('http://192.168.1.30:9197/rc'),
  ),
);

const song = CastSongInfo(
  id: 'dQw4w9WgXcQ',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(minutes: 3),
  youtube: true,
);

final streamUrl =
    'https://rr1.googlevideo.com/videoplayback?mime=audio%2Fwebm&expire='
    '${DateTime.now().add(const Duration(hours: 5)).millisecondsSinceEpoch ~/ 1000}';

class FakeConnection implements CastConnection {
  FakeConnection(this.device, {this.failConnect = false, this.failLoads = 0});

  @override
  final CastDevice device;
  final bool failConnect;
  int failLoads;
  final calls = <String>[];
  final loads = <(CastMedia, Duration, bool)>[];
  final _statuses = StreamController<CastStatus>.broadcast();
  final _lost = LostSignal();
  bool closedStopping = false;

  void emit(CastStatus status) => _statuses.add(status);
  void drop() => _lost.fire();

  @override
  Stream<CastStatus> get statuses => _statuses.stream;
  @override
  Future<void> get lost => _lost.future;
  @override
  bool get canSetVolume => true;
  @override
  Future<void> connect() async {
    calls.add('connect');
    if (failConnect) throw const SocketException('refused');
  }

  @override
  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoplay = true,
  }) async {
    calls.add('load');
    if (failLoads > 0) {
      failLoads--;
      throw const CastLoadException('LOAD_FAILED');
    }
    loads.add((media, startAt, autoplay));
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek ${position.inSeconds}');
  @override
  Future<void> setVolume(double level) async =>
      calls.add('volume ${level.toStringAsFixed(2)}');
  @override
  Future<void> close({bool stopReceiver = true}) async {
    calls.add('close');
    closedStopping = stopReceiver;
    _lost.fire();
  }
}

class FakeHost implements CastHost {
  BreezeCast? cast;
  Duration local = const Duration(seconds: 42);
  bool localIsPlaying = true;
  final events = <String>[];
  final notices = <CastNotice>[];
  double? remoteVolume = -1;
  bool awake = false;
  int ended = 0;
  String? address = '127.0.0.1';

  @override
  Duration get localPosition => local;
  @override
  bool get localPlaying => localIsPlaying;
  @override
  Future<void> pauseLocal() async => events.add('pauseLocal');
  @override
  Future<void> loadCurrent({required bool play}) async {
    events.add('loadCurrent $play');
    await cast!.loadSong(song, streamUrl, isFile: false, playWhenReady: play);
  }

  @override
  Future<void> resumeLocal(Duration position, {required bool play}) async =>
      events.add('resumeLocal ${position.inSeconds} $play');
  @override
  void refreshState() {}
  @override
  Future<void> songEnded() async {
    ended++;
    events.add('songEnded');
  }

  @override
  void setRemoteVolume(double? level) => remoteVolume = level;
  @override
  void notify(CastNotice notice, String deviceName) => notices.add(notice);
  @override
  Future<void> keepAwake({required bool on}) async => awake = on;
  @override
  Future<String?> localAddress(String deviceHost) async => address;
}

CastMediaResolver fakeResolver({
  Future<String?> Function(String id)? freshUrl,
  Future<String?> Function(String id)? mp4,
}) => CastMediaResolver(
  headersFor: (_) => const {'user-agent': 'phone-client'},
  freshUrl: freshUrl ?? (_) async => null,
  mp4UrlFor: mp4,
);

void main() {
  late FakeHost host;
  late FakeConnection connection;
  late BreezeCast cast;

  BreezeCast make({FakeConnection? using}) {
    host = FakeHost();
    connection = using ?? FakeConnection(tv);
    cast = BreezeCast(
      host: host,
      resolver: fakeResolver(),
      connect: (_) => connection,
    );
    host.cast = cast;
    BreezeCast.instance = cast;
    return cast;
  }

  setUp(() => BreezeCast.session.value = null);
  tearDown(() async {
    if (BreezeCast.active) await cast.stop();
    BreezeCast.instance = null;
    BreezeCast.session.value = null;
  });

  group('controller', () {
    test('moves the music to the device, position kept', () async {
      make();
      expect(BreezeCast.active, isFalse);
      expect(await cast.start(tv), isTrue);
      expect(BreezeCast.active, isTrue);
      expect(cast.isOn, isTrue);
      expect(host.events, ['pauseLocal', 'loadCurrent true']);
      expect(host.awake, isTrue);
      expect(host.remoteVolume, 0.5);
      final (media, startAt, autoplay) = connection.loads.single;
      expect(startAt, const Duration(seconds: 42));
      expect(autoplay, isTrue);
      expect(media.url, startsWith('http://127.0.0.1:'));
      expect(media.url, contains(cast.proxy.key));
      expect(media.contentType, 'audio/webm');
      expect(media.title, 'Song');
      // Loading: the player shows it as playing already (no flicker).
      expect(cast.playing, isTrue);
    });

    test('follows the receiver and is the remote', () async {
      make();
      await cast.start(tv);
      connection.emit(
        const CastStatus(
          state: CastPlayerState.playing,
          position: Duration(seconds: 50),
          duration: Duration(minutes: 3),
          volume: 0.3,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(cast.playing, isTrue);
      expect(cast.position.inSeconds, inInclusiveRange(50, 51));
      expect(host.remoteVolume, 0.3);
      final state = cast.adjust(
        PlaybackState(),
        (playing) => [if (playing) MediaControl.pause else MediaControl.play],
      );
      expect(state.playing, isTrue);
      expect(state.processingState, AudioProcessingState.ready);
      expect(state.controls.single, MediaControl.pause);
      expect(state.updatePosition.inSeconds, inInclusiveRange(50, 51));

      await cast.pause();
      expect(cast.playing, isFalse);
      await cast.seek(const Duration(seconds: 10));
      expect(cast.position, const Duration(seconds: 10));
      await cast.play();
      await cast.stepVolume(1);
      expect(
        connection.calls,
        containsAllInOrder(['pause', 'seek 10', 'play']),
      );
      expect(connection.calls.last, 'volume 0.35');
    });

    test('the end of a song asks the player for the next, once', () async {
      make();
      await cast.start(tv);
      connection.emit(const CastStatus(state: CastPlayerState.playing));
      connection.emit(const CastStatus(state: CastPlayerState.finished));
      connection.emit(const CastStatus(state: CastPlayerState.finished));
      await Future<void>.delayed(Duration.zero);
      expect(host.ended, 1);
    });

    test('an idle while loading is the receiver between songs', () async {
      make();
      await cast.start(tv);
      connection.emit(const CastStatus(state: CastPlayerState.idle));
      connection.emit(const CastStatus(state: CastPlayerState.finished));
      await Future<void>.delayed(Duration.zero);
      expect(host.ended, 0);
      expect(cast.status.state, CastPlayerState.loading);
    });

    test(
      'a lost receiver brings the music back, paused, with a toast',
      () async {
        make();
        await cast.start(tv);
        connection.emit(
          const CastStatus(
            state: CastPlayerState.paused,
            position: Duration(seconds: 77),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        connection.drop();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(BreezeCast.active, isFalse);
        expect(host.notices, [CastNotice.lost]);
        expect(host.events.last, 'resumeLocal 77 false');
        expect(host.awake, isFalse);
        expect(host.remoteVolume, isNull);
        expect(cast.proxy.running, isFalse);
      },
    );

    test('« Sur ce téléphone » goes on playing there', () async {
      make();
      await cast.start(tv);
      connection.emit(
        const CastStatus(
          state: CastPlayerState.playing,
          position: Duration(seconds: 60),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await cast.stop();
      expect(connection.closedStopping, isTrue);
      expect(host.events.last, startsWith('resumeLocal 60 true'));
      expect(host.notices, isEmpty);
    });

    test('a device that does not answer: back on the phone', () async {
      make(using: FakeConnection(tv, failConnect: true));
      expect(await cast.start(tv), isFalse);
      expect(BreezeCast.active, isFalse);
      expect(host.notices, [CastNotice.connectFailed]);
      expect(host.events.last, 'resumeLocal 42 true');
    });

    test('no Wi-Fi address: back on the phone', () async {
      make();
      host.address = null;
      expect(await cast.start(tv), isFalse);
      expect(host.notices, [CastNotice.connectFailed]);
    });

    test('three songs refused in a row: back on the phone', () async {
      make(using: FakeConnection(tv, failLoads: 5));
      await cast.start(tv);
      expect(
        await cast.loadSong(
          song,
          streamUrl,
          isFile: false,
          playWhenReady: true,
        ),
        isFalse,
      );
      expect(
        await cast.loadSong(
          song,
          streamUrl,
          isFile: false,
          playWhenReady: true,
        ),
        isFalse,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(BreezeCast.active, isFalse);
      expect(host.notices, [CastNotice.cantPlay]);
    });

    test('a song that fails on the receiver is skipped', () async {
      make();
      await cast.start(tv);
      connection.emit(const CastStatus(state: CastPlayerState.playing));
      connection.emit(const CastStatus(state: CastPlayerState.failed));
      await Future<void>.delayed(Duration.zero);
      expect(host.notices, [CastNotice.skipped]);
      expect(host.ended, 1);
    });

    test('repeat one after the end loads the song again', () async {
      make();
      await cast.start(tv);
      connection.emit(const CastStatus(state: CastPlayerState.finished));
      // The status was "loading": the finish is ignored, then it plays.
      connection.emit(const CastStatus(state: CastPlayerState.playing));
      connection.emit(const CastStatus(state: CastPlayerState.finished));
      await Future<void>.delayed(Duration.zero);
      await cast.restart();
      expect(connection.loads, hasLength(2));
      expect(connection.loads.last.$2, Duration.zero);
    });

    test('another device: the first one is let go', () async {
      make();
      await cast.start(tv);
      final second = FakeConnection(renderer);
      final first = connection;
      connection = second;
      await cast.start(renderer);
      expect(first.calls, contains('close'));
      expect(cast.device, renderer);
      expect(second.loads, hasLength(1));
    });
  });

  group('songs for the receiver', () {
    late CastProxy proxy;
    setUp(() async {
      proxy = CastProxy();
      await proxy.start('127.0.0.1');
    });
    tearDown(() => proxy.stop());

    test('an expiring YouTube address is fetched again', () async {
      final now = DateTime.utc(2026, 12, 10, 12);
      final soon = now.add(const Duration(seconds: 30));
      final resolver = CastMediaResolver(
        headersFor: (_) => const {},
        freshUrl: (_) async =>
            'https://rr2.googlevideo.com/videoplayback?mime=audio%2Fmp4',
        now: () => now,
      );
      final media = await resolver.resolve(
        song: song,
        source:
            'https://rr1.googlevideo.com/videoplayback?mime=audio%2Fwebm'
            '&expire=${soon.millisecondsSinceEpoch ~/ 1000}',
        isFile: false,
        device: tv,
        proxy: proxy,
      );
      expect(media.contentType, 'audio/mp4');
      final source = proxy.lookup(Uri.parse(media.url).path)!;
      expect((source as CastRemoteSource).uri.host, 'rr2.googlevideo.com');
    });

    test('a DLNA TV gets AAC instead of WebM when there is one', () async {
      final resolver = fakeResolver(
        mp4: (_) async =>
            'https://rr3.googlevideo.com/videoplayback?mime=audio%2Fmp4',
      );
      final media = await resolver.resolve(
        song: song,
        source: streamUrl,
        isFile: false,
        device: renderer,
        proxy: proxy,
      );
      expect(media.contentType, 'audio/mp4');
    });

    test('covers: HTTPS direct for Google Cast, relayed for DLNA', () async {
      final withArt = CastSongInfo(
        id: 'x',
        title: 'T',
        artUri: Uri.parse('https://i.ytimg.com/vi/x/hq.jpg'),
      );
      final resolver = fakeResolver();
      final forTv = await resolver.resolve(
        song: withArt,
        source: 'https://example.org/a.mp3',
        isFile: false,
        device: tv,
        proxy: proxy,
      );
      expect(forTv.artUrl, 'https://i.ytimg.com/vi/x/hq.jpg');
      final forDlna = await resolver.resolve(
        song: withArt,
        source: 'https://example.org/a.mp3',
        isFile: false,
        device: renderer,
        proxy: proxy,
      );
      expect(forDlna.artUrl, startsWith('http://127.0.0.1:'));
      expect(forDlna.contentType, 'audio/mpeg');
    });

    test(
      'files go through the relay; live YouTube and odd schemes do not',
      () async {
        final resolver = fakeResolver();
        final file = await resolver.resolve(
          song: const CastSongInfo(id: 'local:1', title: 'Local'),
          source: '/storage/emulated/0/Music/a.flac',
          isFile: true,
          device: renderer,
          proxy: proxy,
        );
        expect(file.contentType, 'audio/flac');
        expect(
          resolver.resolve(
            song: const CastSongInfo(
              id: 'x',
              title: 'Live',
              live: true,
              youtube: true,
            ),
            source: 'https://manifest.googlevideo.com/live.m3u8',
            isFile: false,
            device: tv,
            proxy: proxy,
          ),
          throwsA(isA<CastUnsupported>()),
        );
        expect(
          resolver.resolve(
            song: const CastSongInfo(id: 'x', title: 'X'),
            source: 'content://media/1',
            isFile: false,
            device: tv,
            proxy: proxy,
          ),
          throwsA(isA<CastUnsupported>()),
        );
      },
    );
  });

  group('DLNA renderer', () {
    String envelope(String action, String inner) =>
        '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
        '<s:Body><u:${action}Response xmlns:u="x">$inner</u:${action}Response>'
        '</s:Body></s:Envelope>';

    test('loads, plays, and sees the end of the song', () async {
      final actions = <String>[];
      final bodies = <String>[];
      var state = 'STOPPED';
      final client = MockClient((request) async {
        final action = request.headers['SOAPACTION']!
            .split('#')
            .last
            .replaceAll('"', '');
        actions.add(action);
        bodies.add(request.body);
        switch (action) {
          case 'Play':
            state = 'PLAYING';
          case 'Stop':
            state = 'STOPPED';
        }
        final inner = switch (action) {
          'GetTransportInfo' =>
            '<CurrentTransportState>$state</CurrentTransportState>',
          'GetPositionInfo' =>
            '<RelTime>0:00:12</RelTime><TrackDuration>0:03:00</TrackDuration>',
          'GetVolume' => '<CurrentVolume>35</CurrentVolume>',
          _ => '',
        };
        return http.Response(envelope(action, inner), 200);
      });
      final dlna = DlnaConnection(
        renderer,
        client: client,
        pollEvery: const Duration(milliseconds: 20),
      );
      final statuses = <CastStatus>[];
      dlna.statuses.listen(statuses.add);
      await dlna.connect();
      await dlna.load(
        const CastMedia(
          url: 'http://192.168.1.5:4000/k/1',
          contentType: 'audio/mp4',
          title: 'A & B',
        ),
      );
      expect(
        actions,
        containsAllInOrder([
          'GetTransportInfo',
          'Stop',
          'SetAVTransportURI',
          'Play',
        ]),
      );
      final set = bodies[actions.indexOf('SetAVTransportURI')];
      expect(set, contains('&lt;dc:title&gt;A &amp;amp; B&lt;/dc:title&gt;'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(statuses.map((s) => s.state), contains(CastPlayerState.playing));
      expect(statuses.last.position, const Duration(seconds: 12));
      expect(statuses.last.volume, 0.35);
      // The renderer stops by itself: the song ended.
      state = 'STOPPED';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(
        statuses.where((s) => s.state == CastPlayerState.finished),
        hasLength(1),
      );
      await dlna.setVolume(0.5);
      expect(bodies.last, contains('<DesiredVolume>50</DesiredVolume>'));
      await dlna.close();
    });

    test('a renderer that stops answering is lost', () async {
      var calls = 0;
      final client = MockClient((request) async {
        if (calls++ == 0) {
          return http.Response(
            envelope(
              'GetTransportInfo',
              '<CurrentTransportState>STOPPED</CurrentTransportState>',
            ),
            200,
          );
        }
        throw const SocketException('gone');
      });
      final dlna = DlnaConnection(
        DlnaTestDevice.withoutVolume(),
        client: client,
        pollEvery: const Duration(milliseconds: 5),
        maxFailures: 3,
      );
      await dlna.connect();
      await dlna.lost.timeout(const Duration(seconds: 2));
    });

    test('a fault or junk is an error, not a crash', () async {
      final client = MockClient(
        (request) async => http.Response('<html>500</html>', 500),
      );
      final dlna = DlnaConnection(renderer, client: client);
      await expectLater(dlna.connect(), throwsA(anything));
    });
  });

  group('Google Cast device', () {
    test('opens the media receiver, loads, answers pings, stops', () async {
      final device = FakeCastDevice();
      final connection = ChromecastConnection(
        tv,
        connector: (_, _) async => device,
        heartbeatEvery: const Duration(milliseconds: 50),
      );
      final statuses = <CastStatus>[];
      connection.statuses.listen(statuses.add);
      await connection.connect();
      expect(
        device.types,
        containsAllInOrder(['CONNECT', 'GET_STATUS', 'LAUNCH']),
      );
      expect(device.connectedTo, contains('web-7'));

      await connection.load(
        const CastMedia(
          url: 'http://192.168.1.5:4000/k/1',
          contentType: 'audio/webm',
          title: 'Song',
        ),
        startAt: const Duration(seconds: 42),
      );
      final load = device.sent.lastWhere((m) => m['type'] == 'LOAD');
      expect(load['currentTime'], 42);
      expect(statuses.last.state, CastPlayerState.playing);

      device.reply(nsHeartbeat, {'type': 'PING'});
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(device.types, contains('PONG'));

      await connection.pause();
      expect(device.sent.last['type'], 'PAUSE');
      expect(device.sent.last['mediaSessionId'], 9);
      await connection.setVolume(0.4);
      expect(device.sent.last['volume'], {'level': 0.4});

      await connection.close();
      expect(device.types, contains('STOP'));
      expect(device.closed, isTrue);
    });

    test('a refused song throws', () async {
      final device = FakeCastDevice(failLoad: true);
      final connection = ChromecastConnection(
        tv,
        connector: (_, _) async => device,
      );
      await connection.connect();
      await expectLater(
        connection.load(
          const CastMedia(
            url: 'http://x/1',
            contentType: 'audio/mp4',
            title: 'S',
          ),
        ),
        throwsA(isA<CastLoadException>()),
      );
      await connection.close();
    });

    test('another app on the TV, or a huge frame: lost', () async {
      final device = FakeCastDevice();
      final connection = ChromecastConnection(
        tv,
        connector: (_, _) async => device,
      );
      await connection.connect();
      device.reply(nsReceiver, {
        'type': 'RECEIVER_STATUS',
        'status': {
          'applications': [
            {'appId': '233637DE', 'transportId': 'yt', 'sessionId': 'yt'},
          ],
        },
      });
      await connection.lost.timeout(const Duration(seconds: 1));

      final second = FakeCastDevice();
      final other = ChromecastConnection(tv, connector: (_, _) async => second);
      await other.connect();
      second.raw([0x7f, 0, 0, 0, 1, 2, 3]);
      await other.lost.timeout(const Duration(seconds: 1));
    });

    test('a silent device is lost', () async {
      final device = FakeCastDevice();
      final connection = ChromecastConnection(
        tv,
        connector: (_, _) async => device,
        heartbeatEvery: const Duration(milliseconds: 20),
        silenceLimit: const Duration(milliseconds: 60),
      );
      await connection.connect();
      await connection.lost.timeout(const Duration(seconds: 1));
    });
  });
}

class DlnaTestDevice {
  static CastDevice withoutVolume() => CastDevice(
    id: 'dlna:uuid:2',
    name: 'Old TV',
    kind: CastKind.dlna,
    type: CastDeviceType.tv,
    host: '192.168.1.31',
    port: 80,
    dlna: DlnaEndpoints(avTransport: Uri.parse('http://192.168.1.31/av')),
  );
}

/// A Google Cast device in memory: answers GET_STATUS, LAUNCH and LOAD
/// like the Default Media Receiver.
class FakeCastDevice implements CastSocket {
  FakeCastDevice({this.failLoad = false});

  final bool failLoad;
  final _input = StreamController<List<int>>();
  final _reader = CastFrameReader();
  final sent = <Map<String, dynamic>>[];
  final connectedTo = <String>[];
  bool launched = false;
  bool closed = false;

  List<String> get types => [for (final m in sent) '${m['type']}'];

  @override
  Stream<List<int>> get input => _input.stream;

  void reply(
    String namespace,
    Map<String, Object?> body, {
    String from = 'receiver-0',
  }) {
    if (_input.isClosed) return;
    _input.add(
      frameCastMessage(
        CastMessage(
          sourceId: from,
          destinationId: '*',
          namespace: namespace,
          payloadUtf8: jsonEncode(body),
        ),
      ),
    );
  }

  void raw(List<int> bytes) => _input.add(bytes);

  Map<String, Object?> _receiverStatus(int id) => {
    'type': 'RECEIVER_STATUS',
    'requestId': id,
    'status': {
      'volume': {'level': 0.6},
      'applications': [
        if (launched)
          {
            'appId': defaultMediaReceiverId,
            'transportId': 'web-7',
            'sessionId': 'session-7',
          },
      ],
    },
  };

  @override
  void add(List<int> bytes) {
    for (final message in _reader.add(bytes)) {
      final json = message.json!;
      sent.add(json);
      final id = json['requestId'] is int ? json['requestId'] as int : 0;
      switch ((message.namespace, json['type'])) {
        case (nsConnection, 'CONNECT'):
          connectedTo.add(message.destinationId);
        case (nsReceiver, 'GET_STATUS'):
          scheduleMicrotask(() => reply(nsReceiver, _receiverStatus(id)));
        case (nsReceiver, 'LAUNCH'):
          launched = true;
          scheduleMicrotask(() => reply(nsReceiver, _receiverStatus(0)));
        case (nsMedia, 'LOAD'):
          scheduleMicrotask(
            () => failLoad
                ? reply(nsMedia, {
                    'type': 'LOAD_FAILED',
                    'requestId': id,
                  }, from: 'web-7')
                : reply(nsMedia, {
                    'type': 'MEDIA_STATUS',
                    'requestId': id,
                    'status': [
                      {
                        'mediaSessionId': 9,
                        'playerState': 'PLAYING',
                        'currentTime': 42,
                      },
                    ],
                  }, from: 'web-7'),
          );
      }
    }
  }

  @override
  Future<void> close() async {
    closed = true;
    await _input.close();
  }
}
