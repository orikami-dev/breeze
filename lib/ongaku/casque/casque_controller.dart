/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: follows the audio output and does what « Appareils audio »
/// promises: pause when headphones leave, resume when they come back,
/// play what a device asks for when it connects. Everything it touches
/// is behind an interface, so it is tested without Android.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/casque_channel.dart';
import 'package:musify/ongaku/casque/connect_rules.dart';
import 'package:musify/ongaku/casque/removal_machine.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

/// The player, as the controller needs it.
abstract class CasqueHost {
  bool get playing;
  Future<void> pause();

  /// Goes on with what was playing (or the last session).
  Future<void> resume();

  /// Plays what [rule] says (a playlist, the favourites...). False when
  /// there was nothing to play.
  Future<bool> start(ConnectRule rule);
}

class CasqueController {
  CasqueController({
    required this.host,
    required this.channel,
    required this.devices,
    required this.resumeOnReturn,
    required this.carResumes,
    DateTime Function()? clock,
    Future<void> Function(Duration)? wait,
    this.settle = const Duration(milliseconds: 1500),
    void Function(String message, [Object? error])? log,
  }) : clock = clock ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed,
       _log = log ?? ((_, [_]) {});

  final CasqueHost host;
  final CasqueChannel channel;
  final ValueNotifier<Map<String, CasqueDevice>> devices;
  final ValueListenable<bool> resumeOnReturn;

  /// True when the car resumes by itself right now (« Reprise en
  /// voiture » on and Android Auto connected).
  final bool Function() carResumes;
  final DateTime Function() clock;
  final Future<void> Function(Duration) _wait;

  /// Time left to the new output before anything starts: Android moves
  /// the audio to it a moment after it shows up.
  final Duration settle;

  final void Function(String message, [Object? error]) _log;

  final machine = RemovalMachine();
  OutputRoute? _route;
  int _generation = 0;

  /// The output now, once known.
  OutputRoute? get route => _route;

  void playingChanged(bool playing) => machine.playingChanged(playing, clock());

  void becomingNoisy() => machine.becomingNoisy(clock());

  /// A media key of the headphones (`pause` or `play`).
  void mediaKey(Object? key) {
    if (key == 'pause') machine.pauseKey(clock());
  }

  void focusChanged({required bool lost, bool permanent = false}) =>
      machine.focusChanged(lost: lost, permanent: permanent);

  /// The output is [route]. [woken]: the app was just started by this
  /// device's Bluetooth connection (only looked at for the first route).
  Future<void> routeChanged(OutputRoute route, {bool woken = false}) async {
    final previous = _route;
    if (previous != null && previous.id == route.id) return;
    _route = route;
    final now = clock();
    final generation = ++_generation;

    final remembered = casqueRemembers(route);
    if (remembered) {
      final next = casqueRemember(devices.value, route, now);
      if (!identical(next, devices.value)) devices.value = next;
    }
    final change = machine.outputChanged(
      route.id,
      headphones: casqueIsHeadphones(route),
      speaker: route.type == OutputType.speaker,
      now: now,
    );
    if (change.pauseNow && host.playing) {
      try {
        await host.pause();
      } catch (e) {
        _log('Breeze casque: pause failed', e);
      }
    }
    if (!remembered) return;
    final device = devices.value[route.id];
    if (device == null) return;
    // The output the app starts on is not a connection, unless that
    // connection is what started the app.
    final connected =
        previous != null || (woken && route.type == OutputType.bluetooth);
    if (!connected) return;
    await _connected(device, generation, returned: change.returnedAfterRemoval);
  }

  Future<void> _connected(
    CasqueDevice device,
    int generation, {
    required bool returned,
  }) async {
    ConnectOutcome decide() => decideOnConnect(
      rule: device.rule,
      returnedAfterRemoval: returned,
      resumeOnReturn: resumeOnReturn.value,
      playing: host.playing,
      carResumes: carResumes(),
    );
    if (decide() == ConnectOutcome.nothing) return;
    await _wait(settle);
    // Gone again, or something changed meanwhile (the user pressed play,
    // the car took over).
    if (generation != _generation) return;
    final outcome = decide();
    if (outcome == ConnectOutcome.nothing) return;
    try {
      final status = await channel.audioStatus();
      if (generation != _generation || host.playing) return;
      if (!casqueMayStart(
        audioMode: status.mode,
        otherMusic: status.otherMusic,
        focusLost: machine.focusLost,
      )) {
        _log('Breeze casque: not started (call or other audio)');
        return;
      }
      if (outcome == ConnectOutcome.resume) {
        await host.resume();
      } else if (!await host.start(device.rule)) {
        _log('Breeze casque: nothing to play for the rule');
      }
    } catch (e) {
      _log('Breeze casque: start on connection failed', e);
    }
  }
}
