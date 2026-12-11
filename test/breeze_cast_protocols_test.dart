// Breeze 3.0 « Diffuser »: the protocol pieces, without any network.
// SSDP answers (hostile ones too), a renderer's description, SOAP and
// DIDL-Lite, mDNS packets (broken and looping ones too), CASTV2 framing
// and its JSON messages.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/castv2_protocol.dart';
import 'package:musify/ongaku/cast/dlna_protocol.dart';
import 'package:musify/ongaku/cast/mdns_protocol.dart';

const _description = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>[TV] Samsung Q80 Salon</friendlyName>
    <manufacturer>Samsung Electronics</manufacturer>
    <modelName>QE55Q80</modelName>
    <UDN>uuid:1234-abcd</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <controlURL>/upnp/control/RenderingControl1</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>upnp/control/AVTransport1</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

Uint8List _name(String name) {
  final b = BytesBuilder();
  for (final label in name.split('.')) {
    b
      ..addByte(label.length)
      ..add(utf8.encode(label));
  }
  b.addByte(0);
  return b.toBytes();
}

Uint8List _record(Uint8List name, int type, List<int> data) {
  final b = BytesBuilder()
    ..add(name)
    ..add([type >> 8, type & 0xff, 0x80, 1, 0, 0, 0, 120])
    ..add([data.length >> 8, data.length & 0xff])
    ..add(data);
  return b.toBytes();
}

Uint8List _castAnswer({
  String instance = 'Chromecast-abc._googlecast._tcp.local',
  String fn = 'Salon',
  String md = 'Chromecast',
  String ca = '4101',
  String ip = '192.168.1.40',
}) {
  final txt = BytesBuilder();
  for (final entry in ['id=abc123', 'md=$md', 'fn=$fn', 'ca=$ca']) {
    final bytes = utf8.encode(entry);
    txt
      ..addByte(bytes.length)
      ..add(bytes);
  }
  final srv = BytesBuilder()
    ..add([0, 0, 0, 0, 0x1f, 0x49]) // priority, weight, port 8009
    ..add(_name('abc.local'));
  final b = BytesBuilder()
    ..add([0, 0, 0x84, 0, 0, 0, 0, 4, 0, 0, 0, 0])
    ..add(_record(_name(googleCastService), 12, _name(instance)))
    ..add(_record(_name(instance), 33, srv.toBytes()))
    ..add(_record(_name(instance), 16, txt.toBytes()))
    ..add(
      _record(_name('abc.local'), 1, ip.split('.').map(int.parse).toList()),
    );
  return b.toBytes();
}

void main() {
  group('LAN addresses', () {
    test('private IPv4 only', () {
      expect(isLanIPv4('192.168.1.2'), isTrue);
      expect(isLanIPv4('10.0.0.1'), isTrue);
      expect(isLanIPv4('172.20.3.4'), isTrue);
      expect(isLanIPv4('172.32.3.4'), isFalse);
      expect(isLanIPv4('8.8.8.8'), isFalse);
      expect(isLanIPv4('127.0.0.1'), isFalse);
      expect(isLanIPv4('192.168.1.256'), isFalse);
      expect(isLanIPv4('192.168.1'), isFalse);
      expect(isLanIPv4('evil.example'), isFalse);
      expect(isLanIPv4('192.168.01.1x'), isFalse);
    });
  });

  group('SSDP', () {
    test('the search asks for media renderers', () {
      final message = ssdpSearchMessage();
      expect(message, startsWith('M-SEARCH * HTTP/1.1\r\n'));
      expect(message, contains('ST: $mediaRendererType'));
      expect(message, endsWith('\r\n\r\n'));
    });

    test('reads a good answer', () {
      final answer = parseSsdpAnswer(
        'HTTP/1.1 200 OK\r\n'
            'CACHE-CONTROL: max-age=1800\r\n'
            'Location: http://192.168.1.30:9197/dmr\r\n'
            'ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n'
            'USN: uuid:1234::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n',
        '192.168.1.30',
      );
      expect(answer, isNotNull);
      expect(answer!.location.toString(), 'http://192.168.1.30:9197/dmr');
    });

    test('refuses hostile or useless answers', () {
      String answer(String location, {String st = mediaRendererType}) =>
          'HTTP/1.1 200 OK\r\nLOCATION: $location\r\nST: $st\r\n'
          'USN: uuid:x\r\n\r\n';
      // Points to another host than the sender (would send the phone away).
      expect(
        parseSsdpAnswer(answer('http://192.168.1.31/d'), '192.168.1.30'),
        isNull,
      );
      // Internet sender, HTTPS / file / credentials in the address.
      expect(parseSsdpAnswer(answer('http://8.8.8.8/d'), '8.8.8.8'), isNull);
      expect(
        parseSsdpAnswer(answer('file:///etc/passwd'), '192.168.1.30'),
        isNull,
      );
      expect(
        parseSsdpAnswer(answer('http://u:p@192.168.1.30/d'), '192.168.1.30'),
        isNull,
      );
      // Not a renderer.
      expect(
        parseSsdpAnswer(
          answer('http://192.168.1.30/d', st: 'upnp:rootdevice'),
          '192.168.1.30',
        ),
        isNull,
      );
      // Huge, garbage, no USN, byebye.
      expect(parseSsdpAnswer('A' * 5000, '192.168.1.30'), isNull);
      expect(parseSsdpAnswer('\u0000\u0001garbage', '192.168.1.30'), isNull);
      expect(
        parseSsdpAnswer(
          'HTTP/1.1 200 OK\r\nLOCATION: http://192.168.1.30/d\r\n'
              'ST: $mediaRendererType\r\n\r\n',
          '192.168.1.30',
        ),
        isNull,
      );
      expect(
        parseSsdpAnswer(
          'NOTIFY * HTTP/1.1\r\nLOCATION: http://192.168.1.30/d\r\n'
              'NT: $mediaRendererType\r\nNTS: ssdp:byebye\r\nUSN: uuid:x\r\n\r\n',
          '192.168.1.30',
        ),
        isNull,
      );
    });
  });

  group('DLNA description', () {
    final location = Uri.parse('http://192.168.1.30:9197/dmr');

    test('finds the renderer and its two services', () {
      final device = parseDlnaDescription(_description, location)!;
      expect(device.id, 'dlna:uuid:1234-abcd');
      expect(device.name, '[TV] Samsung Q80 Salon');
      expect(device.kind, CastKind.dlna);
      expect(device.type, CastDeviceType.tv);
      expect(
        device.dlna!.avTransport.toString(),
        'http://192.168.1.30:9197/upnp/control/AVTransport1',
      );
      expect(
        device.dlna!.renderingControl.toString(),
        'http://192.168.1.30:9197/upnp/control/RenderingControl1',
      );
    });

    test('a speaker without TV words is a speaker', () {
      final device = parseDlnaDescription(
        _description
            .replaceAll('[TV] Samsung Q80 Salon', 'Cuisine')
            .replaceAll('QE55Q80', 'Play:1')
            .replaceAll('Samsung Electronics', 'Sonos'),
        location,
      )!;
      expect(device.type, CastDeviceType.speaker);
    });

    test('refuses control addresses on another host, broken XML', () {
      expect(
        parseDlnaDescription(
          _description.replaceAll(
            'upnp/control/AVTransport1',
            'http://10.0.0.9/steal',
          ),
          location,
        ),
        isNull,
      );
      expect(parseDlnaDescription('<root><device>', location), isNull);
      expect(parseDlnaDescription('not xml at all', location), isNull);
      expect(
        parseDlnaDescription(
          _description.replaceAll('AVTransport:1', 'ConnectionManager:1'),
          location,
        ),
        isNull,
      );
    });

    test('strips control characters and cuts long names', () {
      final device = parseDlnaDescription(
        _description.replaceAll(
          '[TV] Samsung Q80 Salon',
          'Bad\u0007Name ${'x' * 200}',
        ),
        location,
      )!;
      expect(device.name.contains('\u0007'), isFalse);
      expect(device.name.length, lessThanOrEqualTo(60));
    });
  });

  group('SOAP and DIDL-Lite', () {
    test('escapes everything that goes in XML', () {
      expect(
        xmlEscape('Tom & "Jerry" <3 \'x\''),
        'Tom &amp; &quot;Jerry&quot; &lt;3 &apos;x&apos;',
      );
      expect(xmlEscape('a\u0001b'), 'ab');
    });

    test('the DIDL-Lite card of a song', () {
      final didl = buildDidlLite(
        const CastMedia(
          url: 'http://192.168.1.5:4000/k/1',
          contentType: 'audio/mp4',
          title: 'Rock & Roll <Live>',
          artist: 'AC/DC',
          album: 'Album',
          artUrl: 'http://192.168.1.5:4000/k/2',
          duration: Duration(minutes: 3, seconds: 5),
        ),
      );
      expect(
        didl,
        contains('<dc:title>Rock &amp; Roll &lt;Live&gt;</dc:title>'),
      );
      expect(didl, contains('<upnp:artist>AC/DC</upnp:artist>'));
      expect(didl, contains('http-get:*:audio/mp4:DLNA.ORG_OP=01'));
      expect(didl, contains('duration="0:03:05.000"'));
      expect(didl, contains('object.item.audioItem.musicTrack'));
    });

    test('SetAVTransportURI carries the card escaped once more', () {
      final didl = buildDidlLite(
        const CastMedia(
          url: 'http://x/1',
          contentType: 'audio/mpeg',
          title: 'A',
        ),
      );
      final call = buildSoapCall(avTransportType, 'SetAVTransportURI', {
        'InstanceID': '0',
        'CurrentURI': 'http://x/1?a=1&b=2',
        'CurrentURIMetaData': didl,
      });
      expect(call.soapAction, '"$avTransportType#SetAVTransportURI"');
      expect(
        call.body,
        contains('<CurrentURI>http://x/1?a=1&amp;b=2</CurrentURI>'),
      );
      expect(call.body, contains('&lt;DIDL-Lite'));
      expect(call.body, isNot(contains('<DIDL-Lite')));
    });

    test('reads answers and faults', () {
      const ok =
          '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
          '<s:Body><u:GetTransportInfoResponse xmlns:u="$avTransportType">'
          '<CurrentTransportState>PLAYING</CurrentTransportState>'
          '<CurrentTransportStatus>OK</CurrentTransportStatus>'
          '</u:GetTransportInfoResponse></s:Body></s:Envelope>';
      final answer = parseSoapAnswer(ok)!;
      expect(answer.fault, isNull);
      expect(answer.values['CurrentTransportState'], 'PLAYING');
      expect(
        dlnaTransportState(answer.values['CurrentTransportState']),
        CastPlayerState.playing,
      );

      const fault =
          '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
          '<s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring>'
          '<detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0">'
          '<errorCode>714</errorCode><errorDescription>Illegal MIME-type</errorDescription>'
          '</UPnPError></detail></s:Fault></s:Body></s:Envelope>';
      final failed = parseSoapAnswer(fault)!;
      expect(failed.fault!.code, 714);
      expect(failed.fault!.description, 'Illegal MIME-type');

      expect(parseSoapAnswer('<html>nope'), isNull);
      expect(parseSoapAnswer('x' * 70000), isNull);
      expect(dlnaTransportState('WHATEVER'), isNull);
    });

    test('UPnP times', () {
      expect(
        upnpTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(upnpTime(-const Duration(seconds: 3)), '0:00:00');
      expect(parseUpnpTime('0:03:25'), const Duration(minutes: 3, seconds: 25));
      expect(
        parseUpnpTime('00:00:01.500'),
        const Duration(seconds: 1, milliseconds: 500),
      );
      expect(parseUpnpTime('NOT_IMPLEMENTED'), isNull);
      expect(parseUpnpTime('0:99:00'), isNull);
      expect(parseUpnpTime(null), isNull);
    });
  });

  group('mDNS', () {
    test('the question for Google Cast devices', () {
      final query = buildMdnsQuery();
      expect(query.sublist(0, 12), [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
      expect(query.sublist(query.length - 4), [0, 12, 0x80, 1]);
      // Our own question is not an answer.
      expect(parseMdnsPacket(query), isEmpty);
    });

    test('reads a Chromecast answer', () {
      final records = parseMdnsPacket(_castAnswer());
      final devices = castDevicesFromRecords(records, '192.168.1.40');
      expect(devices, hasLength(1));
      final device = devices.single;
      expect(device.id, 'cc:abc123');
      expect(device.name, 'Salon');
      expect(device.host, '192.168.1.40');
      expect(device.port, 8009);
      expect(device.type, CastDeviceType.tv);
    });

    test('speakers and groups by their capabilities and model', () {
      final speaker = castDevicesFromRecords(
        parseMdnsPacket(_castAnswer(md: 'Google Nest Mini', ca: '199172')),
        '192.168.1.40',
      ).single;
      expect(speaker.type, CastDeviceType.speaker);
      final group = castDevicesFromRecords(
        parseMdnsPacket(_castAnswer(md: 'Google Cast Group', ca: '2084')),
        '192.168.1.40',
      ).single;
      expect(group.type, CastDeviceType.group);
    });

    test('an address off the home network falls back to the sender', () {
      final devices = castDevicesFromRecords(
        parseMdnsPacket(_castAnswer(ip: '8.8.8.8')),
        '192.168.1.41',
      );
      expect(devices.single.host, '192.168.1.41');
      expect(
        castDevicesFromRecords(
          parseMdnsPacket(_castAnswer()),
          '8.8.8.8',
        ).single.host,
        '192.168.1.40',
      );
    });

    test('broken and hostile packets give nothing, never throw', () {
      final good = _castAnswer();
      for (var cut = 0; cut < good.length; cut += 7) {
        expect(
          () => castDevicesFromRecords(
            parseMdnsPacket(Uint8List.sublistView(good, 0, cut)),
            '192.168.1.40',
          ),
          returnsNormally,
        );
      }
      // A name that points to itself (a compression loop).
      final loop = Uint8List.fromList([
        0, 0, 0x84, 0, 0, 0, 0, 1, 0, 0, 0, 0, //
        0xC0, 12, 0, 12, 0, 1, 0, 0, 0, 1, 0, 2, 0xC0, 12,
      ]);
      expect(parseMdnsPacket(loop), isEmpty);
      // Counts far above what the packet holds.
      final counts = Uint8List.fromList([
        0,
        0,
        0x84,
        0,
        0,
        0,
        0xff,
        0xff,
        0,
        0,
        0,
        0,
      ]);
      expect(parseMdnsPacket(counts), isEmpty);
      expect(parseMdnsPacket(Uint8List(3)), isEmpty);
      expect(parseMdnsPacket(Uint8List(10000)), isEmpty);
    });
  });

  group('CASTV2', () {
    const message = CastMessage(
      sourceId: 'sender-0',
      destinationId: 'receiver-0',
      namespace: nsReceiver,
      payloadUtf8: '{"type":"GET_STATUS","requestId":1}',
    );

    test('encodes and decodes a message', () {
      final decoded = decodeCastMessage(encodeCastMessage(message))!;
      expect(decoded.sourceId, 'sender-0');
      expect(decoded.destinationId, 'receiver-0');
      expect(decoded.namespace, nsReceiver);
      expect(decoded.json!['type'], 'GET_STATUS');
    });

    test('frames come out whole, in pieces or together', () {
      final frame = frameCastMessage(message);
      expect(ByteData.sublistView(frame).getUint32(0), frame.length - 4);
      final reader = CastFrameReader();
      final out = <CastMessage>[];
      for (var i = 0; i < frame.length; i += 5) {
        out.addAll(
          reader.add(
            frame.sublist(i, i + 5 > frame.length ? frame.length : i + 5),
          ),
        );
      }
      expect(out, hasLength(1));
      final two = CastFrameReader().add([...frame, ...frame]);
      expect(two, hasLength(2));
    });

    test('a frame too big is refused, junk is skipped', () {
      final reader = CastFrameReader();
      expect(
        () => reader.add([0x7f, 0xff, 0xff, 0xff, 1, 2, 3]),
        throwsFormatException,
      );
      expect(decodeCastMessage(Uint8List.fromList([0xff, 0xff, 0xff])), isNull);
      expect(decodeCastMessage(Uint8List.fromList([0x12, 0x7f, 1])), isNull);
      expect(CastFrameReader().add([0, 0, 0, 3, 0xff, 0xff, 0xff]), isEmpty);
    });

    test('the LOAD message of the Default Media Receiver', () {
      final payload = castLoadPayload(
        const CastMedia(
          url: 'http://192.168.1.5:4000/k/1',
          contentType: 'audio/webm',
          title: 'Song',
          artist: 'Artist',
          artUrl: 'https://i.ytimg.com/x.jpg',
          duration: Duration(seconds: 200),
        ),
        requestId: 7,
        startAt: const Duration(seconds: 42),
      );
      expect(payload['type'], 'LOAD');
      expect(payload['currentTime'], 42);
      final media = payload['media']! as Map;
      expect(media['contentType'], 'audio/webm');
      expect(media['streamType'], 'BUFFERED');
      expect((media['metadata']! as Map)['metadataType'], 3);
      expect(jsonEncode(payload), contains('i.ytimg.com'));
    });

    test('reads MEDIA_STATUS', () {
      CastStatus? read(Map<String, dynamic> entry) => parseCastMediaStatus({
        'type': 'MEDIA_STATUS',
        'status': [entry],
      })?.status;
      final playing = read({
        'mediaSessionId': 3,
        'playerState': 'PLAYING',
        'currentTime': 12.5,
        'media': {'duration': 200},
        'volume': {'level': 0.4, 'muted': false},
      })!;
      expect(playing.state, CastPlayerState.playing);
      expect(playing.position, const Duration(milliseconds: 12500));
      expect(playing.duration, const Duration(seconds: 200));
      expect(playing.volume, 0.4);
      expect(
        read({'playerState': 'IDLE', 'idleReason': 'FINISHED'})!.state,
        CastPlayerState.finished,
      );
      expect(
        read({'playerState': 'IDLE', 'idleReason': 'ERROR'})!.state,
        CastPlayerState.failed,
      );
      expect(
        read({'playerState': 'IDLE', 'idleReason': 'INTERRUPTED'})!.state,
        CastPlayerState.idle,
      );
      // Hostile numbers.
      final weird = read({
        'playerState': 42,
        'currentTime': double.infinity,
        'volume': {'level': 7},
      })!;
      expect(weird.state, CastPlayerState.idle);
      expect(weird.position, Duration.zero);
      expect(weird.volume, 1);
      expect(parseCastMediaStatus({'status': []}), isNull);
      expect(parseCastMediaStatus({'status': 'x'}), isNull);
    });

    test('reads RECEIVER_STATUS', () {
      final status = parseCastReceiverStatus({
        'status': {
          'volume': {'level': 0.25},
          'applications': [
            {
              'appId': defaultMediaReceiverId,
              'transportId': 'web-5',
              'sessionId': 'abc',
            },
          ],
        },
      });
      expect(status.volume, 0.25);
      expect(status.transportId, 'web-5');
      expect(status.sessionId, 'abc');
      final other = parseCastReceiverStatus({
        'status': {
          'applications': [
            {'appId': '233637DE', 'transportId': 'x', 'sessionId': 'y'},
          ],
        },
      });
      expect(other.transportId, isNull);
      expect(other.otherApp, isTrue);
      expect(parseCastReceiverStatus({'status': 3}).transportId, isNull);
    });
  });
}
