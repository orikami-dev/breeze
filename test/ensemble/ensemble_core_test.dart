import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/collab_merge.dart';
import 'package:musify/ongaku/ensemble/drift.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/handshake.dart';
import 'package:musify/ongaku/ensemble/party_queue.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';

void main() {
  group('clock sync', () {
    test('finds the offset despite slow, lopsided samples', () {
      const offset = 123456789; // host minus guest, µs
      final random = Random(7);
      final sync = ClockSync();
      var guest = 1000000;
      for (var i = 0; i < 16; i++) {
        // Wi-Fi: 2–4 ms each way, and now and then 40 ms stuck one way.
        final up = 2000 + random.nextInt(2000) + (i % 5 == 0 ? 40000 : 0);
        final down = 2000 + random.nextInt(2000) + (i % 7 == 0 ? 60000 : 0);
        final t0 = guest;
        final t1 = t0 + up + offset;
        final t2 = t1 + 300;
        final t3 = t2 - offset + down;
        expect(sync.add(ClockSample(t0, t1, t2, t3)), isTrue);
        guest += 200000;
      }
      expect(sync.ready, isTrue);
      // The quickest samples are off by half their asymmetry: < 1 ms here.
      expect((sync.offsetUs! - offset).abs(), lessThan(1000));
      expect(sync.toHostUs(0), closeTo(offset, 1000));
      expect(sync.toLocalUs(offset), closeTo(0, 1000));
    });

    test('drops impossible and too slow samples, keeps a window', () {
      final sync = ClockSync(window: 4);
      expect(sync.add(const ClockSample(10, 5, 4, 20)), isFalse); // t2 < t1
      expect(sync.add(const ClockSample(0, 0, 0, 2000000)), isFalse); // 2 s
      for (var i = 0; i < 10; i++) {
        sync.add(ClockSample(i, i + 10, i + 11, i + 20));
      }
      expect(sync.count, 4);
      expect(sync.bestRttUs, 19);
    });

    test('expected position moves only while playing', () {
      expect(
        expectedPositionMs(
          positionMs: 1000,
          atHostUs: 0,
          hostNowUs: 2000000,
          playing: true,
        ),
        3000,
      );
      expect(
        expectedPositionMs(
          positionMs: 1000,
          atHostUs: 0,
          hostNowUs: 2000000,
          playing: false,
        ),
        1000,
      );
      expect(
        expectedPositionMs(
          positionMs: 0,
          atHostUs: 0,
          hostNowUs: 1000000,
          playing: true,
          rate: 1.5,
        ),
        1500,
      );
    });
  });

  group('drift', () {
    test('small gaps are nudged under 80 ms and stay there', () {
      final controller = DriftController();
      var drift = 300.0; // this phone is 300 ms ahead
      var rate = 1.0;
      for (var t = 0; t < 20000; t += 250) {
        // Some jitter in what the player reports.
        final seen = drift + (t % 1000 == 0 ? 6 : -6);
        final action = controller.decide(
          driftMs: seen,
          expectedMs: t,
          nowMs: t,
        );
        expect(action.kind, isNot(DriftKind.seek));
        rate = action.rate;
        // Over the next 250 ms the player moves at [rate], the host at 1.
        drift += (rate - 1) * 250;
      }
      expect(drift.abs(), lessThan(80));
      expect(rate, closeTo(1, 0.04));
    });

    test('nudges never pass ±4 %', () {
      final controller = DriftController();
      final ahead = controller.decide(driftMs: 600, expectedMs: 0, nowMs: 0);
      final behind = controller.decide(driftMs: -600, expectedMs: 0, nowMs: 1);
      expect(ahead.rate, closeTo(0.96, 1e-9));
      expect(behind.rate, closeTo(1.04, 1e-9));
    });

    test('large gaps seek ahead, not more often than the cooldown', () {
      final controller = DriftController()..seekLeadMs = 200;
      final first = controller.decide(
        driftMs: -5000,
        expectedMs: 60000,
        nowMs: 1000,
      );
      expect(first.kind, DriftKind.seek);
      expect(first.seekToMs, 60200);
      final soon = controller.decide(
        driftMs: -5000,
        expectedMs: 60500,
        nowMs: 1500,
      );
      expect(soon.kind, DriftKind.rate);
      final later = controller.decide(
        driftMs: -5000,
        expectedMs: 64000,
        nowMs: 4000,
      );
      expect(later.kind, DriftKind.seek);
    });

    test('learns how late a seek lands', () {
      final controller = DriftController()
        ..seekLeadMs = 100
        ..noteSeekResidual(-200); // landed 200 ms behind
      expect(controller.seekLeadMs, 220);
      controller.noteSeekResidual(100); // landed ahead
      expect(controller.seekLeadMs, 160);
      controller.noteSeekResidual(-1000000000);
      expect(controller.seekLeadMs, 1500);
    });

    test('inside the dead band the rate is the host\'s', () {
      final controller = DriftController();
      final action = controller.decide(
        driftMs: 10,
        expectedMs: 0,
        nowMs: 0,
        hostRate: 1.25,
      );
      expect(action.kind, DriftKind.none);
      expect(action.rate, 1.25);
    });
  });

  group('guest states', () {
    GuestState run(List<GuestEvent> events) =>
        events.fold(GuestState.idle, nextGuestState);

    test('a normal session', () {
      expect(
        run([GuestEvent.join, GuestEvent.waitForHost, GuestEvent.welcomed]),
        const GuestState(GuestPhase.syncing),
      );
      expect(
        run([GuestEvent.join, GuestEvent.welcomed, GuestEvent.clockReady]),
        const GuestState(GuestPhase.live),
      );
    });

    test('Wi-Fi lost: reconnecting, then back or lost', () {
      final live = [
        GuestEvent.join,
        GuestEvent.welcomed,
        GuestEvent.clockReady,
        GuestEvent.connectionLost,
      ];
      expect(run(live), const GuestState(GuestPhase.reconnecting));
      expect(
        run([...live, GuestEvent.welcomed]),
        const GuestState(GuestPhase.syncing),
      );
      expect(
        run([...live, GuestEvent.gaveUp]),
        const GuestState(GuestPhase.ended, ending: GuestEnding.lost),
      );
    });

    test('endings', () {
      expect(
        run([GuestEvent.join, GuestEvent.connectionLost]).ending,
        GuestEnding.unreachable,
      );
      expect(
        run([GuestEvent.join, GuestEvent.waitForHost, GuestEvent.refused])
            .ending,
        GuestEnding.refused,
      );
      expect(
        run([GuestEvent.join, GuestEvent.welcomed, GuestEvent.hostEnded])
            .ending,
        GuestEnding.hostEnded,
      );
      expect(
        run([GuestEvent.join, GuestEvent.welcomed, GuestEvent.leave]).ending,
        GuestEnding.left,
      );
    });

    // Breeze 3.1.
    test('without a ticket, coming back means asking the host again', () {
      final back = [
        GuestEvent.join,
        GuestEvent.waitForHost,
        GuestEvent.welcomed,
        GuestEvent.clockReady,
        GuestEvent.connectionLost,
        GuestEvent.waitForHost,
      ];
      expect(run(back), const GuestState(GuestPhase.waiting));
      expect(
        run([...back, GuestEvent.welcomed]),
        const GuestState(GuestPhase.syncing),
      );
      expect(run([...back, GuestEvent.refused]).ending, GuestEnding.refused);
    });

    test('an out-of-date QR code ends the join with its own reason', () {
      expect(
        run([GuestEvent.join, GuestEvent.codeRejected]).ending,
        GuestEnding.code,
      );
      expect(run([GuestEvent.codeRejected]), GuestState.idle);
    });

    test('events out of place change nothing', () {
      expect(run([GuestEvent.welcomed]), GuestState.idle);
      expect(run([GuestEvent.clockReady, GuestEvent.gaveUp]), GuestState.idle);
      final ended = run([GuestEvent.join, GuestEvent.leave]);
      expect(nextGuestState(ended, GuestEvent.welcomed), ended);
      expect(
        nextGuestState(ended, GuestEvent.join),
        const GuestState(GuestPhase.connecting),
      );
      final live = run([
        GuestEvent.join,
        GuestEvent.welcomed,
        GuestEvent.clockReady,
      ]);
      expect(nextGuestState(live, GuestEvent.join), live);
      expect(nextGuestState(live, GuestEvent.waitForHost), live);
    });
  });

  group('protocol', () {
    const song = EnsembleSong(
      id: 'dQw4w9WgXcQ',
      title: 'Song',
      artist: 'Artist',
      image: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hq.jpg',
      durationSec: 213,
    );

    test('round trips', () {
      final messages = <EnsembleMessage>[
        const HelloMessage(name: 'Pixel', device: 'abc-123'),
        const HelloMessage(
          name: 'Pixel',
          device: 'abc-123',
          auth: EnsembleAuthKind.key,
          nonce: 'AAAAAAAAAAAAAAAAAAAAAA',
        ),
        const ChallengeMessage(
          sessionId: 'SSSSSSSSSSSSSSSSSSSSSS',
          nonce: 'BBBBBBBBBBBBBBBBBBBBBB',
          proof: 'CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC',
        ),
        const AuthMessage('DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD'),
        const WelcomeMessage(
          hostName: 'Fold',
          control: true,
          collab: [CollabSummary(id: 'customId-1-2', title: 'Été', count: 3)],
        ),
        const StateMessage(
          seq: 4,
          song: song,
          playing: true,
          positionMs: 12000,
          atUs: 99999999,
          next: [song],
          control: true,
        ),
        const PingMessage(5),
        const PongMessage(5, 6, 7),
        const CommandMessage(EnsembleCommand.seek, positionMs: 3000),
        const CollabAddMessage('customId-1-2', song),
        const EndMessage(EndReason.removed),
        const WaitMessage(),
        const RefusedMessage(),
        const ByeMessage(),
      ];
      for (final message in messages) {
        final back = EnsembleMessage.parse(message.encode());
        expect(back, isNotNull, reason: message.type);
        expect(back!.toJson(), message.toJson(), reason: message.type);
      }
    });

    test('hostile lines are dropped, fields cleaned and cut', () {
      for (final line in [
        '',
        'null',
        '[]',
        '{"t":"nope"}',
        '{"t":"hello"}',
        '{"t":"hello","v":1,"name":"a","device":"a|b"}',
        '{"t":"state","seq":-1,"pos":0,"at":0}',
        '{"t":"state","seq":1,"pos":99999999999,"at":0}',
        '{"t":"cmd","do":"seek"}',
        '{"t":"cmd","do":"format"}',
        '{"t":"ping","a":"1"}',
        '{"t":"collabAdd","list":"x","song":{"id":"local:/a.mp3","title":"a"}}',
        '{"t":"welcome","control":true}',
        // Breeze 3.1: a claim without a nonce, an unknown kind of secret,
        // proofs and nonces that are not tokens.
        '{"t":"hello","v":2,"name":"a","device":"d","auth":"key"}',
        jsonEncode({
          't': 'hello',
          'v': 2,
          'name': 'a',
          'device': 'd',
          'auth': 'pin',
          'gn': 'AAAAAAAAAAAAAAAAAAAAAA',
        }),
        '{"t":"challenge","session":"x","hn":"y","proof":"z"}',
        '{"t":"auth","proof":"../../etc"}',
        '{${'"a":1,' * 10}', // broken JSON
        'x' * (maxEnsembleLineBytes + 1),
      ]) {
        expect(EnsembleMessage.parse(line), isNull, reason: line);
      }
      final hello =
          EnsembleMessage.parse(
                jsonEncode({
                  't': 'hello',
                  'v': 1,
                  'name': '\u202Eevil\u0000${'n' * 200}',
                  'device': 'dev',
                  'key': '../../etc',
                }),
              )!
              as HelloMessage;
      expect(hello.name.startsWith('evil'), isTrue);
      expect(hello.name.runes.length, 60);
      expect(hello.legacyKey, isNull);
      expect(hello.auth, isNull);
      final state =
          EnsembleMessage.parse(
                jsonEncode({
                  't': 'state',
                  'seq': 1,
                  'pos': 10,
                  'at': 0,
                  'rate': 50,
                  'song': {
                    'id': 'dQw4w9WgXcQ',
                    'title': 't',
                    'image': 'file:///data/data/x',
                  },
                  'next': List.filled(50, {'id': 'dQw4w9WgXcQ', 'title': 't'}),
                }),
              )!
              as StateMessage;
      expect(state.rate, 2.0);
      expect(state.song!.image, isNull);
      expect(state.next.length, maxEnsembleNextSongs);
    });

    // Breeze 3.1 (protocol 2).
    test('no message carries the key or a ticket', () {
      const secret = 'KKKKKKKKKKKKKKKKKKKKKK';
      const hello = HelloMessage(
        name: 'Pixel',
        device: 'abc-123',
        auth: EnsembleAuthKind.key,
        nonce: 'AAAAAAAAAAAAAAAAAAAAAA',
        legacyKey: secret,
      );
      expect(hello.encode(), isNot(contains(secret)));
      expect(hello.toJson().keys, isNot(contains('key')));
      const welcome = WelcomeMessage(hostName: 'Fold', control: false);
      expect(welcome.toJson().keys, isNot(contains('ticket')));
      // What a Breeze 3.0 phone sends is still read, to refuse it and to
      // know its key was exposed.
      final old =
          EnsembleMessage.parse(
                '{"t":"hello","v":1,"name":"a","device":"d","key":"$secret"}',
              )!
              as HelloMessage;
      expect(old.version, 1);
      expect(old.legacyKey, secret);
    });

    test('proofs: tied to the role, the session, the phone, the nonces', () {
      const secret = 'KKKKKKKKKKKKKKKKKKKKKK';
      EnsembleTranscript transcript({
        EnsembleAuthKind kind = EnsembleAuthKind.key,
        String session = 'SSSSSSSSSSSSSSSSSSSSSS',
        String device = 'phone-1',
        String guest = 'AAAAAAAAAAAAAAAAAAAAAA',
        String host = 'BBBBBBBBBBBBBBBBBBBBBB',
      }) => EnsembleTranscript(
        kind: kind,
        sessionId: session,
        device: device,
        guestNonce: guest,
        hostNonce: host,
      );
      final base = transcript();
      final proof = base.guestProof(secret);
      expect(isEnsembleToken(proof), isTrue);
      expect(proof.length, EnsembleSeal.signatureLength);
      expect(transcript().guestProof(secret), proof);
      // The same line never works as the other side's proof, the ticket or
      // the signing key.
      final outputs = {
        proof,
        base.hostProof(secret),
        base.ticket(secret),
        base64UrlEncode(base.sessionKey(secret)).replaceAll('=', ''),
      };
      expect(outputs.length, 4);
      for (final other in [
        transcript(kind: EnsembleAuthKind.ticket),
        transcript(session: 'TTTTTTTTTTTTTTTTTTTTTT'),
        transcript(device: 'phone-2'),
        transcript(guest: 'CCCCCCCCCCCCCCCCCCCCCC'),
        transcript(host: 'CCCCCCCCCCCCCCCCCCCCCC'),
        // Moving a character from one field to the next changes it too.
        transcript(device: 'phone-', guest: '1AAAAAAAAAAAAAAAAAAAAAA'),
      ]) {
        expect(other.guestProof(secret), isNot(proof));
        expect(other.hostProof(secret), isNot(base.hostProof(secret)));
      }
      expect(base.guestProof('LLLLLLLLLLLLLLLLLLLLLL'), isNot(proof));
      expect(isEnsembleToken(base.ticket(secret)), isTrue);

      expect(ensembleSameProof(proof, proof), isTrue);
      expect(ensembleSameProof(proof, '${proof}x'), isFalse);
      expect(ensembleSameProof(proof, base.hostProof(secret)), isFalse);
      expect(ensembleNonce(), isNot(ensembleNonce()));
      expect(isEnsembleToken(ensembleNonce()), isTrue);
    });

    test('signed lines: changed, added, replayed, moved or sent back', () {
      final key = const EnsembleTranscript(
        kind: EnsembleAuthKind.key,
        sessionId: 'SSSSSSSSSSSSSSSSSSSSSS',
        device: 'phone-1',
        guestNonce: 'AAAAAAAAAAAAAAAAAAAAAA',
        hostNonce: 'BBBBBBBBBBBBBBBBBBBBBB',
      ).sessionKey('KKKKKKKKKKKKKKKKKKKKKK');
      var host = EnsembleSeal(key, host: true);
      var guest = EnsembleSeal(key, host: false);
      final one = host.seal('{"t":"wait"}');
      final two = host.seal('{"t":"bye"}');
      expect(one, isNot(contains('"t":"wait"}x')));
      expect(guest.open(one), '{"t":"wait"}');
      // The same line again, or out of order.
      expect(guest.open(one), isNull);
      expect(guest.open(two), '{"t":"bye"}');

      host = EnsembleSeal(key, host: true);
      guest = EnsembleSeal(key, host: false);
      final line = host.seal('{"t":"wait"}');
      // Changed text, a missing or made-up signature, no signature at all.
      expect(guest.open(line.replaceFirst('wait', 'bye!')), isNull);
      expect(guest.open('{"t":"wait"}'), isNull);
      expect(guest.open('${'A' * 43} {"t":"wait"}'), isNull);
      expect(guest.open(''), isNull);
      // Its own line sent back to the host.
      expect(host.open(line), isNull);
      // Another key.
      expect(EnsembleSeal(List.filled(32, 7), host: false).open(line), isNull);
      // After all that the real line is still the one expected.
      expect(guest.open(line), '{"t":"wait"}');
      // And the guest's lines are read by the host only.
      final back = guest.seal('{"t":"bye"}');
      expect(guest.open(back), isNull);
      expect(host.open(back), '{"t":"bye"}');
    });

    test('songs from other sources are shown, not playable', () {
      expect(
        EnsembleSong.fromSongMap({'ytid': 'local:/a.mp3'})!.playable,
        isFalse,
      );
      expect(
        EnsembleSong.fromSongMap({'ytid': 'src:podcast:x'})!.playable,
        isFalse,
      );
      expect(song.playable, isTrue);
      expect(song.toSongMap()['ytid'], song.id);
    });
  });

  group('links and QR code', () {
    test('the app link round trips and is checked', () {
      const target = EnsembleJoinTarget(
        host: '192.168.1.20',
        port: 40000,
        key: 'AAAAAAAAAAAAAAAAAAAAAA',
        name: 'Fold',
      );
      final back = EnsembleJoinTarget.parseAppLink(target.toAppLink())!;
      expect(back.host, '192.168.1.20');
      expect(back.port, 40000);
      expect(back.key, target.key);
      expect(back.name, 'Fold');
      final intent = target.toIntentLink('dev.orikami.breeze');
      expect(intent, startsWith('intent://ensemble/join?h=192.168.1.20'));
      expect(intent, endsWith(';package=dev.orikami.breeze;end'));
    });

    test('links to the internet, odd ports or bad keys are refused', () {
      for (final link in [
        'musify://ensemble/join?h=8.8.8.8&p=4000',
        'musify://ensemble/join?h=example.com&p=4000',
        'musify://ensemble/join?h=192.168.1.2&p=80',
        'musify://ensemble/join?h=192.168.1.2&p=70000',
        'musify://ensemble/join?h=192.168.1.2&p=4000&k=..%2F',
        'musify://ensemble/other?h=192.168.1.2&p=4000',
        'https://ensemble/join?h=192.168.1.2&p=4000',
        'musify://ensemble/join?h=127.0.0.1&p=4000',
      ]) {
        expect(
          EnsembleJoinTarget.parseAppLink(Uri.parse(link)),
          isNull,
          reason: link,
        );
      }
    });

    test('the party URL and tokens', () {
      final token = ensembleRandomToken();
      expect(isEnsembleToken(token), isTrue);
      expect(token.length, 22);
      expect(ensembleRandomToken(), isNot(token));
      expect(
        ensemblePartyUrl('10.0.0.3', 41000, token).toString(),
        'http://10.0.0.3:41000/s/$token/',
      );
      // Breeze 3.1: the key rides after `#`, which a browser never sends.
      final withKey = ensemblePartyUrl('10.0.0.3', 41000, token, key: 'K' * 22);
      expect(
        withKey.toString(),
        'http://10.0.0.3:41000/s/$token/#k=${'K' * 22}',
      );
      expect(withKey.path, '/s/$token/');
      expect(withKey.removeFragment().toString(), isNot(contains('KKKK')));
    });

    test('peer addresses', () {
      bool peer(String ip) => isEnsemblePeerAddress(InternetAddress(ip));
      expect(peer('192.168.0.1'), isTrue);
      expect(peer('10.1.2.3'), isTrue);
      expect(peer('172.20.0.1'), isTrue);
      expect(peer('172.32.0.1'), isFalse);
      expect(peer('8.8.8.8'), isFalse);
      expect(peer('127.0.0.1'), isFalse);
      expect(peer('::1'), isFalse);
    });
  });

  group('party queue', () {
    EnsembleSong s(String id) =>
        EnsembleSong(id: id.padRight(11, 'x'), title: 'T $id');

    test('limits, pauses, duplicates', () {
      final added = <String>[];
      final queue = PartyQueue(perGuestLimit: 2)
        ..onAdded = (item) => added.add(item.song.id);
      expect(queue.add(s('a'), client: 'c1'), PartyAddResult.added);
      expect(queue.add(s('a'), client: 'c2'), PartyAddResult.duplicate);
      expect(queue.add(s('b'), client: 'c1'), PartyAddResult.added);
      expect(queue.add(s('c'), client: 'c1'), PartyAddResult.limit);
      expect(queue.leftFor('c1'), 0);
      expect(queue.add(s('c'), client: 'c2', by: 'Léa'), PartyAddResult.added);
      queue.setPaused(true);
      expect(queue.add(s('d'), client: 'c3'), PartyAddResult.paused);
      queue.setPaused(false);
      expect(
        queue.add(
          const EnsembleSong(id: 'local:/x', title: 'x'),
          client: 'c3',
        ),
        PartyAddResult.invalid,
      );
      expect(added.length, 3);
      // Once a song of c1 plays, c1 may add again.
      queue.nowPlaying(s('a').id);
      expect(queue.leftFor('c1'), 1);
      queue.nowPlaying(s('b').id);
      expect(queue.items.first.state, PartyItemState.played);
      // A played song may come back.
      expect(queue.add(s('a'), client: 'c1'), PartyAddResult.added);
    });

    test('the host removes; the list stays bounded', () {
      final removed = <int>[];
      final queue = PartyQueue(perGuestLimit: 0)
        ..onRemoved = (item) => removed.add(item.id);
      for (var i = 0; i < PartyQueue.maxItems; i++) {
        expect(queue.add(s('$i'), client: 'c'), PartyAddResult.added);
      }
      expect(queue.add(s('z'), client: 'c'), PartyAddResult.full);
      queue
        ..nowPlaying(s('0').id)
        ..nowPlaying(s('1').id);
      expect(queue.add(s('z'), client: 'c'), PartyAddResult.added);
      expect(queue.items.length, PartyQueue.maxItems);
      expect(queue.remove(queue.items.last.id), isTrue);
      expect(queue.remove(-1), isFalse);
      expect(removed.length, 1);
      expect(queue.items.first.toJson()['image'], contains('i.ytimg.com'));
    });
  });

  group('collaborative merge', () {
    Map song(String id) => {'ytid': id, 'title': id};

    test('adds what is missing, once, after the original', () {
      final result = mergeCollabSongs(
        [song('a'), song('b'), song('a')],
        [
          song('c'),
          song('b'),
          song('d'),
          song('c'),
          {'title': 'no id'},
        ],
      );
      expect([for (final s in result.songs) s['ytid']], ['a', 'b', 'c', 'd']);
      expect(result.added, 2);
    });

    test('is bounded and idempotent', () {
      final many = [for (var i = 0; i < maxCollabSongs + 10; i++) song('$i')];
      final result = mergeCollabSongs([], many);
      expect(result.songs.length, maxCollabSongs);
      final again = mergeCollabSongs(result.songs, many);
      expect(again.added, 0);
      expect(collabTitleKey('  Soirée   d\'été '), "soirée d'été");
    });
  });
}
