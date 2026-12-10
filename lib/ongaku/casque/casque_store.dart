/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: what « Appareils audio » keeps (Hive box 'settings'): the
/// known devices with their choices, and the two switches.
library;

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/casque/audio_device.dart';

const _devicesKey = 'breezeCasqueDevices';
const _resumeKey = 'breezeCasqueResumeOnReturn';
const _backgroundKey = 'breezeCasqueBackground';

T _read<T>(String key, T fallback) {
  try {
    final value = Hive.box('settings').get(key);
    return value is T ? value : fallback;
  } catch (_) {
    return fallback;
  }
}

void _write(String key, Object value) {
  try {
    Hive.box('settings').put(key, value);
  } catch (_) {
    // Box closed (tests): the value still holds for this run.
  }
}

Map<String, CasqueDevice> _readDevices() {
  final devices = <String, CasqueDevice>{};
  for (final entry in _read<Map>(_devicesKey, const {}).entries) {
    final device = CasqueDevice.fromMap(entry.key.toString(), entry.value);
    if (device != null) devices[device.id] = device;
  }
  return devices;
}

/// The known devices, by output id.
final ValueNotifier<Map<String, CasqueDevice>> casqueDevices =
    ValueNotifier<Map<String, CasqueDevice>>(_readDevices())..addListener(
      () => _write(_devicesKey, <String, dynamic>{
        for (final device in casqueDevices.value.values)
          device.id: device.toMap(),
      }),
    );

/// « Reprise au retour »: the music goes on when the headphones whose
/// removal paused it come back within a few minutes. Off by default.
final ValueNotifier<bool> casqueResumeOnReturn = ValueNotifier<bool>(
  _read(_resumeKey, false),
)..addListener(() => _write(_resumeKey, casqueResumeOnReturn.value));

/// « Même si Breeze est fermé »: a Bluetooth connection may start the app
/// (Android's « Appareils à proximité » permission). Off by default.
final ValueNotifier<bool> casqueBackgroundConnect = ValueNotifier<bool>(
  _read(_backgroundKey, false),
)..addListener(() => _write(_backgroundKey, casqueBackgroundConnect.value));

/// Reads everything again from the box (after a restored backup, in tests).
void casqueReload() {
  casqueDevices.value = _readDevices();
  casqueResumeOnReturn.value = _read(_resumeKey, false);
  casqueBackgroundConnect.value = _read(_backgroundKey, false);
}

void casqueUpdateDevice(String id, CasqueDevice Function(CasqueDevice) change) {
  final device = casqueDevices.value[id];
  if (device == null) return;
  casqueDevices.value = {...casqueDevices.value, id: change(device)};
}

/// « Oublier »: the device and its choices go; it comes back, new, the
/// next time it connects.
void casqueForgetDevice(String id) {
  if (!casqueDevices.value.containsKey(id)) return;
  casqueDevices.value = {...casqueDevices.value}..remove(id);
}

/// Whether a device has something to play when it connects.
bool casqueAnyRule(Map<String, CasqueDevice> devices) =>
    devices.values.any((device) => device.rule.action.plays);
