// Breeze 2.4: lyrics outside the app (lib/ongaku/bulle/): which line is
// sung (speed, seek), only line changes reach Android, the bubble and the
// lock screen line come and go with the player, the app and the settings,
// and the overlay permission state machine.
import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/bulle/bulle_channel.dart';
import 'package:musify/ongaku/bulle/bulle_controller.dart';
import 'package:musify/ongaku/bulle/bulle_permission.dart';
import 'package:musify/ongaku/bulle/lyric_follower.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';

const _lyrics = TimedLyrics([
  LyricLine(Duration(seconds: 10), 'One'),
  LyricLine(Duration(seconds: 20), 'Two'),
  LyricLine(Duration(seconds: 25), ''),
  LyricLine(Duration(seconds: 30), 'Three'),
], synced: true);

/// Timers run by hand, against a clock moved by hand.
class _Clock {
  DateTime now = DateTime(2026, 12, 10, 12);
  final timers = <_FakeTimer>[];

  Timer timer(Duration delay, void Function() callback) {
    final t = _FakeTimer(now.add(delay), callback);
    timers.add(t);
    return t;
  }

  /// Moves the clock by [by], firing the timers due on the way.
  void advance(Duration by) {
    final end = now.add(by);
    while (true) {
      final due =
          timers.where((t) => t.isActive && !t.at.isAfter(end)).toList()
            ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) break;
      final first = due.first;
      now = first.at;
      first.fire();
    }
    now = end;
  }

  int get active => timers.where((t) => t.isActive).length;
}

class _FakeTimer implements Timer {
  _FakeTimer(this.at, this.callback);

  final DateTime at;
  final void Function() callback;
  bool _active = true;

  void fire() {
    _active = false;
    callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

class _FakeChannel implements BulleChannel {
  bool allowed = false;
  bool opens = true;

  /// What « Afficher par-dessus » gives when the user comes back.
  bool grantOnReturn = false;
  final calls = <String>[];
  void Function(String)? onClosed;
  void Function()? onOpenPlayer;

  @override
  Future<bool> canDrawOverlays() async => allowed;

  @override
  Future<bool> openOverlaySettings() async {
    calls.add('openSettings');
    if (opens && grantOnReturn) allowed = true;
    return opens;
  }

  @override
  Future<void> showBubble(
    BubblePayload payload,
    Map<String, String> labels,
  ) async => calls.add('show ${payload.line} / ${payload.next}');

  @override
  Future<void> hideBubble() async => calls.add('hide');

  @override
  Future<void> setLockLine(String mediaId, String line) async =>
      calls.add('lock $mediaId $line');

  @override
  Future<void> clearLockLine() async => calls.add('clear');

  @override
  void listen({
    required void Function(String mediaId) onClosed,
    required void Function() onOpenPlayer,
  }) {
    this.onClosed = onClosed;
    this.onOpenPlayer = onOpenPlayer;
  }
}

void main() {
  group('lyricMomentAt', () {
    test('before the first line: a note, and the first line next', () {
      final m = lyricMomentAt(_lyrics, Duration.zero);
      expect(m.index, -1);
      expect(m.line, bulleMusicNote);
      expect(m.next, 'One');
    });

    test('the line a little early, the next with words', () {
      // 180 ms early, like the lyrics view.
      expect(
        lyricMomentAt(_lyrics, const Duration(milliseconds: 9850)).line,
        'One',
      );
      expect(
        lyricMomentAt(_lyrics, const Duration(milliseconds: 9700)).index,
        -1,
      );
      final two = lyricMomentAt(_lyrics, const Duration(seconds: 21));
      expect(two.line, 'Two');
      // The empty line is skipped for « next ».
      expect(two.next, 'Three');
    });

    test('a gap shows a note; the end has no next line', () {
      expect(lyricMomentAt(_lyrics, const Duration(seconds: 26)).line, '♪');
      expect(lyricMomentAt(_lyrics, const Duration(minutes: 3)).next, '');
    });
  });

  group('untilNextLine', () {
    test('real time, with the speed', () {
      final normal = untilNextLine(_lyrics, const Duration(seconds: 12), 1)!;
      expect(normal.inMilliseconds, 20000 - 180 - 12000);
      final fast = untilNextLine(_lyrics, const Duration(seconds: 12), 2)!;
      expect(fast.inMilliseconds, (20000 - 180 - 12000) ~/ 2);
    });

    test('none after the last line or when stopped', () {
      expect(untilNextLine(_lyrics, const Duration(seconds: 40), 1), isNull);
      expect(untilNextLine(_lyrics, const Duration(seconds: 12), 0), isNull);
    });
  });

  group('LyricFollower', () {
    late _Clock clock;
    late List<String> lines;
    late LyricFollower follower;

    BulleClock at(int seconds, {bool playing = true, double speed = 1}) =>
        BulleClock(
          playing: playing,
          position: Duration(seconds: seconds),
          updateTime: clock.now,
          speed: speed,
        );

    setUp(() {
      clock = _Clock();
      lines = [];
      follower = LyricFollower(
        onChange: (m) => lines.add(m.line),
        now: () => clock.now,
        timer: clock.timer,
      );
    });

    test('one call per line, on time, with one timer', () {
      follower.follow(_lyrics, at(5));
      expect(lines, ['♪']);
      clock.advance(const Duration(seconds: 4));
      expect(lines, ['♪']);
      clock.advance(const Duration(seconds: 1));
      expect(lines, ['♪', 'One']);
      clock.advance(const Duration(seconds: 30));
      expect(lines, ['♪', 'One', 'Two', '♪', 'Three']);
      // After the last line: no timer left.
      expect(clock.active, 0);
    });

    test('the same position again sends nothing', () {
      follower.follow(_lyrics, at(12));
      follower.update(at(12));
      follower.update(at(13));
      expect(lines, ['One']);
      expect(clock.active, 1);
    });

    test('a seek sends the new line at once', () {
      follower.follow(_lyrics, at(12));
      follower.update(at(31));
      expect(lines, ['One', 'Three']);
      follower.update(at(11));
      expect(lines, ['One', 'Three', 'One']);
    });

    test('double speed: the next line comes twice as soon', () {
      follower.follow(_lyrics, at(12, speed: 2));
      clock.advance(const Duration(seconds: 3));
      expect(lines, ['One']);
      clock.advance(const Duration(seconds: 1));
      expect(lines, ['One', 'Two']);
    });

    test('paused: no timer; stop: nothing more', () {
      follower.follow(_lyrics, at(12, playing: false));
      expect(clock.active, 0);
      clock.advance(const Duration(minutes: 1));
      expect(lines, ['One']);
      follower.update(at(12));
      expect(clock.active, 1);
      follower.stop();
      expect(clock.active, 0);
      clock.advance(const Duration(minutes: 1));
      expect(lines, ['One']);
      expect(follower.isFollowing, isFalse);
    });
  });

  group('BulleController', () {
    late _Clock clock;
    late _FakeChannel channel;
    late ValueNotifier<bool> floating;
    late ValueNotifier<bool> lockScreen;
    late ValueNotifier<String> size;
    late BulleController controller;
    late Map<String, TimedLyrics?> lyrics;
    late int loads;

    const song = MediaItem(id: 'a', title: 'Song', artist: 'Artist');
    const other = MediaItem(id: 'b', title: 'Other', artist: 'Someone');

    BulleClock at(int seconds, {bool playing = true}) => BulleClock(
      playing: playing,
      position: Duration(seconds: seconds),
      updateTime: clock.now,
    );

    setUp(() {
      clock = _Clock();
      channel = _FakeChannel();
      floating = ValueNotifier(false);
      lockScreen = ValueNotifier(false);
      size = ValueNotifier('medium');
      lyrics = {'a': _lyrics, 'b': null};
      loads = 0;
      controller = BulleController(
        channel: channel,
        lyricsFor: (item) async {
          loads++;
          return lyrics[item.id];
        },
        floating: floating,
        lockScreen: lockScreen,
        size: size,
        labels: () => const {'close': 'Fermer', 'open': 'Ouvrir'},
        now: () => clock.now,
        timer: clock.timer,
      );
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('both off: no lyrics loaded, nothing sent', () async {
      controller
        ..setItem(song)
        ..setPlayback(at(12), active: true)
        ..setForeground(false);
      await settle();
      expect(loads, 0);
      expect(channel.calls, isEmpty);
      expect(clock.active, 0);
    });

    test('bubble: only in the background, line changes only', () async {
      floating.value = true;
      controller
        ..settingsChanged()
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      // The app is on screen: no work at all.
      expect(channel.calls, isEmpty);
      expect(loads, 0);
      controller.setForeground(false);
      await settle();
      expect(channel.calls, ['show One / Two']);
      controller.setPlayback(at(13), active: true);
      expect(channel.calls, ['show One / Two']);
      clock.advance(const Duration(seconds: 8));
      expect(channel.calls.last, 'show Two / Three');
      controller.setForeground(true);
      expect(channel.calls.last, 'hide');
      expect(clock.active, 0);
    });

    test('a long pause hides the bubble, play brings it back', () async {
      floating.value = true;
      controller
        ..settingsChanged()
        ..setForeground(false)
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      controller.setPlayback(at(12, playing: false), active: true);
      expect(channel.calls.last, 'show One / Two');
      clock.advance(const Duration(seconds: 21));
      expect(channel.calls.last, 'hide');
      expect(clock.active, 0);
      controller.setPlayback(at(12), active: true);
      expect(channel.calls.last, 'show One / Two');
    });

    test('stop hides; a song without lyrics shows nothing', () async {
      floating.value = true;
      controller
        ..settingsChanged()
        ..setForeground(false)
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      controller.setPlayback(at(0, playing: false), active: false);
      expect(channel.calls.last, 'hide');
      controller
        ..setPlayback(at(12), active: true)
        ..setItem(other);
      await settle();
      expect(channel.calls.last, 'hide');
      expect(clock.active, 0);
    });

    test('closed on « Fermer »: hidden until the next song', () async {
      floating.value = true;
      lyrics['b'] = _lyrics;
      controller
        ..settingsChanged()
        ..setForeground(false)
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      channel.onClosed ??= controller.bubbleClosed;
      controller.bubbleClosed('a');
      final count = channel.calls.length;
      clock.advance(const Duration(seconds: 10));
      expect(channel.calls.length, count);
      controller
        ..setItem(other)
        ..setPlayback(at(12), active: true);
      await settle();
      expect(channel.calls.last, 'show One / Two');
    });

    test('a new text size is sent', () async {
      floating.value = true;
      controller
        ..settingsChanged()
        ..setForeground(false)
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      size.value = 'large';
      controller.settingsChanged();
      expect(controller.bubbleShown?.size, 'large');
      expect(channel.calls.where((c) => c.startsWith('show')).length, 2);
    });

    test('lock line: swapped per line, restored on pause, off, '
        'gap and car', () async {
      lockScreen.value = true;
      controller
        ..settingsChanged()
        ..setItem(song)
        ..setPlayback(at(5), active: true);
      await settle();
      // Before the first line: the artist.
      expect(channel.calls, isEmpty);
      clock.advance(const Duration(seconds: 5));
      expect(channel.calls, ['lock a One']);
      clock.advance(const Duration(seconds: 10));
      expect(channel.calls, ['lock a One', 'lock a Two']);
      // The gap: the artist again.
      clock.advance(const Duration(seconds: 5));
      expect(channel.calls.last, 'clear');
      clock.advance(const Duration(seconds: 5));
      expect(channel.calls.last, 'lock a Three');
      controller.setPlayback(at(31, playing: false), active: true);
      expect(channel.calls.last, 'clear');
      controller.setPlayback(at(31), active: true);
      expect(channel.calls.last, 'lock a Three');
      controller.setCarConnected(true);
      expect(channel.calls.last, 'clear');
      controller.setCarConnected(false);
      expect(channel.calls.last, 'lock a Three');
      lockScreen.value = false;
      controller.settingsChanged();
      expect(channel.calls.last, 'clear');
      expect(clock.active, 0);
    });

    test('lock line: a new song restores the artist first', () async {
      lockScreen.value = true;
      controller
        ..settingsChanged()
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      expect(channel.calls, ['lock a One']);
      controller.setItem(other);
      expect(channel.calls.last, 'clear');
      await settle();
      expect(channel.calls.last, 'clear');
    });

    test('plain lyrics (no times) are not used', () async {
      lockScreen.value = true;
      lyrics['a'] = const TimedLyrics([
        LyricLine(Duration.zero, 'Plain'),
      ], synced: false);
      controller
        ..settingsChanged()
        ..setItem(song)
        ..setPlayback(at(12), active: true);
      await settle();
      expect(channel.calls, isEmpty);
      expect(clock.active, 0);
    });
  });

  group('permission', () {
    late _FakeChannel channel;
    late ValueNotifier<bool> setting;
    var explained = 0;

    setUp(() {
      channel = _FakeChannel();
      setting = ValueNotifier(false);
      explained = 0;
    });

    Future<bool> enable({bool accept = true}) => breezeEnableFloatingLyrics(
      setting: setting,
      channel: channel,
      explain: () async {
        explained++;
        return accept;
      },
      waitForReturn: () async {},
      recheckDelay: Duration.zero,
    );

    test('already allowed: on without a dialog', () async {
      channel.allowed = true;
      expect(await enable(), isTrue);
      expect(setting.value, isTrue);
      expect(explained, 0);
      expect(channel.calls, isEmpty);
    });

    test('granted on Android\'s page: on', () async {
      channel.grantOnReturn = true;
      expect(await enable(), isTrue);
      expect(explained, 1);
      expect(channel.calls, ['openSettings']);
      expect(setting.value, isTrue);
    });

    test('not granted: back off', () async {
      expect(await enable(), isFalse);
      expect(channel.calls, ['openSettings']);
      expect(setting.value, isFalse);
    });

    test('dialog cancelled: Android\'s page not opened, off', () async {
      expect(await enable(accept: false), isFalse);
      expect(channel.calls, isEmpty);
      expect(setting.value, isFalse);
    });

    test('the page cannot open: off', () async {
      channel.opens = false;
      expect(await enable(), isFalse);
      expect(setting.value, isFalse);
    });

    test('taken back in Android\'s settings: off on return', () async {
      setting.value = true;
      await breezeCheckFloatingLyricsAllowed(
        setting: setting,
        channel: channel,
      );
      expect(setting.value, isFalse);
      setting.value = true;
      channel.allowed = true;
      await breezeCheckFloatingLyricsAllowed(
        setting: setting,
        channel: channel,
      );
      expect(setting.value, isTrue);
    });
  });
}
