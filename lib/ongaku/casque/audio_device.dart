/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Appareils audio »: a headphone, earbuds, a speaker or a car
/// the phone played on, remembered with what the user chose for it. An
/// appareil is an output of the calibrated sound ([OutputRoute], the same
/// `id`): there is one notion of output in the app.
library;

import 'package:ongaku_sound/ongaku_sound.dart';

/// What the device is, for its icon (guessed from its name, the user can
/// change it).
enum CasqueKind { headphones, earbuds, speaker, car }

/// What happens when the device connects.
enum ConnectAction { nothing, resume, playlist, favorites, dailyMix, downloads }

class ConnectRule {
  const ConnectRule({
    this.action = ConnectAction.nothing,
    this.playlistId = '',
    this.playlistTitle = '',
    this.shuffle = false,
  });

  factory ConnectRule.fromMap(Object? value) {
    if (value is! Map) return const ConnectRule();
    final action = ConnectAction.values.firstWhere(
      (a) => a.name == value['action'],
      orElse: () => ConnectAction.nothing,
    );
    final id = _text(value['playlistId'], 200);
    // A playlist rule without its playlist does nothing.
    if (action == ConnectAction.playlist && id.isEmpty) {
      return const ConnectRule();
    }
    return ConnectRule(
      action: action,
      playlistId: action == ConnectAction.playlist ? id : '',
      playlistTitle: action == ConnectAction.playlist
          ? _text(value['playlistTitle'], 200)
          : '',
      shuffle: value['shuffle'] == true,
    );
  }

  final ConnectAction action;

  /// For [ConnectAction.playlist]: the playlist's id and its name when it
  /// was chosen (shown while the library loads, or if it is gone).
  final String playlistId;
  final String playlistTitle;
  final bool shuffle;

  /// Resuming keeps the order of what was playing.
  bool get canShuffle =>
      action != ConnectAction.nothing && action != ConnectAction.resume;

  ConnectRule copyWith({bool? shuffle}) => ConnectRule(
    action: action,
    playlistId: playlistId,
    playlistTitle: playlistTitle,
    shuffle: shuffle ?? this.shuffle,
  );

  Map<String, dynamic> toMap() => {
    'action': action.name,
    if (playlistId.isNotEmpty) 'playlistId': playlistId,
    if (playlistTitle.isNotEmpty) 'playlistTitle': playlistTitle,
    if (shuffle) 'shuffle': true,
  };

  @override
  bool operator ==(Object other) =>
      other is ConnectRule &&
      other.action == action &&
      other.playlistId == playlistId &&
      other.playlistTitle == playlistTitle &&
      other.shuffle == shuffle;

  @override
  int get hashCode => Object.hash(action, playlistId, playlistTitle, shuffle);
}

/// Bands of a profile: the calibrated sound's ten.
const casqueProfileBands = 10;

/// « Égaliseur automatique »: the correction of a headphone model (AutoEq),
/// already on the app's bands so it works offline.
class DeviceProfile {
  const DeviceProfile({
    required this.model,
    required this.folder,
    required this.gains,
    this.preamp = 0,
    this.enabled = true,
  });

  /// Null when [value] is not a whole, sane profile.
  static DeviceProfile? fromMap(Object? value) {
    if (value is! Map) return null;
    final model = _text(value['model'], 120);
    final folder = _text(value['folder'], 250);
    final list = value['gains'];
    if (model.isEmpty || list is! List || list.length != casqueProfileBands) {
      return null;
    }
    final gains = <double>[];
    for (final gain in list) {
      if (gain is! num || !gain.isFinite) return null;
      gains.add(gain.toDouble().clamp(-12.0, 12.0));
    }
    final preamp = value['preamp'];
    return DeviceProfile(
      model: model,
      folder: folder,
      gains: gains,
      preamp: preamp is num && preamp.isFinite
          ? preamp.toDouble().clamp(-30.0, 0.0)
          : 0,
      enabled: value['enabled'] != false,
    );
  }

  /// "Sennheiser HD 650".
  final String model;

  /// Its AutoEq folder ("oratory1990/over-ear").
  final String folder;

  /// dB per band of the calibrated sound, preamp included.
  final List<double> gains;
  final double preamp;

  /// Off: kept for the device, not applied.
  final bool enabled;

  DeviceProfile copyWith({bool? enabled}) => DeviceProfile(
    model: model,
    folder: folder,
    gains: gains,
    preamp: preamp,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toMap() => {
    'model': model,
    'folder': folder,
    'gains': gains,
    'preamp': preamp,
    'enabled': enabled,
  };
}

class CasqueDevice {
  const CasqueDevice({
    required this.id,
    required this.type,
    required this.name,
    required this.firstSeen,
    required this.lastSeen,
    this.kind,
    this.rule = const ConnectRule(),
    this.profile,
    this.proposalDeclined = false,
  });

  /// Null when [value] is not a device the app remembers.
  static CasqueDevice? fromMap(String id, Object? value) {
    if (value is! Map || !casqueRememberedId(id)) return null;
    final type = id.startsWith('bt:') ? OutputType.bluetooth : OutputType.wired;
    final first = _date(value['firstSeen']);
    final last = _date(value['lastSeen']) ?? first;
    if (last == null) return null;
    CasqueKind? kind;
    for (final k in CasqueKind.values) {
      if (k.name == value['kind']) kind = k;
    }
    return CasqueDevice(
      id: id,
      type: type,
      name: _text(value['name'], 120),
      kind: kind,
      firstSeen: first ?? last,
      lastSeen: last,
      rule: ConnectRule.fromMap(value['rule']),
      profile: DeviceProfile.fromMap(value['profile']),
      proposalDeclined: value['proposalDeclined'] == true,
    );
  }

  /// The output's id (`bt:<name>` or `wired:<name>`).
  final String id;
  final OutputType type;

  /// The name Android gives ("WH-1000XM4"); may be empty for a wired one.
  final String name;

  /// Chosen by the user; null: guessed from the name.
  final CasqueKind? kind;
  final DateTime firstSeen;
  final DateTime lastSeen;
  final ConnectRule rule;
  final DeviceProfile? profile;

  /// The user said no to the proposed model: not proposed again.
  final bool proposalDeclined;

  CasqueKind get shownKind => kind ?? guessCasqueKind(type, name);

  /// The profile to apply now, if any.
  DeviceProfile? get activeProfile =>
      profile != null && profile!.enabled ? profile : null;

  /// Nothing was chosen for it: forgetting it loses nothing.
  bool get untouched => !rule.action.plays && profile == null && kind == null;

  CasqueDevice copyWith({
    DateTime? lastSeen,
    ConnectRule? rule,
    CasqueKind? kind,
    DeviceProfile? profile,
    bool clearProfile = false,
    bool? proposalDeclined,
  }) => CasqueDevice(
    id: id,
    type: type,
    name: name,
    kind: kind ?? this.kind,
    firstSeen: firstSeen,
    lastSeen: lastSeen ?? this.lastSeen,
    rule: rule ?? this.rule,
    profile: clearProfile ? null : (profile ?? this.profile),
    proposalDeclined: proposalDeclined ?? this.proposalDeclined,
  );

  Map<String, dynamic> toMap() => {
    'name': name,
    if (kind != null) 'kind': kind!.name,
    'firstSeen': firstSeen.toIso8601String(),
    'lastSeen': lastSeen.toIso8601String(),
    if (rule.action.plays || rule.shuffle) 'rule': rule.toMap(),
    if (profile != null) 'profile': profile!.toMap(),
    if (proposalDeclined) 'proposalDeclined': true,
  };
}

extension ConnectActionPlays on ConnectAction {
  /// Starts or resumes music.
  bool get plays => this != ConnectAction.nothing;
}

String _text(Object? value, int max) {
  if (value is! String) return '';
  final text = value.replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ').trim();
  return text.length > max ? text.substring(0, max) : text;
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// An id the list keeps: Bluetooth and wired outputs. The phone's speaker
/// is not a device, and the car (Android Auto) has « Reprise en voiture ».
bool casqueRememberedId(String id) =>
    id.length <= 200 && (id.startsWith('bt:') || id.startsWith('wired:'));

/// Whether [route] is a device to remember.
bool casqueRemembers(OutputRoute route) =>
    (route.type == OutputType.bluetooth || route.type == OutputType.wired) &&
    casqueRememberedId(route.id);

/// Whether leaving [route] for the phone's speaker must pause the music.
bool casqueIsHeadphones(OutputRoute route) =>
    route.type == OutputType.bluetooth || route.type == OutputType.wired;

const _carWords = [
  'car', 'auto', 'voiture', 'audi', 'bmw', 'citroen', 'dacia', 'fiat', //
  'ford', 'honda', 'hyundai', 'kia', 'mazda', 'mercedes', 'mini', 'nissan', //
  'opel', 'peugeot', 'renault', 'seat', 'skoda', 'tesla', 'toyota', 'volvo', //
  'vw', 'volkswagen', 'sync', 'uconnect', 'carplay', 'mmi', 'mylink', //
  'carkit', 'handsfree',
];
const _speakerWords = [
  'speaker', 'enceinte', 'soundbar', 'boom', 'flip', 'charge', 'xtreme', //
  'soundlink', 'sonos', 'echo', 'homepod', 'nest', 'boombox', 'megaboom', //
  'wonderboom', 'soundcore', 'srs', 'partybox', 'stanmore', 'emberton', //
  'tv', 'bravia', 'receiver', 'ampli',
];
const _earbudWords = [
  'buds', 'bud', 'pods', 'earbuds', 'earphones', 'ecouteurs', 'wf', //
  'freebuds', 'earfun', 'tws', 'airdots', 'ear', 'inear', 'liberty', //
  'linkbuds', 'jabra', 'elite', 'tour',
];

/// A first idea of what [name] is. A Bluetooth name says little: when
/// nothing tells, it is a headphone.
CasqueKind guessCasqueKind(OutputType type, String name) {
  if (type == OutputType.car) return CasqueKind.car;
  if (type == OutputType.speaker) return CasqueKind.speaker;
  final words = name
      .toLowerCase()
      .replaceAll('é', 'e')
      .split(RegExp('[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toSet();
  bool any(List<String> list) => list.any(words.contains);
  // Earbuds before cars: "Mini" and "Tour" are both.
  final earbuds =
      any(_earbudWords) ||
      words.any((w) => w.contains('buds') || w.contains('pods'));
  if (earbuds && !words.contains('car')) return CasqueKind.earbuds;
  if (any(_speakerWords)) return CasqueKind.speaker;
  if (type == OutputType.bluetooth && any(_carWords)) return CasqueKind.car;
  return CasqueKind.headphones;
}

/// Most devices kept; the ones seen longest ago go first, the ones with
/// nothing chosen before the others.
const casqueMaxDevices = 40;

/// [devices] with [route] seen at [now]: added when new, its date moved
/// otherwise. Returns the same map when nothing has to be written (seen
/// less than a day after the date kept).
Map<String, CasqueDevice> casqueRemember(
  Map<String, CasqueDevice> devices,
  OutputRoute route,
  DateTime now,
) {
  if (!casqueRemembers(route)) return devices;
  final known = devices[route.id];
  if (known != null) {
    if (now.difference(known.lastSeen).inHours.abs() < 24) return devices;
    return {...devices, route.id: known.copyWith(lastSeen: now)};
  }
  final next = {
    ...devices,
    route.id: CasqueDevice(
      id: route.id,
      type: route.type,
      name: _text(route.name, 120),
      firstSeen: now,
      lastSeen: now,
    ),
  };
  if (next.length <= casqueMaxDevices) return next;
  final oldest = next.values.where((d) => d.id != route.id).toList()
    ..sort((a, b) {
      if (a.untouched != b.untouched) return a.untouched ? -1 : 1;
      return a.lastSeen.compareTo(b.lastSeen);
    });
  for (final device in oldest.take(next.length - casqueMaxDevices)) {
    next.remove(device.id);
  }
  return next;
}

/// The devices as the page lists them: the connected one first, then the
/// most recently seen.
List<CasqueDevice> casqueSorted(
  Map<String, CasqueDevice> devices, {
  String? connectedId,
}) => devices.values.toList()
  ..sort((a, b) {
    if ((a.id == connectedId) != (b.id == connectedId)) {
      return a.id == connectedId ? -1 : 1;
    }
    final byDate = b.lastSeen.compareTo(a.lastSeen);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });
