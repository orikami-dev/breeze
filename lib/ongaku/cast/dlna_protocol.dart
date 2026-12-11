/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: the words of DLNA/UPnP, without any network. SSDP search
/// and its answers, a renderer's description, the SOAP calls of
/// AVTransport and RenderingControl, and the DIDL-Lite card of a song.
/// Everything a device sends is checked: an answer from the network is
/// never trusted to be well formed.
library;

import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:xml/xml.dart';

const ssdpAddress = '239.255.255.250';
const ssdpPort = 1900;
const mediaRendererType = 'urn:schemas-upnp-org:device:MediaRenderer:1';
const avTransportType = 'urn:schemas-upnp-org:service:AVTransport:1';
const renderingControlType = 'urn:schemas-upnp-org:service:RenderingControl:1';

/// Biggest SSDP datagram read, description and SOAP answer accepted.
const maxSsdpBytes = 4096;
const maxDescriptionBytes = 256 * 1024;
const maxSoapBytes = 64 * 1024;

/// The M-SEARCH datagram for media renderers.
String ssdpSearchMessage({int mx = 2}) =>
    'M-SEARCH * HTTP/1.1\r\n'
    'HOST: $ssdpAddress:$ssdpPort\r\n'
    'MAN: "ssdp:discover"\r\n'
    'MX: $mx\r\n'
    'ST: $mediaRendererType\r\n'
    '\r\n';

/// A private IPv4 address of a home network (10/8, 172.16/12, 192.168/16,
/// 169.254/16). The cast code talks to nothing else.
bool isLanIPv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final n = <int>[];
  for (final p in parts) {
    if (p.isEmpty || p.length > 3 || !RegExp(r'^\d+$').hasMatch(p)) {
      return false;
    }
    final v = int.parse(p);
    if (v > 255) return false;
    n.add(v);
  }
  return n[0] == 10 ||
      (n[0] == 172 && n[1] >= 16 && n[1] <= 31) ||
      (n[0] == 192 && n[1] == 168) ||
      (n[0] == 169 && n[1] == 254);
}

/// An SSDP answer worth a look: where the description is and who sent it.
class SsdpAnswer {
  const SsdpAnswer({required this.location, required this.usn});
  final Uri location;
  final String usn;
}

/// Reads an answer to [ssdpSearchMessage] (or a NOTIFY) received from
/// [senderHost]. Null when it is not a media renderer, is malformed, too
/// big, or points somewhere other than the device that sent it (a device
/// must not send the phone to another address).
SsdpAnswer? parseSsdpAnswer(String text, String senderHost) {
  if (text.length > maxSsdpBytes || !isLanIPv4(senderHost)) return null;
  final lines = text.split(RegExp(r'\r?\n'));
  if (lines.isEmpty) return null;
  final first = lines.first.trim().toUpperCase();
  if (!first.startsWith('HTTP/1.1 200') && !first.startsWith('NOTIFY ')) {
    return null;
  }
  final headers = <String, String>{};
  for (final line in lines.skip(1)) {
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    if (key.length > 64 || value.length > 1024) return null;
    headers.putIfAbsent(key, () => value);
  }
  final kind = headers['st'] ?? headers['nt'] ?? '';
  if (!kind.contains('MediaRenderer') && !kind.contains('AVTransport')) {
    return null;
  }
  if ((headers['nts'] ?? '').contains('byebye')) return null;
  final location = Uri.tryParse(headers['location'] ?? '');
  if (location == null ||
      !location.isScheme('http') ||
      location.host != senderHost ||
      location.userInfo.isNotEmpty) {
    return null;
  }
  final usn = headers['usn'] ?? '';
  if (usn.isEmpty) return null;
  return SsdpAnswer(location: location, usn: usn);
}

String _cleanName(String value, {int max = 60}) {
  final text = value
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length <= max ? text : '${text.substring(0, max - 1)}…';
}

Iterable<XmlElement> _byName(XmlNode node, String local) => node.descendants
    .whereType<XmlElement>()
    .where((e) => e.name.local == local);

String? _childText(XmlElement element, String local) {
  for (final child in element.childElements) {
    if (child.name.local == local) return child.innerText.trim();
  }
  return null;
}

final _tvWords = RegExp(
  r'\b(tv|télé|tele|bravia|webos|tizen|vidaa|roku|fire ?tv|android ?tv|'
  r'google ?tv|smart ?view|viera|aquos|philips ?tv|kdl|oled|qled)\b',
  caseSensitive: false,
);

/// The renderer described by [xmlText], fetched from [location]. Null when
/// it has no AVTransport, or when its control addresses leave the device.
CastDevice? parseDlnaDescription(String xmlText, Uri location) {
  if (xmlText.length > maxDescriptionBytes) return null;
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xmlText);
  } catch (_) {
    return null;
  }
  final base = () {
    final urlBase = _byName(doc, 'URLBase').firstOrNull?.innerText.trim();
    final parsed = urlBase == null ? null : Uri.tryParse(urlBase);
    return parsed != null &&
            parsed.isScheme('http') &&
            parsed.host == location.host
        ? parsed
        : location;
  }();
  Uri? resolve(String? path) {
    if (path == null || path.isEmpty || path.length > 512) return null;
    final Uri uri;
    try {
      uri = base.resolve(path);
    } catch (_) {
      return null;
    }
    if (!uri.isScheme('http') || uri.host != location.host) return null;
    return uri;
  }

  for (final device in _byName(doc, 'device')) {
    final type = _childText(device, 'deviceType') ?? '';
    if (!type.contains('MediaRenderer')) continue;
    Uri? av;
    Uri? rc;
    final services = device.childElements
        .where((e) => e.name.local == 'serviceList')
        .expand((list) => list.childElements)
        .where((e) => e.name.local == 'service');
    for (final service in services) {
      final serviceType = _childText(service, 'serviceType') ?? '';
      final control = resolve(_childText(service, 'controlURL'));
      if (control == null) continue;
      if (serviceType.contains(':AVTransport:')) av ??= control;
      if (serviceType.contains(':RenderingControl:')) rc ??= control;
    }
    if (av == null) continue;
    final udn = _childText(device, 'UDN') ?? '';
    final name = _cleanName(_childText(device, 'friendlyName') ?? '');
    final model = _cleanName(
      [
        _childText(device, 'manufacturer') ?? '',
        _childText(device, 'modelName') ?? '',
      ].where((s) => s.isNotEmpty).join(' '),
    );
    if (udn.isEmpty || udn.length > 128 || name.isEmpty) return null;
    final looksTv = _tvWords.hasMatch('$name $model');
    return CastDevice(
      id: 'dlna:$udn',
      name: name,
      kind: CastKind.dlna,
      type: looksTv ? CastDeviceType.tv : CastDeviceType.speaker,
      host: location.host,
      port: location.hasPort ? location.port : 80,
      model: model.isEmpty ? null : model,
      dlna: DlnaEndpoints(avTransport: av, renderingControl: rc),
    );
  }
  return null;
}

/// Text made safe inside XML (elements and attributes).
String xmlEscape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;')
    // Control characters are not allowed in XML 1.0.
    .replaceAll(RegExp(r'[\u0000-\u0008\u000b\u000c\u000e-\u001f]'), '');

/// `H:MM:SS` as UPnP writes times.
String upnpTime(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// Reads `H+:MM:SS[.fff]` (or `NOT_IMPLEMENTED`, empty: null).
Duration? parseUpnpTime(String? text) {
  if (text == null) return null;
  final match = RegExp(r'^\s*(\d{1,4}):(\d{1,2}):(\d{1,2})(?:\.(\d{1,6}))?\s*$')
      .firstMatch(text);
  if (match == null) return null;
  final h = int.parse(match.group(1)!);
  final m = int.parse(match.group(2)!);
  final s = int.parse(match.group(3)!);
  if (m > 59 || s > 59) return null;
  final frac = match.group(4);
  final ms = frac == null
      ? 0
      : int.parse(frac.padRight(3, '0').substring(0, 3));
  return Duration(hours: h, minutes: m, seconds: s, milliseconds: ms);
}

/// The fourth field of `protocolInfo`: open (range requests) and
/// streaming, the flags most renderers want for a plain HTTP file.
const dlnaContentFeatures =
    'DLNA.ORG_OP=01;DLNA.ORG_CI=0;'
    'DLNA.ORG_FLAGS=01700000000000000000000000000000';

/// The DIDL-Lite card of [media] (title, artist, album, cover, address).
String buildDidlLite(CastMedia media) {
  final b = StringBuffer()
    ..write(
      '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
      'xmlns:dlna="urn:schemas-dlna-org:metadata-1-0/">'
      '<item id="1" parentID="0" restricted="1">',
    )
    ..write('<dc:title>${xmlEscape(media.title)}</dc:title>');
  final artist = media.artist;
  if (artist != null && artist.isNotEmpty) {
    b
      ..write('<dc:creator>${xmlEscape(artist)}</dc:creator>')
      ..write('<upnp:artist>${xmlEscape(artist)}</upnp:artist>');
  }
  final album = media.album;
  if (album != null && album.isNotEmpty) {
    b.write('<upnp:album>${xmlEscape(album)}</upnp:album>');
  }
  final art = media.artUrl;
  if (art != null && art.isNotEmpty) {
    b.write(
      '<upnp:albumArtURI dlna:profileID="JPEG_TN">${xmlEscape(art)}'
      '</upnp:albumArtURI>',
    );
  }
  b.write(
    media.live
        ? '<upnp:class>object.item.audioItem.audioBroadcast</upnp:class>'
        : '<upnp:class>object.item.audioItem.musicTrack</upnp:class>',
  );
  final duration = media.duration;
  final type = xmlEscape(media.contentType);
  b
    ..write('<res protocolInfo="http-get:*:$type:$dlnaContentFeatures"')
    ..write(duration == null ? '' : ' duration="${upnpTime(duration)}.000"')
    ..write('>${xmlEscape(media.url)}</res>')
    ..write('</item></DIDL-Lite>');
  return b.toString();
}

/// A SOAP call: the body and the SOAPACTION header.
({String body, String soapAction}) buildSoapCall(
  String serviceType,
  String action,
  Map<String, String> arguments,
) {
  final args = StringBuffer();
  arguments.forEach((k, v) => args.write('<$k>${xmlEscape(v)}</$k>'));
  final body =
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body><u:$action xmlns:u="$serviceType">$args</u:$action>'
      '</s:Body></s:Envelope>';
  return (body: body, soapAction: '"$serviceType#$action"');
}

/// The values of a SOAP answer (`<CurrentTransportState>PLAYING</...>`),
/// or a [SoapFault] when the renderer refused.
class SoapAnswer {
  const SoapAnswer(this.values, {this.fault});
  final Map<String, String> values;
  final SoapFault? fault;
}

class SoapFault {
  const SoapFault(this.code, this.description);
  final int? code;
  final String description;
  @override
  String toString() => 'UPnP error $code $description';
}

SoapAnswer? parseSoapAnswer(String text) {
  if (text.length > maxSoapBytes) return null;
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } catch (_) {
    return null;
  }
  final fault = _byName(doc, 'Fault').firstOrNull;
  if (fault != null) {
    final code = int.tryParse(
      _byName(fault, 'errorCode').firstOrNull?.innerText.trim() ?? '',
    );
    final description = _cleanName(
      _byName(fault, 'errorDescription').firstOrNull?.innerText ??
          _byName(fault, 'faultstring').firstOrNull?.innerText ??
          '',
      max: 120,
    );
    return SoapAnswer(const {}, fault: SoapFault(code, description));
  }
  final body = _byName(doc, 'Body').firstOrNull;
  final response = body?.childElements.firstOrNull;
  if (response == null) return null;
  final values = <String, String>{};
  for (final child in response.childElements) {
    final value = child.innerText;
    if (value.length > 8192) continue;
    values[child.name.local] = value.trim();
  }
  return SoapAnswer(values);
}

/// AVTransport's `CurrentTransportState` as a player state.
CastPlayerState? dlnaTransportState(String? value) => switch (value) {
  'PLAYING' => CastPlayerState.playing,
  'PAUSED_PLAYBACK' || 'PAUSED_RECORDING' => CastPlayerState.paused,
  'TRANSITIONING' => CastPlayerState.buffering,
  'STOPPED' || 'NO_MEDIA_PRESENT' => CastPlayerState.idle,
  _ => null,
};
