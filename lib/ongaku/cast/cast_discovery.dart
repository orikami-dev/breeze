/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: finds TVs and speakers on the home network, only while
/// someone looks (the output list is open) or a device plays (battery).
/// Google Cast devices answer an mDNS question, DLNA renderers an SSDP
/// search; both questions stay on the local network.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/dlna_protocol.dart';
import 'package:musify/ongaku/cast/mdns_protocol.dart';
import 'package:ongaku_android/diffuser.dart';

typedef CastDescriptionFetcher = Future<String?> Function(Uri location);

/// Gets a renderer's description: 4 s, 256 KB at most.
Future<String?> fetchDlnaDescription(
  Uri location, {
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    // Breeze 3.0.3: no redirect. [location] was checked to be the device
    // that answered; a redirect would send the phone anywhere else.
    final request = http.Request('GET', location)
      ..followRedirects = false
      ..headers['User-Agent'] = 'Breeze/3.0 UPnP/1.0';
    final response = await c.send(request).timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) return null;
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 4),
    )) {
      bytes.addAll(chunk);
      if (bytes.length > maxDescriptionBytes) return null;
    }
    return utf8.decode(bytes, allowMalformed: true);
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

class CastDiscovery {
  CastDiscovery({
    CastDescriptionFetcher? describe,
    this.forgetAfter = const Duration(seconds: 45),
  }) : _describe = describe ?? fetchDlnaDescription;

  static final instance = CastDiscovery();

  final CastDescriptionFetcher _describe;
  final Duration forgetAfter;

  /// The devices found, TVs first, then by name.
  final devices = ValueNotifier<List<CastDevice>>(const []);

  /// True for the first seconds of a search.
  final searching = ValueNotifier<bool>(false);

  final _found = <String, CastDevice>{};
  final _described = <String, DateTime>{};
  final _describing = <String>{};
  int _users = 0;
  RawDatagramSocket? _mdns;
  RawDatagramSocket? _mdnsListen;
  RawDatagramSocket? _ssdp;
  Timer? _timer;
  Timer? _searchingTimer;
  int _round = 0;

  /// The device being cast to stays in the list even when it stops
  /// answering for a moment.
  String? keepId;

  /// Starts searching (counted: [release] as many times).
  void hold() {
    if (_users++ == 0) unawaited(_start());
  }

  void release() {
    if (_users == 0) return;
    if (--_users == 0) unawaited(_stop());
  }

  /// Searches again now (pull to refresh, list reopened).
  void refresh() {
    if (_users == 0) return;
    _search();
  }

  Future<void> _start() async {
    await BreezeCastNative.setMulticast(on: true);
    try {
      _mdns = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _mdns!.listen((event) => _read(_mdns, event, _onMdns));
    } catch (e) {
      debugPrint('Breeze cast: mDNS socket: $e');
    }
    try {
      // Devices that ignore the "answer me directly" rule announce on the
      // group; listen there too when the port is free to share.
      final listen = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        mdnsPort,
      );
      listen.joinMulticast(InternetAddress(mdnsAddress));
      listen.listen((event) => _read(listen, event, _onMdns));
      _mdnsListen = listen;
    } catch (_) {
      // Taken by the system: the direct answers are enough.
    }
    try {
      _ssdp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _ssdp!.listen((event) => _read(_ssdp, event, _onSsdp));
    } catch (e) {
      debugPrint('Breeze cast: SSDP socket: $e');
    }
    if (_users == 0) {
      await _stop();
      return;
    }
    _round = 0;
    _search();
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      _round++;
      // 0, 1.5, 4.5 s, then every 12 s.
      if (_round == 1 || _round == 3 || _round % 8 == 0) _search();
      _prune();
    });
  }

  void _search() {
    searching.value = true;
    _searchingTimer?.cancel();
    _searchingTimer = Timer(const Duration(seconds: 5), () {
      searching.value = false;
    });
    try {
      _mdns?.send(buildMdnsQuery(), InternetAddress(mdnsAddress), mdnsPort);
    } catch (_) {}
    try {
      final message = utf8.encode(ssdpSearchMessage());
      _ssdp?.send(message, InternetAddress(ssdpAddress), ssdpPort);
    } catch (_) {}
  }

  void _read(
    RawDatagramSocket? socket,
    RawSocketEvent event,
    void Function(Uint8List data, String sender) handle,
  ) {
    if (event != RawSocketEvent.read || socket == null) return;
    for (var i = 0; i < 32; i++) {
      final datagram = socket.receive();
      if (datagram == null) return;
      if (datagram.address.type != InternetAddressType.IPv4) continue;
      try {
        handle(datagram.data, datagram.address.address);
      } catch (_) {}
    }
  }

  void _onMdns(Uint8List data, String sender) {
    final records = parseMdnsPacket(data);
    if (records.isEmpty) return;
    for (final device in castDevicesFromRecords(records, sender)) {
      addDevice(device);
    }
  }

  void _onSsdp(Uint8List data, String sender) {
    if (data.length > maxSsdpBytes) return;
    final answer = parseSsdpAnswer(
      utf8.decode(data, allowMalformed: true),
      sender,
    );
    if (answer != null) unawaited(onSsdpAnswer(answer));
  }

  /// Reads the description of a renderer that answered (once in a while
  /// per address; a known one is just marked as seen).
  @visibleForTesting
  Future<void> onSsdpAnswer(SsdpAnswer answer) async {
    final key = answer.location.toString();
    final known = _found.values
        .where((d) => d.kind == CastKind.dlna && d.host == answer.location.host)
        .toList();
    final last = _described[key];
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 5) &&
        known.isNotEmpty) {
      for (final device in known) {
        device.lastSeen = DateTime.now();
      }
      return;
    }
    // Breeze 3.0.3: at most [_maxDescribed] descriptions remembered (old
    // ones leave in [_prune]).
    if (_described.length >= _maxDescribed) return;
    if (!_describing.add(key) || _describing.length > 16) {
      _describing.remove(key);
      return;
    }
    try {
      final text = await _describe(answer.location);
      if (text == null) return;
      final device = parseDlnaDescription(text, answer.location);
      if (device == null) return;
      _described[key] = DateTime.now();
      addDevice(device);
    } finally {
      _describing.remove(key);
    }
  }

  /// Breeze 3.0.3: devices listed at most. A home has a handful; a device
  /// that answers under endless names must not fill the list and the
  /// memory.
  static const maxDevices = 48;
  static const _maxDescribed = 256;

  /// Adds or refreshes [device] in the list.
  @visibleForTesting
  void addDevice(CastDevice device) {
    final previous = _found[device.id];
    if (previous != null &&
        previous.name == device.name &&
        previous.host == device.host &&
        previous.port == device.port) {
      previous.lastSeen = DateTime.now();
      return;
    }
    if (previous == null && _found.length >= maxDevices) return;
    // A Google Cast TV is often a DLNA renderer too: keep one row.
    if (device.kind == CastKind.dlna &&
        _found.values.any(
          (d) => d.kind == CastKind.chromecast && d.host == device.host,
        )) {
      return;
    }
    if (device.kind == CastKind.chromecast) {
      _found.removeWhere(
        (_, d) => d.kind == CastKind.dlna && d.host == device.host,
      );
    }
    _found[device.id] = device;
    _publish();
  }

  void _prune() {
    final now = DateTime.now();
    final before = _found.length;
    _found.removeWhere(
      (id, d) => id != keepId && now.difference(d.lastSeen) > forgetAfter,
    );
    _described.removeWhere(
      (_, at) => now.difference(at) > const Duration(minutes: 5),
    );
    if (_found.length != before) _publish();
  }

  void _publish() {
    final list = _found.values.toList()
      ..sort((a, b) {
        final type = a.type.index.compareTo(b.type.index);
        return type != 0
            ? type
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    devices.value = List.unmodifiable(list);
  }

  CastDevice? byId(String id) => _found[id];

  Future<void> _stop() async {
    _timer?.cancel();
    _timer = null;
    _searchingTimer?.cancel();
    searching.value = false;
    _mdns?.close();
    _mdnsListen?.close();
    _ssdp?.close();
    _mdns = null;
    _mdnsListen = null;
    _ssdp = null;
    await BreezeCastNative.setMulticast(on: false);
  }
}
