// Breeze 2.5 « Concentration »: the timer from timestamps (fake clock),
// pause and skip, a session kept across a restart, the calm mix, what the
// music does at each period, and the page (French, 130 % text, the 344 dp
// cover screen). Fake channel, player and notification.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/focus/focus_logic.dart';
import 'package:musify/ongaku/focus/focus_page.dart';
import 'package:musify/ongaku/focus/focus_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

class _Channel extends NoReveilChannel {
  List<int> times = const [];
  List<String> kinds = const [];

  @override
  Future<void> focusSchedule(List<int> times, List<String> kinds) async {
    this.times = times;
    this.kinds = kinds;
  }
}

class _Player extends FocusPlayer {
  bool isPlaying = false;
  double level = 1;
  final log = <String>[];

  @override
  bool get playing => isPlaying;
  @override
  Future<bool> play(List<Map> songs) async {
    log.add('play ${songs.length}');
    isPlaying = true;
    return true;
  }

  @override
  Future<bool> playRadio(String stationId) async {
    log.add('radio $stationId');
    isPlaying = true;
    return true;
  }

  @override
  Future<void> pause() async {
    log.add('pause');
    isPlaying = false;
  }

  @override
  Future<void> resume() async {
    log.add('resume');
    isPlaying = true;
  }

  @override
  void setLevel(double level) {
    log.add('level $level');
    this.level = level;
  }
}

class _Notifier extends FocusNotifier {
  String title = '';
  String body = '';
  DateTime? endsAt;
  bool cancelled = false;

  @override
  Future<void> show({
    required String title,
    required String body,
    DateTime? endsAt,
    bool ongoing = true,
  }) async {
    this.title = title;
    this.body = body;
    this.endsAt = endsAt;
  }

  @override
  Future<void> cancel() async => cancelled = true;
}

class _Library extends FocusLibrary {
  List<Map> songs = [
    {'ytid': 'a', 'title': 'Party Anthem (Remix)', 'artist': 'DJ'},
    {'ytid': 'b', 'title': 'Piano Nocturne', 'artist': 'Calm'},
    {'ytid': 'c', 'title': 'Morning', 'artist': 'Band'},
  ];

  @override
  List<Map> get pool => songs;
  @override
  Set<String> get downloadedIds => {'c'};
  @override
  bool get online => true;
  @override
  TasteProfile? get profile => null;
  @override
  List<({String id, String name})> get playlists => const [];
  @override
  List<({String id, String name})> get stations => const [];
  @override
  List<Map> playlist(String id) => const [];
}

Widget _app(Widget home) => MaterialApp(
  theme: getOngakuTheme(getOngakuColorScheme(null, null)),
  locale: const Locale('fr'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
    child: child!,
  ),
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime(2026, 12, 10, 9);

  group('timer', () {
    final session = FocusSession(plan: FocusPlan.classic, startedAt: start);

    test('25/5 × 4: work, break, …, the last work, done', () {
      expect(FocusPlan.classic.total, const Duration(minutes: 115));
      final points = session.points;
      expect(
        [for (final p in points) p.kind],
        ['break', 'work', 'break', 'work', 'break', 'work', 'done'],
      );
      expect(points.first.at, DateTime(2026, 12, 10, 9, 25));
      expect(points.last.at, DateTime(2026, 12, 10, 10, 55));
    });

    test('where the session is, from the clock alone', () {
      var m = session.at(start);
      expect(m.phase, FocusPhase.work);
      expect(m.round, 1);
      expect(m.left, const Duration(minutes: 25));
      expect(m.progress, 0);

      m = session.at(start.add(const Duration(minutes: 12, seconds: 30)));
      expect(m.left, const Duration(minutes: 12, seconds: 30));
      expect(m.progress, 0.5);

      m = session.at(start.add(const Duration(minutes: 27)));
      expect(m.phase, FocusPhase.rest);
      expect(m.round, 1);
      expect(m.left, const Duration(minutes: 3));

      m = session.at(start.add(const Duration(minutes: 31)));
      expect(m.phase, FocusPhase.work);
      expect(m.round, 2);

      m = session.at(start.add(const Duration(hours: 3)));
      expect(m.phase, FocusPhase.done);
      expect(m.progress, 1);
    });

    test('suspended: the time stops, then goes on later', () {
      final paused = session.pause(start.add(const Duration(minutes: 10)));
      final later = start.add(const Duration(hours: 1));
      expect(paused.at(later).left, const Duration(minutes: 15));
      expect(paused.nextPoint(later), isNull);
      final resumed = paused.resume(later);
      expect(resumed.paused, isFalse);
      expect(resumed.at(later).left, const Duration(minutes: 15));
      expect(resumed.startedAt, start.add(const Duration(minutes: 50)));
    });

    test('« Passer »: the next period starts now', () {
      final now = start.add(const Duration(minutes: 5));
      final skipped = session.skip(now);
      final m = skipped.at(now);
      expect(m.phase, FocusPhase.rest);
      expect(m.left, const Duration(minutes: 5));
    });

    test('kept across a restart, forgotten when long over', () {
      final json = session.toJson();
      final back = FocusSession.fromJson(
        json,
        now: start.add(const Duration(minutes: 40)),
      )!;
      expect(back.startedAt, start);
      expect(back.plan, FocusPlan.classic);
      expect(
        FocusSession.fromJson(json, now: start.add(const Duration(hours: 4))),
        isNull,
      );
      expect(FocusSession.fromJson('x', now: start), isNull);
    });

    test('custom plans stay in bounds', () {
      final plan = FocusPlan.classic.copyWith(work: 500, rest: 0, rounds: 99);
      expect(plan.work, FocusPlan.workRange.max);
      expect(plan.rest, FocusPlan.restRange.min);
      expect(plan.rounds, FocusPlan.roundsRange.max);
      expect(FocusPlan.fromJson({'work': 'x'}).work, 25);
    });
  });

  group('calm mix', () {
    test('calm songs first, loud ones last', () {
      expect(focusCalmScore({'title': 'Piano Nocturne'}) > 0, isTrue);
      expect(focusCalmScore({'title': 'Party Anthem (Remix)'}) < 0, isTrue);
      final mix = focusCalmMix(pool: _Library().songs, now: start);
      expect(mix.first['ytid'], 'b');
      expect(mix.last['ytid'], 'a');
    });

    test('offline: only downloaded songs', () {
      final mix = focusCalmMix(
        pool: _Library().songs,
        now: start,
        onlyIds: {'c'},
      );
      expect([for (final s in mix) s['ytid']], ['c']);
    });
  });

  group('service', () {
    late Directory directory;
    late _Channel channel;
    late _Player player;
    late _Notifier notifier;
    late DateTime now;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('breeze_focus');
      Hive.init(directory.path);
      for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
        await Hive.openBox(name);
      }
    });

    tearDownAll(() async {
      await Future.any<void>([
        Hive.close(),
        Future<void>.delayed(const Duration(seconds: 2)),
      ]);
      await directory.delete(recursive: true);
    });

    setUp(() async {
      await Hive.box('settings').clear();
      BreezeFocus.resetForTests();
      channel = _Channel();
      player = _Player();
      notifier = _Notifier();
      now = start;
      BreezeFocus.channel = () => channel;
      BreezeFocus.player = player;
      BreezeFocus.notifier = notifier;
      BreezeFocus.library = _Library();
      BreezeFocus.clock = () => now;
    });

    tearDown(BreezeFocus.resetForTests);

    test('a session: chimes on Android, music, breaks pause it', () async {
      final ok = await BreezeFocus.begin(
        plan: const FocusPlan(rounds: 2),
        music: FocusMusic.calm,
        breakMode: FocusBreakMode.pause,
      );
      expect(ok, isTrue);
      expect(player.log, ['play 3']);
      expect(channel.kinds, ['break', 'work', 'done']);
      expect(channel.times.first, start.millisecondsSinceEpoch + 25 * 60000);
      expect(notifier.title, 'Work');
      expect(notifier.endsAt, DateTime(2026, 12, 10, 9, 25));

      now = start.add(const Duration(minutes: 25));
      BreezeFocus.tick();
      expect(player.log.last, 'pause');
      expect(BreezeFocus.period.value, (FocusPhase.rest, 1));

      // Android's chime for the same change: nothing more happens.
      BreezeFocus.tick();
      expect(player.log.where((e) => e == 'pause').length, 1);

      now = start.add(const Duration(minutes: 30));
      BreezeFocus.tick();
      expect(player.log.last, 'resume');

      now = start.add(const Duration(minutes: 55));
      BreezeFocus.tick();
      expect(BreezeFocus.period.value!.$1, FocusPhase.done);
      expect(notifier.title, 'Done');
    });

    test('« Baisser »: the music plays quieter during breaks', () async {
      await BreezeFocus.begin(
        plan: FocusPlan.classic,
        music: FocusMusic.keep,
        breakMode: FocusBreakMode.lower,
      );
      now = start.add(const Duration(minutes: 26));
      BreezeFocus.tick();
      expect(player.level, focusBreakLevel);
      // Stopped during a break: the volume comes back.
      await BreezeFocus.stop();
      expect(player.level, 1);
      expect(channel.times, isEmpty);
      expect(notifier.cancelled, isTrue);
      expect(Hive.box('settings').get('breezeFocusSession'), isNull);
    });

    test('suspend and resume: Android forgets the chimes meanwhile', () async {
      await BreezeFocus.begin(
        plan: FocusPlan.classic,
        music: FocusMusic.calm,
        breakMode: FocusBreakMode.pause,
      );
      now = start.add(const Duration(minutes: 10));
      await BreezeFocus.hold();
      expect(channel.times, isEmpty);
      expect(player.log.last, 'pause');
      expect(notifier.endsAt, isNull);
      now = start.add(const Duration(minutes: 40));
      await BreezeFocus.resume();
      expect(player.log.last, 'resume');
      expect(
        channel.times.first,
        start.millisecondsSinceEpoch + (40 + 15) * 60000,
      );
    });

    test('the app comes back: the session is where the clock says', () async {
      await BreezeFocus.begin(
        plan: FocusPlan.classic,
        music: FocusMusic.calm,
        breakMode: FocusBreakMode.pause,
      );
      // The app is killed and opened again 27 minutes later.
      BreezeFocus.session.value = null;
      BreezeFocus.resetForTests();
      BreezeFocus.channel = () => channel;
      BreezeFocus.player = player;
      BreezeFocus.notifier = notifier;
      BreezeFocus.clock = () => now;
      now = start.add(const Duration(minutes: 27));
      BreezeFocus.start();
      expect(BreezeFocus.session.value, isNotNull);
      expect(BreezeFocus.period.value, (FocusPhase.rest, 1));
      expect(notifier.endsAt, DateTime(2026, 12, 10, 9, 30));
    });

    testWidgets('page: setup, then the session (cover screen, 130 %)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(344, 880) * 3;
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app(const FocusPage()));
      await tester.pump();
      expect(find.text('Concentration'), findsOneWidget);
      expect(find.text('25 / 5'), findsOneWidget);
      expect(find.text('50 / 10'), findsOneWidget);
      expect(find.text('Mix calme'), findsOneWidget);
      expect(find.text('Pendant les pauses'), findsOneWidget);
      expect(find.text('25:00'), findsOneWidget);
      expect(find.text('1 h 55 au total'), findsOneWidget);

      await tester.tap(find.text('Sur mesure'));
      await tester.pump();
      expect(find.text('Tours'), findsOneWidget);
      await tester.tap(find.text('50 / 10'));
      await tester.pump();
      expect(find.text('50:00'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commencer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(BreezeFocus.session.value!.plan.work, 50);
      expect(find.text('Suspendre'), findsOneWidget);
      expect(find.text('Passer'), findsOneWidget);
      expect(find.text('Arrêter'), findsOneWidget);
      expect(find.textContaining('Fin à'), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Arrêter'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(BreezeFocus.session.value, isNull);
      expect(find.text('Commencer'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
