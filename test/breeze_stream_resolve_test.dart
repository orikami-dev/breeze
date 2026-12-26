import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lecteur/stream_resolve.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _vision = YoutubeApiClient.visionOs;
const _android = YoutubeApiClient.android;
const _id = 'dQw4w9WgXcQ';

/// One scripted answer of a client: after [after], [value] or [error].
class _Step {
  const _Step(this.after, {this.value, this.error});

  final Duration after;
  final String? value;
  final Object? error;
}

/// A fetch whose answers follow a script per (client, watch page).
class _Script {
  _Script(this.steps);

  final Map<(YoutubeApiClient, bool), _Step> steps;
  final calls = <(YoutubeApiClient, bool)>[];

  Future<String> call(YoutubeApiClient client, {required bool watchPage}) {
    calls.add((client, watchPage));
    final step = steps[(client, watchPage)];
    if (step == null) return Completer<String>().future; // never answers
    return Future.delayed(step.after, () {
      if (step.error != null) throw step.error!;
      return step.value!;
    });
  }
}

const _limits = ResolveTimeouts(
  soft: Duration(seconds: 20),
  hard: Duration(seconds: 60),
);

Future<ResolvedManifest<String>> _resolve(_Script script) =>
    resolveWithClients<String>(
      clients: const [_vision, _android],
      fetch: script.call,
      timeouts: _limits,
      usable: (value) => value.isNotEmpty,
    );

void main() {
  group('resolveWithClients', () {
    testWidgets('a quick first client answers alone', (tester) async {
      final script = _Script({
        (_vision, true): const _Step(Duration(seconds: 2), value: 'm1'),
      });
      ResolvedManifest<String>? result;
      unawaited(_resolve(script).then((r) => result = r));
      await tester.pump(const Duration(seconds: 3));
      expect(result?.value, 'm1');
      expect(result?.client, _vision);
      expect(script.calls, [(_vision, true)]);
      await tester.pump(const Duration(minutes: 2)); // no timer left
    });

    testWidgets('a slow first client is not thrown away: its late answer '
        'still wins when the second fails', (tester) async {
      final script = _Script({
        (_vision, true): const _Step(Duration(seconds: 30), value: 'late'),
        (_android, true): _Step(
          const Duration(seconds: 1),
          error: VideoUnplayableException('Video is unplayable. Reason: x'),
        ),
      });
      ResolvedManifest<String>? result;
      Object? error;
      unawaited(
        _resolve(script).then((r) => result = r, onError: (e) => error = e),
      );
      await tester.pump(const Duration(seconds: 19));
      expect(script.calls, [(_vision, true)]);
      await tester.pump(const Duration(seconds: 2)); // soft limit: 2nd starts
      expect(script.calls, [(_vision, true), (_android, true)]);
      await tester.pump(const Duration(seconds: 10));
      expect(error, isNull);
      expect(result?.value, 'late');
      expect(result?.client, _vision);
      await tester.pump(const Duration(minutes: 2));
    });

    testWidgets('the second client wins when the first is stuck', (
      tester,
    ) async {
      final script = _Script({
        (_android, true): const _Step(Duration(seconds: 3), value: 'm2'),
      });
      ResolvedManifest<String>? result;
      unawaited(_resolve(script).then((r) => result = r));
      await tester.pump(const Duration(seconds: 24));
      expect(result?.client, _android);
      expect(result?.value, 'm2');
      await tester.pump(const Duration(minutes: 2));
    });

    testWidgets('an error starts the next client at once', (tester) async {
      final script = _Script({
        (_vision, true): const _Step(
          Duration(seconds: 1),
          error: SocketException('reset'),
        ),
        (_android, true): const _Step(Duration(seconds: 1), value: 'm2'),
      });
      ResolvedManifest<String>? result;
      unawaited(_resolve(script).then((r) => result = r));
      await tester.pump(const Duration(milliseconds: 2100));
      expect(result?.value, 'm2');
    });

    testWidgets('nothing answers: « slow » after the hard limit', (
      tester,
    ) async {
      final script = _Script({});
      Object? error;
      unawaited(
        _resolve(script).then((_) {}, onError: (Object e) => error = e),
      );
      await tester.pump(const Duration(seconds: 59));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(error, isA<ResolveError>());
      expect((error! as ResolveError).kind, ResolveFailureKind.slow);
    });

    testWidgets('a refused watch page: the player API is asked without it', (
      tester,
    ) async {
      final page = WatchPageUnavailableException(
        VideoId(_id),
        hint: 'no-og-url',
      );
      final script = _Script({
        (_vision, true): _Step(const Duration(seconds: 1), error: page),
        (_android, true): _Step(const Duration(seconds: 1), error: page),
        (_vision, false): const _Step(Duration(seconds: 1), value: 'api'),
      });
      ResolvedManifest<String>? result;
      unawaited(_resolve(script).then((r) => result = r));
      await tester.pump(const Duration(seconds: 4));
      expect(script.calls, [
        (_vision, true),
        (_android, true),
        (_vision, false),
      ]);
      expect(result?.value, 'api');
    });

    testWidgets('watch page refused and the player API says unplayable: '
        'unplayable', (tester) async {
      final page = WatchPageUnavailableException(
        VideoId(_id),
        hint: 'no-og-url',
      );
      final script = _Script({
        (_vision, true): _Step(const Duration(seconds: 1), error: page),
        (_android, true): _Step(const Duration(seconds: 1), error: page),
        (_vision, false): _Step(
          const Duration(seconds: 1),
          error: VideoUnplayableException.unplayable(
            VideoId(_id),
            reason: 'This video has been removed',
          ),
        ),
      });
      Object? error;
      unawaited(
        _resolve(script).then((_) {}, onError: (Object e) => error = e),
      );
      await tester.pump(const Duration(seconds: 4));
      final failure = error! as ResolveError;
      expect(failure.kind, ResolveFailureKind.unplayable);
      expect(failure.hint, 'no-og-url');
    });

    testWidgets('an empty manifest is not usable', (tester) async {
      final script = _Script({
        (_vision, true): const _Step(Duration(seconds: 1), value: ''),
        (_android, true): const _Step(Duration(seconds: 1), value: 'm2'),
      });
      ResolvedManifest<String>? result;
      unawaited(_resolve(script).then((r) => result = r));
      await tester.pump(const Duration(seconds: 3));
      expect(result?.value, 'm2');
    });
  });

  group('classifyResolveError', () {
    test('kinds', () {
      expect(
        classifyResolveError(TimeoutException('t')),
        ResolveFailureKind.slow,
      );
      expect(
        classifyResolveError(const SocketException('no route')),
        ResolveFailureKind.network,
      );
      expect(
        classifyResolveError(
          VideoUnplayableException.unplayable(
            VideoId(_id),
            reason: "Sign in to confirm you're not a bot",
          ),
        ),
        ResolveFailureKind.blocked,
      );
      expect(
        classifyResolveError(
          WatchPageUnavailableException(VideoId(_id), hint: 'bot-check'),
        ),
        ResolveFailureKind.blocked,
      );
      expect(
        classifyResolveError(
          VideoUnavailableException.unavailable(VideoId(_id)),
        ),
        ResolveFailureKind.unplayable,
      );
      expect(
        classifyResolveError(
          VideoUnplayableException('Reason: Sign in to confirm your age'),
        ),
        ResolveFailureKind.unplayable,
      );
      expect(
        classifyResolveError(
          VideoUnplayableException(
            'Reason: Sign in to confirm you’re not a bot',
          ),
        ),
        ResolveFailureKind.blocked,
      );
      expect(ResolveFailureKind.unplayable.transient, isFalse);
      expect(ResolveFailureKind.slow.transient, isTrue);
    });

    test('watch page hints', () {
      expect(
        WatchPageUnavailableException.hintOf(
          '<form action="https://consent.youtube.com/save">',
        ),
        'consent',
      );
      expect(
        WatchPageUnavailableException.hintOf('<div class="g-recaptcha">'),
        'bot-check',
      );
      expect(
        WatchPageUnavailableException.hintOf(
          'var x = {"playabilityStatus":{"status":"LOGIN_REQUIRED"}}',
        ),
        'status=LOGIN_REQUIRED',
      );
      expect(WatchPageUnavailableException.hintOf('<html>'), 'no-og-url');
    });
  });

  group('ResolvePace', () {
    test('generous before any measure, more on a slow device', () {
      final pace = ResolvePace();
      final phone = pace.timeouts(slow: false);
      final tv = pace.timeouts(slow: true);
      expect(phone.soft, const Duration(seconds: 20));
      expect(phone.hard, const Duration(seconds: 60));
      expect(tv.soft, const Duration(seconds: 35));
      expect(tv.hard, const Duration(seconds: 90));
    });

    test('follows the device, between a floor and a ceiling', () {
      final pace = ResolvePace();
      for (var i = 0; i < 5; i++) {
        pace.record(const Duration(seconds: 2));
      }
      expect(pace.timeouts(slow: false).soft, const Duration(seconds: 10));
      expect(pace.timeouts(slow: true).soft, const Duration(seconds: 20));
      for (var i = 0; i < 8; i++) {
        pace.record(const Duration(seconds: 12));
      }
      expect(pace.timeouts(slow: false).soft, const Duration(seconds: 30));
      expect(pace.timeouts(slow: true).soft, const Duration(seconds: 36));
      for (var i = 0; i < 8; i++) {
        pace.recordTimeout(const Duration(seconds: 90));
      }
      expect(pace.timeouts(slow: true).soft, const Duration(seconds: 45));
    });
  });

  group('BreezeStreamResolver', () {
    late List<String> logs;
    late bool slow;
    late BreezeStreamResolver resolver;

    setUp(() {
      logs = [];
      slow = true;
      resolver = BreezeStreamResolver(
        slow: () => slow,
        network: () => 'wifi',
        log: logs.add,
      );
    });

    test('one lookup per song: the song ahead and the song asked for '
        'share it', () async {
      var runs = 0;
      final gate = Completer<String>();
      Future<String> lookup() {
        runs++;
        return gate.future;
      }

      final ahead = breezeBackgroundResolveFor(resolver, _id, lookup);
      final now = resolver.shared(_id, lookup);
      gate.complete('url');
      expect(await ahead, 'url');
      expect(await now, 'url');
      expect(runs, 1);
      expect(resolver.inFlight, 0);
    });

    test('songs ahead wait their turn on a slow device, the song asked for '
        'never waits', () async {
      final gates = <String, Completer<String>>{};
      final started = <String>[];
      Future<String> lookup(String id) {
        started.add(id);
        return (gates[id] = Completer<String>()).future;
      }

      final a = breezeBackgroundResolveFor(resolver, 'aaaaaaaaaaa', () {
        return lookup('a');
      });
      final b = breezeBackgroundResolveFor(resolver, 'bbbbbbbbbbb', () {
        return lookup('b');
      });
      await Future<void>.delayed(Duration.zero);
      expect(started, ['a']);
      final now = resolver.shared('ccccccccccc', () => lookup('c'));
      await Future<void>.delayed(Duration.zero);
      expect(started, ['a', 'c']);
      gates['a']!.complete('A');
      expect(await a, 'A');
      await Future<void>.delayed(Duration.zero);
      expect(started, ['a', 'c', 'b']);
      gates['b']!.complete('B');
      gates['c']!.complete('C');
      expect(await b, 'B');
      expect(await now, 'C');
    });

    test('two songs ahead at once on a phone', () async {
      slow = false;
      final started = <String>[];
      final gate = Completer<String>();
      unawaited(
        breezeBackgroundResolveFor(resolver, 'aaaaaaaaaaa', () {
          started.add('a');
          return gate.future;
        }),
      );
      unawaited(
        breezeBackgroundResolveFor(resolver, 'bbbbbbbbbbb', () {
          started.add('b');
          return gate.future;
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(started, ['a', 'b']);
      gate.complete('x');
    });

    testWidgets('a failure is kept with its kind and logged without the id', (
      tester,
    ) async {
      Object? error;
      unawaited(
        resolver
            .resolve<String>(
              _id,
              clients: const [_vision, _android],
              fetch: (client, {required watchPage}) =>
                  Completer<String>().future,
              usable: (v) => true,
            )
            .then((_) {}, onError: (Object e) => error = e),
      );
      await tester.pump(const Duration(seconds: 91));
      expect((error! as ResolveError).kind, ResolveFailureKind.slow);
      final failure = resolver.failureOf(_id);
      expect(failure?.kind, ResolveFailureKind.slow);
      expect(failure?.cause, 'TimeoutException');
      expect(logs.single, contains('kind=slow'));
      expect(logs.single, contains('net=wifi'));
      expect(logs.single, isNot(contains(_id)));
      // The timeout makes the next lookups more patient.
      expect(
        resolver.timeouts().soft,
        greaterThan(const Duration(seconds: 35)),
      );
    });
  });
}

/// [BreezeStreamResolver.shared] run as a song ahead.
Future<T> breezeBackgroundResolveFor<T>(
  BreezeStreamResolver resolver,
  String id,
  Future<T> Function() lookup,
) => breezeBackgroundResolve(() => resolver.shared(id, lookup));
