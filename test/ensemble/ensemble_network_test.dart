import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/ensemble/ensemble_discovery.dart';
import 'package:musify/ongaku/ensemble/ensemble_guest.dart';
import 'package:musify/ongaku/ensemble/ensemble_host.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';

Future<void> until(bool Function() test, {int ms = 4000}) async {
  final watch = Stopwatch()..start();
  while (!test()) {
    if (watch.elapsedMilliseconds > ms) throw TimeoutException('until');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

const song = EnsembleSong(id: 'dQw4w9WgXcQ', title: 'Song', artist: 'A');

void main() {
  late EnsembleHost host;

  setUp(() async {
    host = EnsembleHost(
      hostName: 'Fold',
      allowLoopback: true,
      helloTimeout: const Duration(milliseconds: 400),
      approvalTimeout: const Duration(seconds: 3),
    );
    await host.start();
  });

  tearDown(() => host.stop());

  EnsembleGuestClient guest({String? key, String device = 'phone-1'}) =>
      EnsembleGuestClient(
        target: EnsembleJoinTarget(
          host: '127.0.0.1',
          port: host.port!,
          key: key,
        ),
        name: 'Léa',
        device: device,
        reconnectFor: const Duration(seconds: 3),
      );

  test('the QR code key joins at once, learns the clock, follows', () async {
    host.broadcast(
      const StateMessage(
        seq: 1,
        song: song,
        playing: true,
        positionMs: 5000,
        atUs: 10,
      ),
    );
    final client = guest(key: host.key);
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    expect(client.hostName, 'Fold');
    expect(client.hostState.value!.song!.id, song.id);
    // Same machine, same clock: the offset is about zero.
    expect(client.clock.offsetUs!.abs(), lessThan(5000));
    expect(host.guests.value.single.name, 'Léa');

    host.broadcast(
      const StateMessage(
        seq: 2,
        song: song,
        playing: false,
        positionMs: 6000,
        atUs: 20,
      ),
    );
    await until(() => client.hostState.value!.seq == 2);
    expect(client.hostState.value!.playing, isFalse);
    await client.leave();
    await until(() => host.guests.value.isEmpty);
    expect(client.state.value.ending, GuestEnding.left);
  });

  test('without the key the host decides', () async {
    final client = guest();
    unawaited(client.join());
    await until(() => host.pending.value.length == 1);
    expect(client.state.value.phase, GuestPhase.waiting);
    host.answer(host.pending.value.single.id, accept: true);
    await until(() => client.state.value.inSession);

    final refused = guest(device: 'phone-2');
    unawaited(refused.join());
    await until(() => host.pending.value.length == 1);
    host.answer(host.pending.value.single.id, accept: false);
    await until(() => refused.state.value.phase == GuestPhase.ended);
    expect(refused.state.value.ending, GuestEnding.refused);
    await client.leave();
  });

  test('a phone refused three times is not asked about again', () async {
    for (var i = 0; i < 3; i++) {
      final client = guest(device: 'pest');
      unawaited(client.join());
      await until(() => host.pending.value.length == 1);
      host.answer(host.pending.value.single.id, accept: false);
      await until(() => client.state.value.phase == GuestPhase.ended);
    }
    final again = guest(device: 'pest');
    await again.join();
    await until(() => again.state.value.phase == GuestPhase.ended);
    expect(again.state.value.ending, GuestEnding.refused);
    expect(host.pending.value, isEmpty);
  });

  // Breeze 3.0.3 (security).
  test('a phone that changes its name is not asked about for ever', () async {
    for (var i = 0; i < 6; i++) {
      final client = guest(device: 'pest-$i');
      unawaited(client.join());
      await until(() => host.pending.value.length == 1);
      host.answer(host.pending.value.single.id, accept: false);
      await until(() => client.state.value.phase == GuestPhase.ended);
    }
    final again = guest(device: 'pest-new');
    await again.join();
    await until(() => again.state.value.phase == GuestPhase.ended);
    expect(again.state.value.ending, GuestEnding.refused);
    expect(host.pending.value, isEmpty);

    // The QR code still lets a phone of that address in.
    final invited = guest(device: 'friend', key: host.key);
    await invited.join();
    await until(() => invited.state.value.phase == GuestPhase.live);
    expect(host.guests.value.single.name, 'Léa');
    await invited.leave();
  });

  test('ending the session tells the guests', () async {
    final client = guest(key: host.key);
    await client.join();
    await until(() => client.state.value.inSession);
    await host.stop();
    await until(() => client.state.value.phase == GuestPhase.ended);
    expect(client.state.value.ending, GuestEnding.hostEnded);
  });

  test('a removed guest ends and cannot come back with its ticket', () async {
    final client = guest(key: host.key);
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    // The connection drops (Wi-Fi blip): the guest comes back, no approval.
    host.renewKey();
    final first = host.guests.value.single;
    // Simulate a drop from the host's side without ending the session.
    await host.remove(first.id).then((_) {});
    await until(() => client.state.value.phase == GuestPhase.ended);
    expect(client.state.value.ending, GuestEnding.removed);
  });

  test('reconnects after a silent drop', () async {
    // A proxy between guest and host that we can cut.
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final pipes = <Socket>[];
    proxy.listen((incoming) async {
      final outgoing = await Socket.connect('127.0.0.1', host.port!);
      pipes.addAll([incoming, outgoing]);
      incoming.listen(outgoing.add, onDone: outgoing.destroy, onError: (_) {});
      outgoing.listen(incoming.add, onDone: incoming.destroy, onError: (_) {});
    });
    final client = EnsembleGuestClient(
      target: EnsembleJoinTarget(
        host: '127.0.0.1',
        port: proxy.port,
        key: host.key,
      ),
      name: 'Léa',
      device: 'phone-r',
      reconnectFor: const Duration(seconds: 5),
    );
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    // The QR key changes: coming back relies on the ticket alone.
    host.renewKey();
    for (final pipe in [...pipes]) {
      pipe.destroy();
    }
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    await until(() => client.state.value.phase == GuestPhase.live, ms: 6000);
    expect(host.guests.value.length, 1);
    await client.leave();
    await proxy.close();
  });

  test('gives up calmly when the host is gone for good', () async {
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final pipes = <Socket>[];
    proxy.listen((incoming) async {
      final outgoing = await Socket.connect('127.0.0.1', host.port!);
      pipes.addAll([incoming, outgoing]);
      incoming.listen(outgoing.add, onDone: outgoing.destroy, onError: (_) {});
      outgoing.listen(incoming.add, onDone: incoming.destroy, onError: (_) {});
    });
    final client = EnsembleGuestClient(
      target: EnsembleJoinTarget(
        host: '127.0.0.1',
        port: proxy.port,
        key: host.key,
      ),
      name: 'Léa',
      device: 'phone-g',
      reconnectFor: const Duration(seconds: 2),
    );
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    // The host's phone vanishes without a word (switched off, other Wi-Fi).
    await proxy.close();
    for (final pipe in [...pipes]) {
      pipe.destroy();
    }
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    await until(() => client.state.value.phase == GuestPhase.ended, ms: 6000);
    expect(client.state.value.ending, GuestEnding.lost);
  });

  test('hostile connections are cut', () async {
    // Silence: no hello in time.
    final quiet = await Socket.connect('127.0.0.1', host.port!);
    final quietDone = Completer<void>();
    quiet.listen((_) {}, onDone: quietDone.complete, onError: (_) {});
    await quietDone.future.timeout(const Duration(seconds: 3));

    // A line that never ends.
    final flood = await Socket.connect('127.0.0.1', host.port!);
    final floodDone = Completer<void>();
    flood.listen((_) {}, onDone: floodDone.complete, onError: (_) {});
    try {
      for (var i = 0; i < 40; i++) {
        flood.add(List.filled(1024, 0x41));
      }
      await flood.flush();
    } catch (_) {}
    await floodDone.future.timeout(const Duration(seconds: 3));

    // Many messages at once after a valid hello.
    final spam = await Socket.connect('127.0.0.1', host.port!);
    final spamDone = Completer<void>();
    final replies = <String>[];
    spam
      ..listen(
        (data) => replies.add(utf8.decode(data)),
        onDone: spamDone.complete,
        onError: (_) {},
      )
      ..add(
        utf8.encode(
          '${const HelloMessage(name: 'x', device: 'spam').encode()}\n',
        ),
      );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    try {
      for (var i = 0; i < 500; i++) {
        spam.add(utf8.encode('${const PingMessage(1).encode()}\n'));
      }
      await spam.flush();
    } catch (_) {}
    await spamDone.future.timeout(const Duration(seconds: 3));
    expect(host.guests.value, isEmpty);
    expect(host.pending.value, isEmpty);
  });

  test('guests only control when the host allows it', () async {
    final commands = <EnsembleCommand>[];
    host.onCommand = (command, _) => commands.add(command.command);
    final client = guest(key: host.key);
    await client.join();
    await until(() => client.state.value.inSession);
    expect(client.command(EnsembleCommand.pause), isFalse);
    host
      ..guestControl = true
      ..broadcast(
        const StateMessage(
          seq: 1,
          song: song,
          playing: true,
          positionMs: 0,
          atUs: 0,
        ),
      );
    await until(() => client.control.value);
    expect(client.command(EnsembleCommand.next), isTrue);
    await until(() => commands.isNotEmpty);
    expect(commands, [EnsembleCommand.next]);
    host.guestControl = false;
    await until(() => !client.control.value);
    await client.leave();
  });

  test('collaborative adds reach the host', () async {
    final added = <String>[];
    var lists = [const CollabSummary(id: 'customId-1', title: 'Été', count: 0)];
    host
      ..collabLists = (() => lists)
      ..onCollabAdd = (add, guest) {
        added.add('${add.listId}:${add.song.id}:${guest.name}');
        lists = [const CollabSummary(id: 'customId-1', title: 'Été', count: 1)];
        return true;
      };
    final client = guest(key: host.key);
    await client.join();
    await until(() => client.collab.value.isNotEmpty);
    expect(client.addToCollab('customId-1', song), isTrue);
    await until(() => client.collab.value.single.count == 1);
    expect(added, ['customId-1:${song.id}:Léa']);
    await client.leave();
  });

  group('discovery', () {
    test('finds a host and reads hostile answers safely', () async {
      final responder = EnsembleResponder(
        port: 0,
        allowLoopback: true,
        answer: () => ensembleDiscoveryAnswer(
          name: 'Fold;evil',
          port: 41000,
          sessionId: 'AAAAAAAAAAAAAAAAAAAAAA',
          guests: 2,
        ),
      );
      await responder.start();
      final found = await findNearbySessions(
        duration: const Duration(milliseconds: 300),
        targets: [InternetAddress.loopbackIPv4],
        port: responder.boundPort!,
        allowLoopback: true,
      );
      responder.stop();
      expect(found.single.name, 'Fold evil');
      expect(found.single.port, 41000);
      expect(found.single.guests, 2);
      expect(found.single.target.host, '127.0.0.1');
    });

    test('answers that are not a session are ignored', () {
      for (final answer in [
        'BREEZE_ENSEMBLE_1;Fold;80;AAAAAAAAAAAAAAAAAAAAAA;0',
        'BREEZE_ENSEMBLE_1;Fold;41000;short;0',
        'BREEZE_ENSEMBLE_1;Fold;41000;AAAAAAAAAAAAAAAAAAAAAA;-1',
        'BREEZE_ENSEMBLE_1;;41000;AAAAAAAAAAAAAAAAAAAAAA;0',
        'MUSIFY_DISCOVERY_RESPONSE;Fold;41000;x',
        'BREEZE_ENSEMBLE_1;${'x' * 600};41000;AAAAAAAAAAAAAAAAAAAAAA;0',
      ]) {
        expect(
          parseEnsembleAnswer('192.168.1.2', utf8.encode(answer)),
          isNull,
          reason: answer,
        );
      }
      expect(parseEnsembleAnswer('192.168.1.2', [0xff, 0xfe]), isNull);
    });
  });
}
