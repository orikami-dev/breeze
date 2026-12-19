// Breeze 3.1 « Écouter ensemble », protocol 2: the QR code's key and the
// ticket are proved, never sent; a guest only follows a host that proved
// them too; a Breeze 3.0 phone is refused with a clear reason.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/ensemble/ensemble_guest.dart';
import 'package:musify/ongaku/ensemble/ensemble_host.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/handshake.dart';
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
const evilSong = EnsembleSong(id: 'AAAAAAAAAAA', title: 'Evil', artist: 'E');

StateMessage state(int seq, {EnsembleSong of = song}) =>
    StateMessage(seq: seq, song: of, playing: true, positionMs: 1000, atUs: 10);

/// A phone between guest and host that reads everything, can cut the
/// connection, and can write lines of its own.
class Tap {
  Tap._(this._server, this.hostPort);

  final ServerSocket _server;
  final int hostPort;
  final toHost = StringBuffer();
  final toGuest = StringBuffer();
  final _pipes = <Socket>[];
  Socket? _guestSide;
  Socket? _hostSide;

  int get port => _server.port;

  String get wire => '$toHost$toGuest';

  List<String> get guestLines =>
      toHost.toString().split('\n').where((l) => l.isNotEmpty).toList();

  List<String> get hostLines =>
      toGuest.toString().split('\n').where((l) => l.isNotEmpty).toList();

  static Future<Tap> start(int hostPort) async {
    final tap = Tap._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      hostPort,
    );
    tap._server.listen((incoming) async {
      final outgoing = await Socket.connect('127.0.0.1', hostPort);
      tap
        .._guestSide = incoming
        .._hostSide = outgoing
        .._pipes.addAll([incoming, outgoing]);
      incoming.listen(
        (data) {
          tap.toHost.write(utf8.decode(data, allowMalformed: true));
          outgoing.add(data);
        },
        onDone: outgoing.destroy,
        onError: (_) {},
      );
      outgoing.listen(
        (data) {
          tap.toGuest.write(utf8.decode(data, allowMalformed: true));
          incoming.add(data);
        },
        onDone: incoming.destroy,
        onError: (_) {},
      );
    });
    return tap;
  }

  /// Drops the connections; new ones are still passed along.
  void cut() {
    for (final pipe in [..._pipes]) {
      pipe.destroy();
    }
    _pipes.clear();
  }

  void writeToGuest(String line) => _guestSide?.add(utf8.encode('$line\n'));

  void writeToHost(String line) => _hostSide?.add(utf8.encode('$line\n'));

  Future<void> close() async {
    await _server.close();
    cut();
  }
}

/// A server that is not the host: answers each line as [answer] says.
Future<ServerSocket> impostor(
  List<String> Function(Map message, List<String> said) answer, {
  List<Map>? heard,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    final said = <String>[];
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            Object? message;
            try {
              message = jsonDecode(line);
            } catch (_) {}
            if (message is! Map) return;
            heard?.add(message);
            for (final reply in answer(message, said)) {
              said.add(reply);
              socket.add(utf8.encode('$reply\n'));
            }
          },
          onError: (_) {},
          onDone: socket.destroy,
        );
  });
  return server;
}

/// One raw connection: what the host answers to [lines].
Future<List<Map>> raw(
  int port,
  List<String> lines, {
  Duration gap = const Duration(milliseconds: 80),
}) async {
  final socket = await Socket.connect('127.0.0.1', port);
  final replies = <Map>[];
  final done = Completer<void>();
  socket
      .cast<List<int>>()
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          try {
            final decoded = jsonDecode(line);
            if (decoded is Map) replies.add(decoded);
          } catch (_) {
            replies.add({'raw': line});
          }
        },
        onDone: done.complete,
        onError: (_) {},
      );
  // The host may hang up while this side still writes.
  unawaited(socket.done.catchError((Object _) {}));
  for (final line in lines) {
    if (done.isCompleted) break;
    try {
      socket.add(utf8.encode('$line\n'));
      await socket.flush();
    } catch (_) {
      break;
    }
    await Future<void>.delayed(gap);
  }
  await done.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  socket.destroy();
  return replies;
}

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
    host.broadcast(state(1));
  });

  tearDown(() => host.stop());

  EnsembleGuestClient guest({
    required int port,
    String? key,
    String device = 'phone-1',
    Future<List<EnsembleJoinTarget>> Function(String sessionId)? findAgain,
    Duration reconnectFor = const Duration(seconds: 6),
  }) => EnsembleGuestClient(
    target: EnsembleJoinTarget(host: '127.0.0.1', port: port, key: key),
    name: 'Léa',
    device: device,
    findAgain: findAgain,
    reconnectFor: reconnectFor,
    retryEvery: const Duration(milliseconds: 250),
  );

  test('join with the key, come back with the ticket: neither is ever '
      'on the wire, and lines are signed', () async {
    final tap = await Tap.start(host.port!);
    final key = host.key;
    final client = guest(port: tap.port, key: key);
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    expect(client.hostName, 'Fold');
    expect(client.hostState.value!.song!.id, song.id);

    // What crossed the Wi-Fi: hello (no secret), challenge, auth, then
    // signed lines only.
    final hello = jsonDecode(tap.guestLines.first) as Map;
    expect(hello['v'], 2);
    expect(hello['auth'], 'key');
    expect(hello.keys, isNot(contains('key')));
    expect(hello.keys, isNot(contains('ticket')));
    final challenge = jsonDecode(tap.hostLines.first) as Map;
    expect(challenge['t'], 'challenge');
    expect(challenge['session'], host.sessionId);
    expect((jsonDecode(tap.guestLines[1]) as Map)['t'], 'auth');
    expect(tap.hostLines[1], isNot(startsWith('{')));
    expect(tap.guestLines[2], isNot(startsWith('{')));
    final welcome = jsonDecode(
      tap.hostLines[1].substring(EnsembleSeal.signatureLength + 1),
    ) as Map;
    expect(welcome['t'], 'welcome');
    expect(welcome.keys, isNot(contains('ticket')));

    // The ticket both sides worked out, from what the tap saw and the key.
    final ticket = EnsembleTranscript(
      kind: EnsembleAuthKind.key,
      sessionId: host.sessionId,
      device: 'phone-1',
      guestNonce: hello['gn'] as String,
      hostNonce: challenge['hn'] as String,
    ).ticket(key);

    // The code changes, the Wi-Fi blips: back in with the ticket alone,
    // nobody asked.
    host.renewKey();
    tap.cut();
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    await until(() => client.state.value.phase == GuestPhase.live, ms: 6000);
    expect(host.guests.value.length, 1);
    expect(host.pending.value, isEmpty);
    final again = tap.guestLines
        .map((l) => l.startsWith('{') ? jsonDecode(l) as Map : const {})
        .where((m) => m['t'] == 'hello')
        .last;
    expect(again['auth'], 'ticket');

    host.broadcast(state(2));
    await until(() => client.hostState.value!.seq == 2);
    expect(tap.wire, isNot(contains(key)));
    expect(tap.wire, isNot(contains(ticket)));
    expect(tap.wire, isNot(contains(host.key)));
    await client.leave();
    await tap.close();
  });

  test('a wrong or out-of-date key is refused, nobody is asked', () async {
    final old = host.key;
    host.renewKey();
    final client = guest(port: host.port!, key: old);
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.ended);
    expect(client.state.value.ending, GuestEnding.code);
    expect(client.hostState.value, isNull);
    expect(host.guests.value, isEmpty);
    expect(host.pending.value, isEmpty);

    // A phone that ignores the host's proof and sends one made up.
    final replies = await raw(host.port!, [
      const HelloMessage(
        name: 'x',
        device: 'liar',
        auth: EnsembleAuthKind.key,
        nonce: 'AAAAAAAAAAAAAAAAAAAAAA',
      ).encode(),
      const AuthMessage('BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB').encode(),
      const PingMessage(1).encode(),
    ]);
    expect(replies.map((r) => r['t']), ['challenge']);
    expect(host.guests.value, isEmpty);
    expect(host.pending.value, isEmpty);

    // A ticket claimed by a phone that never joined: not even a challenge.
    final unknown = await raw(host.port!, [
      const HelloMessage(
        name: 'x',
        device: 'nobody',
        auth: EnsembleAuthKind.ticket,
        nonce: 'AAAAAAAAAAAAAAAAAAAAAA',
      ).encode(),
    ]);
    expect(unknown, isEmpty);
  });

  test('a replayed hello and proof are refused', () async {
    final tap = await Tap.start(host.port!);
    final client = guest(port: tap.port, key: host.key, device: 'phone-r');
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    final recorded = tap.guestLines.take(2).toList();
    expect((jsonDecode(recorded[1]) as Map)['t'], 'auth');
    await client.leave();
    await until(() => host.guests.value.isEmpty);

    // The same two lines again, from a phone that only listened.
    final replies = await raw(host.port!, recorded);
    expect(replies.length, 1);
    expect(replies.single['t'], 'challenge');
    // A fresh nonce each time: the old proof answers another question.
    expect(
      replies.single['hn'],
      isNot((jsonDecode(tap.hostLines.first) as Map)['hn']),
    );
    expect(host.guests.value, isEmpty);
    expect(host.pending.value, isEmpty);

    // Even a whole recorded connection, signed lines included.
    final all = await raw(host.port!, tap.guestLines);
    expect(all.where((r) => r['t'] == 'welcome'), isEmpty);
    expect(all.where((r) => r.containsKey('raw')), isEmpty);
    expect(host.guests.value, isEmpty);
    await tap.close();
  });

  test('a removed guest cannot come back with its ticket', () async {
    final tap = await Tap.start(host.port!);
    final key = host.key;
    final client = guest(port: tap.port, key: key, device: 'phone-x');
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    final hello = jsonDecode(tap.guestLines.first) as Map;
    final challenge = jsonDecode(tap.hostLines.first) as Map;
    await host.remove(host.guests.value.single.id);
    await until(() => client.state.value.phase == GuestPhase.ended);
    expect(client.state.value.ending, GuestEnding.removed);

    // The same phone, its ticket in hand, tries again: no challenge.
    final ticket = EnsembleTranscript(
      kind: EnsembleAuthKind.key,
      sessionId: host.sessionId,
      device: 'phone-x',
      guestNonce: hello['gn'] as String,
      hostNonce: challenge['hn'] as String,
    ).ticket(key);
    expect(isEnsembleToken(ticket), isTrue);
    final replies = await raw(host.port!, [
      const HelloMessage(
        name: 'Léa',
        device: 'phone-x',
        auth: EnsembleAuthKind.ticket,
        nonce: 'AAAAAAAAAAAAAAAAAAAAAA',
      ).encode(),
    ]);
    expect(replies, isEmpty);
    expect(host.guests.value, isEmpty);
    await tap.close();
  });

  test('accepted without the code: no ticket, and coming back the host '
      'is asked again, at the same address only', () async {
    final tap = await Tap.start(host.port!);
    var searched = 0;
    final client = guest(
      port: tap.port,
      findAgain: (_) async {
        searched++;
        return const [];
      },
    );
    unawaited(client.join());
    await until(() => host.pending.value.length == 1);
    host.answer(host.pending.value.single.id, accept: true);
    await until(() => client.state.value.phase == GuestPhase.live);
    final welcome = tap.hostLines
        .map((l) => jsonDecode(l) as Map)
        .firstWhere((m) => m['t'] == 'welcome');
    expect(welcome.keys, isNot(contains('ticket')));

    tap.cut();
    await until(() => host.pending.value.length == 1, ms: 6000);
    expect(client.state.value.phase, GuestPhase.waiting);
    expect(host.guests.value, isEmpty);
    host.answer(host.pending.value.single.id, accept: true);
    await until(() => client.state.value.phase == GuestPhase.live);
    // No secret, so nothing to tell a host from another phone: it never
    // looked for the session elsewhere.
    expect(searched, 0);
    await client.leave();
    await tap.close();
  });

  test('a fake host that does not know the ticket is not followed', () async {
    final tap = await Tap.start(host.port!);
    final heard = <Map>[];
    // Tries everything: a made-up proof, then a welcome and a state as if
    // it had been believed, then « the host ended the session ».
    final fake = await impostor(heard: heard, (message, said) {
      if (message['t'] != 'hello') return const [];
      return [
        ChallengeMessage(
          sessionId: host.sessionId,
          nonce: ensembleNonce(),
          proof: 'B' * 43,
        ).encode(),
        const WelcomeMessage(hostName: 'Fake', control: true).encode(),
        state(99, of: evilSong).encode(),
        const EndMessage(EndReason.hostEnded).encode(),
      ];
    });
    // Skips the proof altogether.
    final bold = await impostor((message, said) {
      if (message['t'] != 'hello') return const [];
      return [
        const WelcomeMessage(hostName: 'Bold', control: true).encode(),
        state(98, of: evilSong).encode(),
      ];
    });
    // The real host again, at a new address.
    final moved = await Tap.start(host.port!);

    var searches = 0;
    final client = guest(
      port: tap.port,
      key: host.key,
      findAgain: (session) async {
        searches++;
        expect(session, host.sessionId);
        EnsembleJoinTarget at(int port) =>
            EnsembleJoinTarget(host: '127.0.0.1', port: port);
        // The impostors answer first.
        return [at(fake.port), at(bold.port), at(moved.port)];
      },
      reconnectFor: const Duration(seconds: 20),
    );
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);
    final key = host.key;

    // The host's old address is gone for good.
    await tap.close();
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    await until(() => client.state.value.phase == GuestPhase.live, ms: 20000);
    expect(searches, 1);
    expect(client.target.port, moved.port);
    expect(client.hostName, 'Fold');
    expect(client.hostState.value!.song!.id, song.id);
    expect(client.control.value, isFalse);
    expect(host.guests.value.length, 1);
    // What the fake host learned: a name, a device id, a nonce. No secret,
    // and no proof to pass on (the guest stopped at the wrong challenge).
    expect(heard.map((m) => m['t']), ['hello']);
    expect(heard.single['auth'], 'ticket');
    expect('${heard.single}', isNot(contains(key)));
    await client.leave();
    await fake.close();
    await bold.close();
    await moved.close();
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('a phone in the middle passes the proofs along but cannot change '
      'or add a line', () async {
    final tap = await Tap.start(host.port!);
    final commands = <EnsembleCommand>[];
    host
      ..guestControl = true
      ..onCommand = (command, _) => commands.add(command.command);
    final client = guest(port: tap.port, key: host.key, device: 'phone-m');
    await client.join();
    await until(() => client.state.value.phase == GuestPhase.live);

    // To the host, as if the guest asked to skip: the connection is cut,
    // nothing is skipped.
    tap.writeToHost(const CommandMessage(EnsembleCommand.next).encode());
    await until(() => host.guests.value.isEmpty);
    expect(commands, isEmpty);

    // The guest comes back by itself (same address, ticket).
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    await until(() => client.state.value.phase == GuestPhase.live, ms: 8000);
    await until(() => host.guests.value.length == 1);

    // To the guest, as if the host played something else, unsigned then
    // with a line recorded earlier.
    final before = client.hostState.value!;
    tap.writeToGuest(state(999, of: evilSong).encode());
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    expect(client.hostState.value!.song!.id, before.song!.id);
    await until(() => client.state.value.phase == GuestPhase.live, ms: 8000);
    final recorded = tap.hostLines.lastWhere((l) => !l.startsWith('{'));
    tap.writeToGuest(recorded);
    await until(() => client.state.value.phase == GuestPhase.reconnecting);
    expect(client.hostState.value!.song!.id, song.id);
    expect(commands, isEmpty);
    await client.leave();
    await tap.close();
  }, timeout: const Timeout(Duration(seconds: 40)));

  group('Breeze 3.0 (protocol 1)', () {
    test('its hello is refused with « version », the host is told, and a '
        'key it sent in clear stops working', () async {
      final told = <String>[];
      var renewed = 0;
      host
        ..onVersionMismatch = told.add
        ..onKeyExposed = (() => renewed++);
      final key = host.key;

      // Asking to join, as 3.0 does from the nearby list.
      var replies = await raw(host.port!, [
        '{"t":"hello","v":1,"name":"Old","device":"old-1"}',
      ]);
      expect(replies, [
        {'t': 'end', 'why': 'version'},
      ]);
      expect(told, ['Old']);
      expect(host.key, key);
      expect(host.pending.value, isEmpty);

      // With a wrong key: refused the same way, the key stays.
      replies = await raw(host.port!, [
        jsonEncode({
          't': 'hello',
          'v': 1,
          'name': 'Old',
          'device': 'old-1',
          'key': 'AAAAAAAAAAAAAAAAAAAAAA',
        }),
      ]);
      expect(replies.single['why'], 'version');
      expect(host.key, key);
      expect(renewed, 0);

      // With the QR code's key, in clear as 3.0 sends it: never accepted,
      // and replaced at once.
      replies = await raw(host.port!, [
        '{"t":"hello","v":1,"name":"Old","device":"old-1","key":"$key"}',
      ]);
      expect(replies.single['why'], 'version');
      expect(host.key, isNot(key));
      expect(renewed, 1);
      expect(host.guests.value, isEmpty);
      expect(host.pending.value, isEmpty);
      // One notice, not one per try.
      expect(told, ['Old']);

      // The exposed key lets nobody in.
      final late = guest(port: host.port!, key: key, device: 'late');
      await late.join();
      await until(() => late.state.value.phase == GuestPhase.ended);
      expect(late.state.value.ending, GuestEnding.code);
      expect(host.guests.value, isEmpty);
    });

    test('a 3.1 guest at a 3.0 host ends with « version », with or '
        'without the code, and sends no secret', () async {
      final heard = <Map>[];
      // What Breeze 3.0's host does with a hello whose version is not 1.
      final old = await impostor(heard: heard, (message, said) {
        if (message['t'] != 'hello' || message['v'] == 1) return const [];
        return [const EndMessage(EndReason.version).encode()];
      });
      for (final key in [null, 'KKKKKKKKKKKKKKKKKKKKKK']) {
        final client = guest(port: old.port, key: key);
        await client.join();
        await until(() => client.state.value.phase == GuestPhase.ended);
        expect(client.state.value.ending, GuestEnding.version);
      }
      expect(heard.length, 2);
      expect('$heard', isNot(contains('KKKK')));
      await old.close();
    });
  });
}
