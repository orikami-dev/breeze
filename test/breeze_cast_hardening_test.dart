// Breeze 3.0.3 (security): the cast code facing a hostile device of the
// home network: no redirect followed, answers read up to their limit and
// no further, a list of devices that cannot grow for ever.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/cast/cast_discovery.dart';
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/dlna_connection.dart';
import 'package:musify/ongaku/cast/dlna_protocol.dart';

final _renderer = CastDevice(
  id: 'dlna:uuid:1',
  name: 'Cuisine',
  kind: CastKind.dlna,
  type: CastDeviceType.speaker,
  host: '192.168.1.30',
  port: 9197,
  dlna: DlnaEndpoints(avTransport: Uri.parse('http://192.168.1.30:9197/av')),
);

String _soap(String inner) =>
    '<?xml version="1.0"?><s:Envelope '
    'xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
    '<u:R xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">$inner</u:R>'
    '</s:Body></s:Envelope>';

void main() {
  group('a renderer description', () {
    final location = Uri.parse('http://192.168.1.30:9197/desc.xml');

    test('is asked for without following redirects', () async {
      http.BaseRequest? seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response('<root/>', 200);
      });
      expect(await fetchDlnaDescription(location, client: client), '<root/>');
      expect(seen!.followRedirects, isFalse);
    });

    test('that redirects elsewhere is dropped', () async {
      final asked = <Uri>[];
      final client = MockClient((request) async {
        asked.add(request.url);
        return http.Response(
          '',
          302,
          headers: {'location': 'http://127.0.0.1:41397/art/x'},
        );
      });
      expect(await fetchDlnaDescription(location, client: client), isNull);
      expect(asked, [location]);
    });

    test('larger than the limit is dropped', () async {
      final client = MockClient(
        (_) async => http.Response('x' * (maxDescriptionBytes + 1), 200),
      );
      expect(await fetchDlnaDescription(location, client: client), isNull);
    });
  });

  group('a renderer answer', () {
    test('is asked for without following redirects', () async {
      final seen = <http.BaseRequest>[];
      final client = MockClient((request) async {
        seen.add(request);
        return http.Response(
          _soap('<CurrentTransportState>STOPPED</CurrentTransportState>'),
          200,
        );
      });
      final dlna = DlnaConnection(
        _renderer,
        client: client,
        pollEvery: const Duration(hours: 1),
      );
      await dlna.connect();
      await dlna.close();
      expect(seen, isNotEmpty);
      for (final request in seen) {
        expect(request.method, 'POST');
        expect(request.followRedirects, isFalse);
        expect(request.headers['Content-Type'], startsWith('text/xml'));
      }
      expect(seen.first.headers['SOAPACTION'], contains('GetTransportInfo'));
    });

    test('that never ends stops being read at the limit', () async {
      var sent = 0;
      final client = MockClient.streaming((request, _) async {
        // 16 MB if it were read to the end.
        final body = Stream<List<int>>.periodic(Duration.zero, (_) {
          sent += 4096;
          return List<int>.filled(4096, 0x20);
        }).take(4096);
        return http.StreamedResponse(body, 200);
      });
      final dlna = DlnaConnection(
        _renderer,
        client: client,
        pollEvery: const Duration(hours: 1),
      );
      await expectLater(dlna.connect(), throwsFormatException);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sent, lessThanOrEqualTo(maxSoapBytes + 2 * 4096));
      await dlna.close();
    });
  });

  group('the list of devices', () {
    CastDevice device(int n) => CastDevice(
      id: 'cc:fake$n',
      name: 'Device $n',
      kind: CastKind.chromecast,
      type: CastDeviceType.speaker,
      host: '192.168.1.66',
      port: 8009,
    );

    test('stops growing at its limit', () {
      final discovery = CastDiscovery(describe: (_) async => null);
      for (var n = 0; n < 500; n++) {
        discovery.addDevice(device(n));
      }
      expect(discovery.devices.value, hasLength(CastDiscovery.maxDevices));
      // A device already listed is still refreshed.
      final first = discovery.byId('cc:fake0')!;
      final before = first.lastSeen;
      discovery.addDevice(device(0));
      expect(first.lastSeen.isBefore(before), isFalse);
      expect(discovery.devices.value, hasLength(CastDiscovery.maxDevices));
    });

    test('remembers a limited number of descriptions', () async {
      var described = 0;
      final discovery = CastDiscovery(
        describe: (location) async {
          described++;
          return null;
        },
      );
      for (var n = 0; n < 40; n++) {
        await discovery.onSsdpAnswer(
          SsdpAnswer(
            location: Uri.parse('http://192.168.1.66:80/d$n.xml'),
            usn: 'uuid:$n',
          ),
        );
      }
      // Descriptions that give no device are not remembered: asked again.
      expect(described, 40);
    });
  });
}
