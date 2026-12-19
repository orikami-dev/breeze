// Breeze 2.5 « Appareils audio »: the pause at removal and the resume at
// return (fake clock, focus events), what a connection asks for, the
// devices the app remembers, and the controller with a fake player and a
// fake Android.
//
// Events are sent one per line, as they happen.
// ignore_for_file: cascade_invocations

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/casque_channel.dart';
import 'package:musify/ongaku/casque/casque_controller.dart';
import 'package:musify/ongaku/casque/connect_rules.dart';
import 'package:musify/ongaku/casque/removal_machine.dart';
import 'package:musify/ongaku/sound/sound_math.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

const speaker = OutputRoute.speaker;
const buds = OutputRoute(
  OutputType.bluetooth,
  'Galaxy Buds2 Pro',
  'bt:Galaxy Buds2 Pro',
);
const wired = OutputRoute(OutputType.wired, '', 'wired:');
const carBt = OutputRoute(OutputType.bluetooth, 'My Car', 'bt:My Car');
const androidAuto = OutputRoute(OutputType.car, '', 'car');

class Clock {
  DateTime now = DateTime(2026, 12, 10, 8);
  DateTime call() => now;
  void pass(Duration d) => now = now.add(d);
}

extension on RemovalMachine {
  OutputChange to(OutputRoute route, Clock clock) => outputChanged(
    route.id,
    headphones: casqueIsHeadphones(route),
    speaker: route.type == OutputType.speaker,
    now: clock.now,
  );
}

class FakeHost implements CasqueHost {
  @override
  bool playing = false;
  final calls = <String>[];
  bool hasSongs = true;
  void Function(bool playing)? onPlaying;
  void Function()? onStart;

  void _set(bool value) {
    playing = value;
    onPlaying?.call(value);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _set(false);
  }

  @override
  Future<void> resume() async {
    calls.add('resume');
    _set(true);
  }

  @override
  Future<bool> start(ConnectRule rule) async {
    onStart?.call();
    calls.add('start:${rule.action.name}${rule.shuffle ? ':shuffle' : ''}');
    if (hasSongs) _set(true);
    return hasSongs;
  }
}

class FakeChannel implements CasqueChannel {
  CasqueAudioStatus status = const CasqueAudioStatus();
  bool wake = false;
  bool allowed = true;
  final receiver = <bool>[];

  @override
  Future<CasqueAudioStatus> audioStatus() async => status;

  @override
  Future<bool> takeWake() async {
    final value = wake;
    wake = false;
    return value;
  }

  @override
  Future<bool> setBackgroundConnect({required bool enabled}) async {
    receiver.add(enabled);
    return enabled;
  }

  @override
  Future<bool> bluetoothAllowed() async => allowed;

  @override
  Future<bool> requestBluetooth() async => allowed;

  /// Breeze 3.1: whether Android lets the playback service go to the
  /// foreground, and what was asked, in order.
  bool mayPlay = true;
  final starts = <String>[];

  @override
  Future<bool> prepareToPlay() async {
    starts.add('prepare');
    return mayPlay;
  }

  @override
  Future<void> releasePlayStart() async => starts.add('release');

  @override
  Future<bool> batteryHint({required bool enabled}) async => false;
}

void main() {
  group('pause at removal, resume at return', () {
    late Clock clock;
    late RemovalMachine machine;

    setUp(() {
      clock = Clock();
      machine = RemovalMachine();
      machine.to(buds, clock);
      machine.playingChanged(true, clock.now);
    });

    test('headphones leaving while the music plays pause it at once', () {
      clock.pass(const Duration(minutes: 3));
      final change = machine.to(speaker, clock);
      expect(change.pauseNow, isTrue);
      expect(machine.armedOutput, buds.id);
    });

    test('the same headphones back in time may resume', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(minutes: 4, seconds: 59));
      final change = machine.to(buds, clock);
      expect(change.returnedAfterRemoval, isTrue);
      expect(change.pauseNow, isFalse);
      expect(machine.armedOutput, isNull);
    });

    test('too late, nothing resumes', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(minutes: 5, seconds: 1));
      expect(machine.to(buds, clock).returnedAfterRemoval, isFalse);
    });

    test('other headphones do not resume, and end the wait', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(seconds: 30));
      expect(machine.to(wired, clock).returnedAfterRemoval, isFalse);
      machine.to(speaker, clock);
      expect(machine.to(buds, clock).returnedAfterRemoval, isFalse);
    });

    test('Android\'s noisy pause just before the removal counts', () {
      // The player pauses on the signal, the output changes 300 ms later.
      machine.becomingNoisy(clock.now);
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(milliseconds: 300));
      final change = machine.to(speaker, clock);
      expect(change.pauseNow, isFalse);
      expect(machine.armedOutput, buds.id);
      clock.pass(const Duration(minutes: 1));
      expect(machine.to(buds, clock).returnedAfterRemoval, isTrue);
    });

    test('earbuds taken out pause by their key, then go in their case', () {
      machine.pauseKey(clock.now);
      clock.pass(const Duration(milliseconds: 400));
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(seconds: 6));
      machine.to(speaker, clock);
      expect(machine.armedOutput, buds.id);
      clock.pass(const Duration(minutes: 2));
      expect(machine.to(buds, clock).returnedAfterRemoval, isTrue);
    });

    test('a pause by the user is not the removal\'s', () {
      // Paused in the app, headphones removed a moment later.
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(seconds: 2));
      expect(machine.to(speaker, clock).pauseNow, isFalse);
      expect(machine.armedOutput, isNull);
      clock.pass(const Duration(seconds: 20));
      expect(machine.to(buds, clock).returnedAfterRemoval, isFalse);
    });

    test('a key pause long before the removal is the user\'s', () {
      machine.pauseKey(clock.now);
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(seconds: 11));
      machine.to(speaker, clock);
      expect(machine.armedOutput, isNull);
    });

    test('music started again meanwhile leaves nothing to resume', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      // The user plays on the phone's speaker, then pauses.
      machine.playingChanged(true, clock.now);
      machine.playingChanged(false, clock.now);
      clock.pass(const Duration(seconds: 40));
      expect(machine.to(buds, clock).returnedAfterRemoval, isFalse);
    });

    test('another player taking the audio focus ends the wait', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      machine.focusChanged(lost: true, permanent: true);
      clock.pass(const Duration(seconds: 40));
      expect(machine.to(buds, clock).returnedAfterRemoval, isFalse);
    });

    test('a call holds the focus: no return while it lasts', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      machine.focusChanged(lost: true);
      expect(machine.focusLost, isTrue);
      clock.pass(const Duration(seconds: 40));
      expect(machine.to(buds, clock).returnedAfterRemoval, isFalse);
      // Over: the focus is back, but that return is gone.
      machine.focusChanged(lost: false);
      expect(machine.focusLost, isFalse);
    });

    test('a short loss of focus that ended does not forbid the return', () {
      machine.to(speaker, clock);
      machine.playingChanged(false, clock.now);
      machine.focusChanged(lost: true);
      machine.focusChanged(lost: false);
      clock.pass(const Duration(seconds: 40));
      expect(machine.to(buds, clock).returnedAfterRemoval, isTrue);
    });

    test('music moving to other headphones or to the car goes on', () {
      expect(machine.to(wired, clock).pauseNow, isFalse);
      expect(machine.to(androidAuto, clock).pauseNow, isFalse);
      expect(machine.armedOutput, isNull);
    });

    test('the first output and the same output again ask nothing', () {
      final fresh = RemovalMachine();
      expect(fresh.to(buds, clock).returnedAfterRemoval, isFalse);
      expect(fresh.to(buds, clock).pauseNow, isFalse);
    });
  });

  group('what a connection asks for', () {
    ConnectOutcome decide({
      ConnectRule rule = const ConnectRule(),
      bool returned = false,
      bool resumeOnReturn = false,
      bool playing = false,
      bool car = false,
    }) => decideOnConnect(
      rule: rule,
      returnedAfterRemoval: returned,
      resumeOnReturn: resumeOnReturn,
      playing: playing,
      carResumes: car,
    );
    const playlist = ConnectRule(
      action: ConnectAction.playlist,
      playlistId: 'customId-1',
    );

    test('nothing by default', () {
      expect(decide(), ConnectOutcome.nothing);
      expect(decide(returned: true), ConnectOutcome.nothing);
    });

    test('the rule of the device', () {
      expect(
        decide(rule: const ConnectRule(action: ConnectAction.resume)),
        ConnectOutcome.resume,
      );
      expect(decide(rule: playlist), ConnectOutcome.start);
      expect(
        decide(rule: const ConnectRule(action: ConnectAction.favorites)),
        ConnectOutcome.start,
      );
    });

    test('never over music that plays, never with the car\'s own resume', () {
      expect(decide(rule: playlist, playing: true), ConnectOutcome.nothing);
      expect(decide(rule: playlist, car: true), ConnectOutcome.nothing);
      expect(
        decide(returned: true, resumeOnReturn: true, playing: true),
        ConnectOutcome.nothing,
      );
    });

    test('back after a removal: go on, do not start the playlist over', () {
      expect(
        decide(returned: true, resumeOnReturn: true),
        ConnectOutcome.resume,
      );
      expect(decide(rule: playlist, returned: true), ConnectOutcome.resume);
      expect(
        decide(rule: playlist, returned: true, resumeOnReturn: true),
        ConnectOutcome.resume,
      );
    });

    test('never in a call, over other music or without the focus', () {
      expect(
        casqueMayStart(audioMode: 0, otherMusic: false, focusLost: false),
        isTrue,
      );
      for (final mode in [1, 2, 3, 4]) {
        expect(
          casqueMayStart(audioMode: mode, otherMusic: false, focusLost: false),
          isFalse,
        );
      }
      expect(
        casqueMayStart(audioMode: 0, otherMusic: true, focusLost: false),
        isFalse,
      );
      expect(
        casqueMayStart(audioMode: 0, otherMusic: false, focusLost: true),
        isFalse,
      );
    });
  });

  group('devices', () {
    final now = DateTime(2026, 12, 10);

    test('Bluetooth and wired outputs are remembered, not the rest', () {
      expect(casqueRemembers(buds), isTrue);
      expect(casqueRemembers(wired), isTrue);
      expect(casqueRemembers(speaker), isFalse);
      expect(casqueRemembers(androidAuto), isFalse);
      final devices = casqueRemember(const {}, buds, now);
      expect(devices.keys, [buds.id]);
      expect(devices[buds.id]!.name, 'Galaxy Buds2 Pro');
      expect(devices[buds.id]!.type, OutputType.bluetooth);
      expect(casqueRemember(devices, speaker, now), same(devices));
    });

    test('seen again: the same device, its date moved once a day', () {
      final devices = casqueRemember(const {}, buds, now);
      expect(
        casqueRemember(devices, buds, now.add(const Duration(hours: 3))),
        same(devices),
      );
      final later = casqueRemember(
        devices,
        buds,
        now.add(const Duration(days: 2)),
      );
      expect(later[buds.id]!.lastSeen, now.add(const Duration(days: 2)));
      expect(later[buds.id]!.firstSeen, now);
    });

    test('a device and its choices read back from what is stored', () {
      final device = CasqueDevice(
        id: buds.id,
        type: OutputType.bluetooth,
        name: buds.name,
        firstSeen: now,
        lastSeen: now,
        kind: CasqueKind.earbuds,
        rule: const ConnectRule(
          action: ConnectAction.playlist,
          playlistId: 'customId-7',
          playlistTitle: 'Matin',
          shuffle: true,
        ),
        profile: DeviceProfile(
          model: 'Samsung Galaxy Buds2 Pro',
          folder: 'oratory1990/in-ear',
          gains: List.filled(10, -1.5),
          preamp: -3,
        ),
      );
      final back = CasqueDevice.fromMap(buds.id, device.toMap())!;
      expect(back.name, device.name);
      expect(back.kind, CasqueKind.earbuds);
      expect(back.rule, device.rule);
      expect(back.profile!.model, 'Samsung Galaxy Buds2 Pro');
      expect(back.profile!.gains, List.filled(10, -1.5));
      expect(back.activeProfile, isNotNull);
      expect(back.copyWith(clearProfile: true).profile, isNull);
    });

    test('odd stored data never makes a device or a profile', () {
      expect(
        CasqueDevice.fromMap('speaker', {'lastSeen': '2026-01-01'}),
        isNull,
      );
      expect(CasqueDevice.fromMap(buds.id, 'x'), isNull);
      expect(CasqueDevice.fromMap(buds.id, {'name': 'x'}), isNull);
      final device = CasqueDevice.fromMap(buds.id, {
        'name': 'a\u0000b',
        'lastSeen': '2026-01-01T00:00:00',
        'kind': 'spaceship',
        'rule': {'action': 'playlist'},
        'profile': {
          'model': 'X',
          'gains': [1, 2, 3],
        },
      })!;
      expect(device.name, 'a b');
      expect(device.kind, isNull);
      expect(device.rule.action, ConnectAction.nothing);
      expect(device.profile, isNull);
      expect(
        DeviceProfile.fromMap({
          'model': 'X',
          'folder': 'a/b',
          'gains': [for (var i = 0; i < 10; i++) 99],
          'preamp': 5,
        })!.gains,
        List.filled(10, 12),
      );
      expect(
        DeviceProfile.fromMap({
          'model': 'X',
          'gains': [for (var i = 0; i < 10; i++) double.nan],
        }),
        isNull,
      );
    });

    test('the kind is guessed from the name', () {
      CasqueKind guess(String name) =>
          guessCasqueKind(OutputType.bluetooth, name);
      expect(guess('Galaxy Buds2 Pro'), CasqueKind.earbuds);
      expect(guess('AirPods Pro'), CasqueKind.earbuds);
      expect(guess('WH-1000XM4'), CasqueKind.headphones);
      expect(guess('JBL Flip 6'), CasqueKind.speaker);
      expect(guess('My Car'), CasqueKind.car);
      expect(guess('Peugeot 208'), CasqueKind.car);
      expect(guess(''), CasqueKind.headphones);
      expect(guessCasqueKind(OutputType.wired, ''), CasqueKind.headphones);
    });

    test('the list is capped: old untouched devices go first', () {
      var devices = <String, CasqueDevice>{};
      for (var i = 0; i < casqueMaxDevices; i++) {
        devices = casqueRemember(
          devices,
          OutputRoute(OutputType.bluetooth, 'D$i', 'bt:D$i'),
          now.add(Duration(days: i)),
        );
      }
      // The oldest one has a rule: it stays.
      devices = {
        ...devices,
        'bt:D0': devices['bt:D0']!.copyWith(
          rule: const ConnectRule(action: ConnectAction.resume),
        ),
      };
      devices = casqueRemember(
        devices,
        buds,
        now.add(const Duration(days: 90)),
      );
      expect(devices.length, casqueMaxDevices);
      expect(devices.containsKey('bt:D0'), isTrue);
      expect(devices.containsKey('bt:D1'), isFalse);
      expect(devices.containsKey(buds.id), isTrue);
    });

    test('the page lists the connected one first, then the latest', () {
      var devices = casqueRemember(const {}, buds, now);
      devices = casqueRemember(
        devices,
        carBt,
        now.add(const Duration(days: 1)),
      );
      devices = casqueRemember(
        devices,
        wired,
        now.add(const Duration(days: 2)),
      );
      expect(casqueSorted(devices).map((d) => d.id), [
        wired.id,
        carBt.id,
        buds.id,
      ]);
      expect(casqueSorted(devices, connectedId: buds.id).first.id, buds.id);
    });
  });

  group('the gains on the player', () {
    final profile = <double>[1, 1, 1, 1, 1, 1, 1, 1, 1, 1];
    final layer = <double>[2, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    final model = <double>[-3, -3, -3, -3, -3, -3, -3, -3, -3, -11];

    test('without a model, the calibrated sound as before', () {
      expect(
        appliedGains(calibrated: true, profile: profile, layer: layer),
        combineGains(profile, layer),
      );
      expect(
        appliedGains(calibrated: false, profile: profile, layer: layer),
        List.filled(10, 0),
      );
    });

    test('the model adds to it, and stays when it is off', () {
      final both = appliedGains(
        calibrated: true,
        profile: profile,
        layer: layer,
        model: model,
      );
      expect(both.first, 0);
      expect(both[1], -2);
      expect(both.last, -10);
      expect(
        appliedGains(
          calibrated: false,
          profile: profile,
          layer: layer,
          model: model,
        ),
        model,
      );
      final deep = appliedGains(
        calibrated: true,
        profile: List.filled(10, -6),
        layer: List.filled(10, 0),
        model: List.filled(10, -11),
      );
      expect(deep, List.filled(10, -12));
    });
  });

  group('controller', () {
    late Clock clock;
    late FakeHost host;
    late FakeChannel channel;
    late ValueNotifier<Map<String, CasqueDevice>> devices;
    late ValueNotifier<bool> resumeOnReturn;
    late bool car;
    late CasqueController controller;
    late List<Duration> waits;

    setUp(() {
      clock = Clock();
      host = FakeHost();
      channel = FakeChannel();
      devices = ValueNotifier({});
      resumeOnReturn = ValueNotifier(false);
      car = false;
      waits = [];
      controller = CasqueController(
        host: host,
        channel: channel,
        devices: devices,
        resumeOnReturn: resumeOnReturn,
        carResumes: () => car,
        clock: clock.call,
        wait: (d) async => waits.add(d),
      );
      host.onPlaying = controller.playingChanged;
    });

    void rule(OutputRoute route, ConnectRule rule) {
      devices.value = casqueRemember(devices.value, route, clock.now);
      devices.value = {
        ...devices.value,
        route.id: devices.value[route.id]!.copyWith(rule: rule),
      };
    }

    test('a new device is remembered, and nothing plays by default', () async {
      await controller.routeChanged(speaker);
      await controller.routeChanged(buds);
      expect(devices.value.keys, [buds.id]);
      expect(host.calls, isEmpty);
      expect(waits, isEmpty);
    });

    test('unplugging while playing pauses, without any option', () async {
      await controller.routeChanged(wired);
      host._set(true);
      await controller.routeChanged(speaker);
      expect(host.calls, ['pause']);
      // Back: nothing, « Reprise au retour » is off.
      clock.pass(const Duration(seconds: 20));
      await controller.routeChanged(wired);
      expect(host.calls, ['pause']);
    });

    test(
      '« Reprise au retour » resumes when the headphones come back',
      () async {
        resumeOnReturn.value = true;
        await controller.routeChanged(buds);
        host._set(true);
        await controller.routeChanged(speaker);
        clock.pass(const Duration(minutes: 2));
        await controller.routeChanged(buds);
        expect(host.calls, ['pause', 'resume']);
        expect(waits, [controller.settle]);
      },
    );

    test('no resume in a call, over other music, or once gone again', () async {
      resumeOnReturn.value = true;
      await controller.routeChanged(buds);
      host._set(true);
      await controller.routeChanged(speaker);
      channel.status = const CasqueAudioStatus(mode: 2);
      clock.pass(const Duration(seconds: 30));
      await controller.routeChanged(buds);
      expect(host.calls, ['pause']);

      // Again, with another app's music this time.
      host._set(true);
      await controller.routeChanged(speaker);
      channel.status = const CasqueAudioStatus(otherMusic: true);
      await controller.routeChanged(buds);
      expect(host.calls, ['pause', 'pause']);
    });

    test('headphones that leave again during the wait start nothing', () async {
      resumeOnReturn.value = true;
      await controller.routeChanged(buds);
      host._set(true);
      await controller.routeChanged(speaker);
      late CasqueController racing;
      racing = CasqueController(
        host: host,
        channel: channel,
        devices: devices,
        resumeOnReturn: resumeOnReturn,
        carResumes: () => false,
        clock: clock.call,
        // Gone during the settle time.
        wait: (_) => racing.routeChanged(speaker),
      );
      host.onPlaying = racing.playingChanged;
      await racing.routeChanged(buds);
      host._set(true);
      await racing.routeChanged(speaker);
      host.calls.clear();
      await racing.routeChanged(buds);
      expect(host.calls, isEmpty);
    });

    test('a device\'s rule plays when it connects', () async {
      rule(
        carBt,
        const ConnectRule(action: ConnectAction.favorites, shuffle: true),
      );
      await controller.routeChanged(speaker);
      await controller.routeChanged(carBt);
      expect(host.calls, ['start:favorites:shuffle']);
    });

    test('the output the app starts on is not a connection', () async {
      rule(carBt, const ConnectRule(action: ConnectAction.resume));
      await controller.routeChanged(carBt);
      expect(host.calls, isEmpty);
    });

    // Breeze 3.1: Android 15 mutes a background app that has no
    // foreground service, so the service is asked first.
    test('the playback service is asked before anything plays', () async {
      rule(carBt, const ConnectRule(action: ConnectAction.favorites));
      await controller.routeChanged(speaker);
      channel.starts.clear();
      host.onStart = () => expect(channel.starts, ['prepare']);
      await controller.routeChanged(carBt);
      expect(host.calls, ['start:favorites']);
      // Something plays: the foreground is kept.
      expect(channel.starts, ['prepare']);
    });

    test('Android refuses the start: nothing plays, nothing is taken back '
        '(the notification invites)', () async {
      rule(carBt, const ConnectRule(action: ConnectAction.resume));
      channel.mayPlay = false;
      await controller.routeChanged(carBt, woken: true);
      expect(host.calls, isEmpty);
      expect(channel.starts, ['prepare']);
    });

    test(
      'a connection that starts nothing gives the foreground back',
      () async {
        await controller.routeChanged(speaker);
        channel.starts.clear();
        // No rule for this device.
        await controller.routeChanged(buds, woken: true);
        expect(host.calls, isEmpty);
        expect(channel.starts, ['release']);
        // A rule with nothing to play.
        rule(carBt, const ConnectRule(action: ConnectAction.favorites));
        host.hasSongs = false;
        channel.starts.clear();
        await controller.routeChanged(carBt);
        expect(channel.starts, ['prepare', 'release']);
        // A call: not started, given back.
        host.hasSongs = true;
        await controller.routeChanged(speaker);
        channel
          ..status = const CasqueAudioStatus(mode: 2)
          ..starts.clear();
        await controller.routeChanged(carBt);
        expect(host.calls, ['start:favorites']);
        expect(channel.starts, ['release']);
      },
    );

    test('« Touchez pour lancer la lecture »: the rule of the output, or '
        'what was playing', () async {
      // No output known yet: go on with the last session.
      await controller.playNow();
      expect(host.calls, ['resume']);
      host
        .._set(false)
        ..calls.clear();
      rule(carBt, const ConnectRule(action: ConnectAction.favorites));
      channel.mayPlay = false;
      await controller.routeChanged(carBt, woken: true);
      expect(host.calls, isEmpty);
      await controller.playNow();
      expect(host.calls, ['start:favorites']);
      // Already playing: nothing more.
      await controller.playNow();
      expect(host.calls, ['start:favorites']);
      // A device without a rule: what was playing.
      host
        .._set(false)
        ..calls.clear();
      await controller.routeChanged(buds);
      await controller.playNow();
      expect(host.calls, ['resume']);
    });

    test('unless that Bluetooth connection is what started the app', () async {
      rule(carBt, const ConnectRule(action: ConnectAction.resume));
      await controller.routeChanged(carBt, woken: true);
      expect(host.calls, ['resume']);
    });

    test('nothing over music that plays', () async {
      rule(buds, const ConnectRule(action: ConnectAction.dailyMix));
      await controller.routeChanged(speaker);
      host._set(true);
      await controller.routeChanged(buds);
      expect(host.calls, isEmpty);
    });

    test('the car\'s own resume wins: never two starts', () async {
      rule(carBt, const ConnectRule(action: ConnectAction.downloads));
      await controller.routeChanged(speaker);
      car = true;
      await controller.routeChanged(carBt);
      expect(host.calls, isEmpty);
    });

    test(
      'back after a short break: the playlist is not started over',
      () async {
        rule(
          buds,
          const ConnectRule(
            action: ConnectAction.playlist,
            playlistId: 'customId-1',
          ),
        );
        await controller.routeChanged(buds);
        host._set(true);
        await controller.routeChanged(speaker);
        clock.pass(const Duration(minutes: 1));
        await controller.routeChanged(buds);
        expect(host.calls, ['pause', 'resume']);
        // Later than the window: the rule starts.
        await controller.routeChanged(speaker);
        clock.pass(const Duration(minutes: 30));
        await controller.routeChanged(buds);
        expect(host.calls, ['pause', 'resume', 'pause', 'start:playlist']);
      },
    );

    test('a pause key of earbuds then their return resumes once', () async {
      resumeOnReturn.value = true;
      await controller.routeChanged(buds);
      host._set(true);
      controller.mediaKey('pause');
      host._set(false);
      clock.pass(const Duration(seconds: 5));
      await controller.routeChanged(speaker);
      clock.pass(const Duration(seconds: 50));
      await controller.routeChanged(buds);
      expect(host.calls, ['resume']);
    });
  });
}
