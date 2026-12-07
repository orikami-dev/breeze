/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';

/// Kind of network the phone uses for the internet.
enum NetworkKind { wifi, ethernet, cellular, other, none, unknown }

/// The network in use and whether the system counts its data.
class NetworkState {
  const NetworkState(this.kind, {this.metered = false});

  factory NetworkState.fromMap(Object? map) {
    if (map is! Map) return const NetworkState(NetworkKind.unknown);
    final type = map['type'];
    return NetworkState(
      NetworkKind.values.firstWhere(
        (k) => k.name == type,
        orElse: () => NetworkKind.unknown,
      ),
      metered: map['metered'] == true,
    );
  }

  final NetworkKind kind;
  final bool metered;

  @override
  bool operator ==(Object other) =>
      other is NetworkState && other.kind == kind && other.metered == metered;

  @override
  int get hashCode => Object.hash(kind, metered);

  @override
  String toString() => 'NetworkState(${kind.name}, metered: $metered)';
}

/// Android side of Ondéa's storage settings.
abstract final class OndeaStoragePlatform {
  static const _methods = MethodChannel('ondea/storage');
  static const _events = EventChannel('ondea/storage/network');

  /// The network in use now.
  static Future<NetworkState> network() async =>
      NetworkState.fromMap(await _methods.invokeMethod<Object?>('network'));

  /// The network in use, then each change.
  static Stream<NetworkState> networkChanges() =>
      _events.receiveBroadcastStream().map(NetworkState.fromMap);

  /// Free and total bytes of the volume holding [path], or null.
  static Future<({int free, int total})?> space(String path) async {
    final map = await _methods.invokeMethod<Map>('space', {'path': path});
    final free = map?['free'];
    final total = map?['total'];
    if (free is! int || total is! int) return null;
    return (free: free, total: total);
  }
}
