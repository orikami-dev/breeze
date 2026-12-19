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
    final started = await _routeChanged(route, woken: woken);
    // Breeze 3.1: the playback service may have gone to the foreground
    // when the Bluetooth connection arrived; nothing started, it lets go.
    if (!started) await _release();
  }

  Future<void> _release() async {
    try {
      await channel.releasePlayStart();
    } catch (_) {}
  }

  /// Breeze 3.1: « Touchez pour lancer la lecture » was tapped: plays what
  /// the rule of the output says, or goes on with what was playing.
  Future<void> playNow() async {
    if (host.playing) return;
    // A start that was waiting for the output to settle is replaced by
    // this one.
    _generation++;
    final route = _route;
    final device = route == null ? null : devices.value[route.id];
    final outcome = device == null
        ? ConnectOutcome.resume
        : decideOnConnect(
            rule: device.rule,
            returnedAfterRemoval: false,
            resumeOnReturn: false,
            playing: false,
            carResumes: false,
          );
    try {
      if (device != null &&
          outcome == ConnectOutcome.start &&
          await host.start(device.rule)) {
        return;
      }
      await host.resume();
    } catch (e) {
      _log('Breeze casque: start after the notification failed', e);
    }
  }

  /// True when something was started.
  Future<bool> _routeChanged(OutputRoute route, {required bool woken}) async {
    final previous = _route;
    if (previous != null && previous.id == route.id) return true;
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
    if (!remembered) return false;
    final device = devices.value[route.id];
    if (device == null) return false;
    // The output the app starts on is not a connection, unless that
    // connection is what started the app.
    final connected =
        previous != null || (woken && route.type == OutputType.bluetooth);
    if (!connected) return false;
    return _connected(
      device,
      generation,
      returned: change.returnedAfterRemoval,
    );
  }

  Future<bool> _connected(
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
    if (decide() == ConnectOutcome.nothing) return false;
    await _wait(settle);
    // Gone again, or something changed meanwhile (the user pressed play,
    // the car took over): that newer change answers for itself.
    if (generation != _generation) return true;
    final outcome = decide();
    if (outcome == ConnectOutcome.nothing) return false;
    try {
      final status = await channel.audioStatus();
      if (generation != _generation || host.playing) return true;
      if (!casqueMayStart(
        audioMode: status.mode,
        otherMusic: status.otherMusic,
        focusLost: machine.focusLost,
      )) {
        _log('Breeze casque: not started (call or other audio)');
        return false;
      }
      // Breeze 3.1: the playback service in the foreground first (Android
      // 15 mutes a background app without it). Refused: the user sees
      // « Touchez pour lancer la lecture » and nothing plays.
      if (!await channel.prepareToPlay()) {
        _log('Breeze casque: Android refused the start in the background');
        return true;
      }
      if (outcome == ConnectOutcome.resume) {
        await host.resume();
        return true;
      }
      if (await host.start(device.rule)) return true;
      _log('Breeze casque: nothing to play for the rule');
    } catch (e) {
      _log('Breeze casque: start on connection failed', e);
    }
    return false;
  }
}
