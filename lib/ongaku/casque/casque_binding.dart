/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: « Appareils audio » wired to the player, the output of the
/// calibrated sound and Android. Started with the sound
/// (`ongakuStartSound`); one `// Breeze 2.5:` hook in the audio handler's
/// `customAction` tells it the headphones' pause key.
library;

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/android/android_bridge.dart'
    show breezeCarConnected, resumeOnCarConnect;
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:musify/ongaku/casque/autoeq_library.dart';
import 'package:musify/ongaku/casque/casque_channel.dart';
import 'package:musify/ongaku/casque/casque_controller.dart';
import 'package:musify/ongaku/casque/casque_store.dart';
import 'package:musify/ongaku/casque/connect_player.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

/// The custom action the media session sends before the play or pause of
/// a real media key (`AudioService.java`, `// Breeze 2.5:` lines).
const breezeMediaKeyAction = 'breezeMediaKey';

abstract final class BreezeCasque {
  // Replaced in tests.
  static CasqueChannel channel = const AndroidCasqueChannel();

  static CasqueController? _controller;

  /// The model proposed for a device (by output id): its Bluetooth name
  /// is a known model and it has no profile. Never applied by itself.
  static final proposals = ValueNotifier<Map<String, AutoEqEntry>>(const {});

  /// Starts following the output (Android only, once).
  static void start(MusifyAudioHandler handler) {
    if (_controller != null || !isAndroidPlatform) return;
    // AutoEq's licence (MIT) in Paramètres > À propos > Licences: its list
    // of models is bundled.
    LicenseRegistry.addLicense(() async* {
      try {
        final text = await rootBundle.loadString(autoEqLicenseAsset);
        yield LicenseEntryWithLineBreaks(['AutoEq'], text);
      } catch (_) {}
    });
    final controller = CasqueController(
      host: _HandlerHost(handler),
      channel: channel,
      devices: casqueDevices,
      resumeOnReturn: casqueResumeOnReturn,
      carResumes: () => resumeOnCarConnect.value && breezeCarConnected.value,
      log: (message, [error]) => logger.log(message, error: error),
    );
    _controller = controller;
    controller.playingChanged(handler.audioPlayer.playing);
    handler.audioPlayer.playingStream.listen(controller.playingChanged);
    unawaited(_watchSession(controller));
    unawaited(_watchRoutes(controller));
    casqueDevices.addListener(_devicesChanged);
    casqueBackgroundConnect.addListener(() => unawaited(syncBackground()));
    unawaited(syncBackground());
    // « Appareils à proximité » taken back in Android's settings: seen
    // when the app comes back.
    AppLifecycleListener(onResume: () => unawaited(syncBackground()));
    // Breeze 3.1: « Batterie non restreinte » follows the option, and
    // Android's settings when the app comes back.
    casqueBackgroundConnect.addListener(() => unawaited(syncBatteryHint()));
    AppLifecycleListener(onResume: () => unawaited(syncBatteryHint()));
    unawaited(syncBatteryHint());
  }

  /// Breeze 3.1: true while « Même app fermée » is on and Android may
  /// still refuse the start (Android 12+, battery use not « Non
  /// restreinte »): the page shows the hint.
  static final batteryHint = ValueNotifier<bool>(false);

  static Future<void> syncBatteryHint() async {
    try {
      batteryHint.value = await channel.batteryHint(
        enabled: casqueBackgroundConnect.value,
      );
    } catch (_) {
      batteryHint.value = false;
    }
  }

  /// Breeze 3.1: « Touchez pour lancer la lecture » was tapped after a
  /// Bluetooth connection Android did not let start: now that the app is
  /// in front, plays what the device's rule says. [fallback] when the
  /// devices are not followed (never on Android).
  static Future<void> playForConnected(Future<void> Function() fallback) async {
    final controller = _controller;
    if (controller == null) return fallback();
    // A cold start: the output is known a moment later.
    for (var i = 0; i < 10 && controller.route == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await controller.playNow();
  }

  static Future<void> _watchSession(CasqueController controller) async {
    try {
      final session = await AudioSession.instance;
      session.becomingNoisyEventStream.listen(
        (_) => controller.becomingNoisy(),
      );
      session.interruptionEventStream.listen((event) {
        if (event.type == AudioInterruptionType.duck) return;
        controller.focusChanged(
          lost: event.begin,
          // Android's AUDIOFOCUS_LOSS: another player took over for good.
          permanent: event.begin && event.type == AudioInterruptionType.unknown,
        );
      });
    } catch (e) {
      logger.log('Breeze casque: audio session unavailable', error: e);
    }
  }

  static Future<void> _watchRoutes(CasqueController controller) async {
    var woken = false;
    try {
      woken = await channel.takeWake();
    } catch (_) {}
    void onRoute(OutputRoute route) {
      unawaited(controller.routeChanged(route, woken: woken));
      woken = false;
      unawaited(_propose(route));
    }

    OngakuSoundEngine.routeChanges.listen(onRoute);
    if (OngakuSoundEngine.routeKnown) onRoute(OngakuSoundEngine.route.value);
  }

  /// The headphones' own play or pause key (the audio handler's
  /// `customAction` hook).
  static void noteMediaKey(Map<String, dynamic>? extras) =>
      _controller?.mediaKey(extras?['key']);

  static bool? _ruleBefore;

  static void _devicesChanged() {
    final rule = casqueAnyRule(casqueDevices.value);
    if (rule == _ruleBefore) return;
    _ruleBefore = rule;
    unawaited(syncBackground());
  }

  /// Android may start the app on a Bluetooth connection only while the
  /// option is on, a device has something to play and the permission
  /// holds. Without the permission the option goes back off.
  static Future<void> syncBackground() async {
    try {
      var wanted = casqueBackgroundConnect.value;
      if (wanted && !await channel.bluetoothAllowed()) {
        wanted = false;
        if (!asking) casqueBackgroundConnect.value = false;
      }
      await channel.setBackgroundConnect(
        enabled: wanted && casqueAnyRule(casqueDevices.value),
      );
    } catch (e) {
      logger.log('Breeze casque: background connection sync failed', error: e);
    }
  }

  /// True while the permission is being asked (the check on return leaves
  /// the switch alone meanwhile).
  static bool asking = false;

  static Future<void> _propose(OutputRoute route) async {
    final device = casqueDevices.value[route.id];
    if (device == null) return;
    final entry = await breezeProposalFor(device);
    final next = {...proposals.value};
    if (entry == null) {
      if (next.remove(device.id) == null) return;
    } else {
      if (next[device.id] == entry) return;
      next[device.id] = entry;
    }
    proposals.value = next;
  }

  /// The proposal of [id] was answered (applied or declined).
  static void clearProposal(String id) {
    if (!proposals.value.containsKey(id)) return;
    proposals.value = {...proposals.value}..remove(id);
  }
}

/// The model to propose for [device], or null: Bluetooth headphones or
/// earbuds with no profile, whose name is a model of the list, and the
/// user did not say no before. Reads the bundled list only: nothing is
/// sent anywhere.
Future<AutoEqEntry?> breezeProposalFor(CasqueDevice device) async {
  if (device.type != OutputType.bluetooth ||
      device.profile != null ||
      device.proposalDeclined) {
    return null;
  }
  final kind = device.shownKind;
  if (kind != CasqueKind.headphones && kind != CasqueKind.earbuds) return null;
  return matchAutoEqModel(device.name, await AutoEqLibrary.entries());
}

class _HandlerHost implements CasqueHost {
  _HandlerHost(this.handler);

  final MusifyAudioHandler handler;

  @override
  bool get playing => handler.audioPlayer.playing;

  /// At once, without the pause fade: the fade would play on the phone's
  /// speaker.
  @override
  Future<void> pause() => handler.audioPlayer.pause();

  @override
  Future<void> resume() => handler.play();

  @override
  Future<bool> start(ConnectRule rule) async {
    final songs = await breezeConnectSongs(rule);
    if (songs.isEmpty) return false;
    // A shuffled copy: the player's own shuffle setting stays as it is.
    if (rule.shuffle) songs.shuffle();
    await handler.addPlaylistToQueue(songs, replace: true, startIndex: 0);
    return true;
  }
}
