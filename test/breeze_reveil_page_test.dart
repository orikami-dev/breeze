// Breeze 2.5 « Réveil »: the alarm list, the editor, the ringing screen
// (French, 130 % text, the 344 dp cover screen of the Fold) and the app's
// part while an alarm rings (music already playing, no network, a call).
// Fake Android channel and player: nothing rings, nothing plays.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_logic.dart';
import 'package:musify/ongaku/reveil/reveil_page.dart';
import 'package:musify/ongaku/reveil/reveil_ring_page.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

class FakeReveilChannel extends ReveilChannel {
  final calls = <String>[];
  String? lastJson;
  ReveilStatus answer = const ReveilStatus();
  String dartAnswer = 'ok';

  @override
  bool get supported => true;

  @override
  Future<ReveilStatus?> sync(
    String alarmsJson,
    Map<String, String> labels, {
    List<int> clearSpent = const [],
  }) async {
    calls.add('sync');
    lastJson = alarmsJson;
    // Android forgets the once-only alarms the app has read.
    if (clearSpent.isNotEmpty) {
      answer = ReveilStatus(next: answer.next, spent: const []);
    }
    return answer;
  }

  @override
  Future<ReveilStatus?> status() async => answer;
  @override
  Future<void> clearMissed() async {}
  @override
  Future<void> cancelSnooze(int id) async => calls.add('cancelSnooze $id');
  @override
  Future<bool> openSettings(String which) async {
    calls.add('open $which');
    return true;
  }

  @override
  Future<bool> requestNotifications() async => true;
  @override
  Future<ReveilRing?> ringState() async => null;
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> snooze() async => calls.add('snooze');
  @override
  Future<String> dartPlaying(String title, String artist) async {
    calls.add('dartPlaying $title');
    return dartAnswer;
  }

  @override
  Future<void> dartFailed() async => calls.add('dartFailed');
  @override
  Future<void> preview(int id) async => calls.add('preview $id');
  @override
  Future<void> focusSchedule(List<int> times, List<String> kinds) async {}
  @override
  Future<void> focusChime(String kind) async {}
  ReveilListener? listener;
  @override
  void listen(ReveilListener listener) => this.listener = listener;
}

class FakeReveilPlayer extends ReveilPlayer {
  bool isPlaying = false;
  bool alarmOutput = false;
  double level = 1;
  final played = <List<Map>>[];
  var paused = 0;

  @override
  bool get playing => isPlaying;
  @override
  bool get busy => isPlaying;
  @override
  ({String title, String artist}) get nowPlaying =>
      (title: 'Clair de lune', artist: 'Debussy');
  @override
  Future<bool> play(List<Map> songs) async {
    played.add(songs);
    isPlaying = true;
    return true;
  }

  @override
  Future<bool> playRadio(String stationId) async => false;
  @override
  Future<void> pause() async {
    paused++;
    isPlaying = false;
  }

  @override
  Future<void> setAlarmOutput(bool on) async => alarmOutput = on;
  @override
  void setLevel(double level) => this.level = level;
}

class FakeReveilLibrary extends ReveilLibrary {
  FakeReveilLibrary({this.isOnline = true});

  bool isOnline;
  List<Map> favs = [
    {'ytid': 'a', 'title': 'Aube', 'artist': 'X'},
    {'ytid': 'b', 'title': 'Brume', 'artist': 'Y'},
  ];
  List<Map> files = [
    {'ytid': 'b', 'title': 'Brume', 'artist': 'Y', 'audioPath': '/d/b.m4a'},
  ];

  @override
  List<Map> get favorites => favs;
  @override
  List<Map> get downloads => files;
  @override
  List<({String id, String name})> get playlists => const [];
  @override
  List<({String id, String name})> get stations => const [];
  @override
  List<Map> playlist(String id) => const [];
  @override
  List<Map> get keptDailyMix => const [];
  @override
  Future<List<Map>> dailyMix() async => const [];
  @override
  bool get online => isOnline;
}

Widget _app(Widget home) => MaterialApp(
  theme: getOngakuTheme(getOngakuColorScheme(null, null)),
  locale: const Locale('fr'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  // A French phone shows the time on 24 hours.
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
    child: child!,
  ),
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FakeReveilChannel channel;
  late FakeReveilPlayer player;
  late FakeReveilLibrary library;
  // Wednesday 9 December 2026, 06:00 (local time).
  final now = DateTime(2026, 12, 9, 6);

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_reveil');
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
    BreezeReveil.resetForTests();
    channel = FakeReveilChannel();
    player = FakeReveilPlayer();
    library = FakeReveilLibrary();
    BreezeReveil.channel = channel;
    BreezeReveil.player = player;
    BreezeReveil.library = library;
    BreezeReveil.clock = () => now;
  });

  tearDown(BreezeReveil.resetForTests);

  void coverScreen(WidgetTester tester, {double text = 1.3}) {
    tester.view.physicalSize = const Size(344, 880) * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  group('service', () {
    test('alarms are kept, sorted, and sent with their offline plan', () async {
      await BreezeReveil.save(
        const ReveilAlarm(id: 2, hour: 8, minute: 0, days: ReveilDays.every),
      );
      await BreezeReveil.save(
        const ReveilAlarm(id: 1, hour: 6, minute: 30, days: ReveilDays.every),
      );
      expect([for (final a in BreezeReveil.alarms.value) a.id], [1, 2]);
      expect(channel.lastJson, contains('/d/b.m4a'));
      expect(channel.lastJson, contains('"needsApp":true'));
      // Read back from the box (the backups keep them).
      BreezeReveil.alarms.value = const [];
      BreezeReveil.load();
      expect(BreezeReveil.alarms.value.length, 2);
    });

    test('a once-only alarm counts from the moment it is turned on', () async {
      await BreezeReveil.save(const ReveilAlarm(id: 1, hour: 7, minute: 0));
      final alarm = BreezeReveil.alarms.value.single;
      expect(alarm.armedAt, now.millisecondsSinceEpoch);
      expect(BreezeReveil.nextRing(alarm), DateTime(2026, 12, 9, 7));
    });

    test('Android says a once-only alarm is over: it is turned off', () async {
      await BreezeReveil.save(const ReveilAlarm(id: 1, hour: 7, minute: 0));
      channel.answer = const ReveilStatus(spent: [1]);
      await BreezeReveil.refresh();
      expect(BreezeReveil.alarms.value.single.enabled, isFalse);
    });

    test(
      'music already plays: it becomes the alarm, then comes back',
      () async {
        await BreezeReveil.save(
          const ReveilAlarm(id: 1, hour: 6, minute: 0, days: ReveilDays.every),
        );
        await BreezeReveil.start();
        player.isPlaying = true;
        final answer = await channel.listener!.onRingStart(
          const ReveilRing(id: 1, hour: 6, minute: 0, rampMs: 60000),
        );
        expect(answer, 'playing');
        expect(player.alarmOutput, isTrue, reason: 'alarm volume');
        expect(player.level, reveilStartGain, reason: 'the rise starts low');
        expect(player.played, isEmpty, reason: 'the queue is kept');
        channel.listener!.onRingEnd(1, 'stop');
        await Future<void>.delayed(Duration.zero);
        expect(player.alarmOutput, isFalse, reason: 'media volume again');
        expect(player.level, 1);
        expect(BreezeReveil.ringing.value, isNull);
      },
    );

    test('streamed music with a network: the app plays it', () async {
      await BreezeReveil.save(
        const ReveilAlarm(id: 1, hour: 6, minute: 0, days: ReveilDays.every),
      );
      await BreezeReveil.start();
      final answer = await channel.listener!.onRingStart(
        const ReveilRing(id: 1, hour: 6, minute: 0, needsApp: true),
      );
      expect(answer, 'trying');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(player.played.single.length, 2);
      channel.listener!.onRingEnd(1, 'stop');
    });

    test('no network: the alarm plays by itself', () async {
      library.isOnline = false;
      await BreezeReveil.start();
      final answer = await channel.listener!.onRingStart(
        const ReveilRing(id: 1, hour: 6, minute: 0, needsApp: true),
      );
      expect(answer, 'no');
      expect(player.played, isEmpty);
      expect(player.alarmOutput, isFalse);
    });

    test(
      'the alarm takes over (a call, a failure): the app goes quiet',
      () async {
        await BreezeReveil.start();
        player.isPlaying = true;
        await channel.listener!.onRingStart(
          const ReveilRing(id: 1, hour: 6, minute: 0),
        );
        channel.listener!.onRingYield();
        await Future<void>.delayed(Duration.zero);
        expect(player.paused, 1);
        expect(player.alarmOutput, isFalse);
        expect(player.level, 1);
      },
    );

    test('« Répéter » and « Arrêter » reach Android', () async {
      BreezeReveil.ringing.value = const ReveilRing(
        id: 1,
        hour: 6,
        minute: 0,
        snoozeMinutes: 5,
      );
      await BreezeReveil.snoozeRing();
      expect(channel.calls, contains('snooze'));
      expect(BreezeReveil.ringing.value, isNull);
      BreezeReveil.ringing.value = const ReveilRing(id: 1, hour: 6, minute: 0);
      await BreezeReveil.stopRing();
      expect(channel.calls, contains('stop'));
    });
  });

  group('pages', () {
    testWidgets('empty list, cover screen, large text', (tester) async {
      coverScreen(tester);
      await tester.pumpWidget(_app(const ReveilPage()));
      await tester.pump();
      expect(find.text('Réveil'), findsWidgets);
      expect(find.text('Aucun réveil'), findsOneWidget);
      expect(find.text('Ajouter'), findsOneWidget);
      expect(find.text('Conseils de fiabilité'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('alarms with their next ring, then the editor', (tester) async {
      coverScreen(tester);
      BreezeReveil.alarms.value = const [
        ReveilAlarm(id: 1, hour: 7, minute: 0, days: ReveilDays.weekdays),
        ReveilAlarm(
          id: 2,
          hour: 9,
          minute: 30,
          enabled: false,
          days: ReveilDays.weekend,
          source: ReveilSource.downloads,
        ),
      ];
      await tester.pumpWidget(_app(const ReveilPage()));
      await tester.pump();
      expect(find.text('07:00'), findsOneWidget);
      expect(find.text('09:30'), findsOneWidget);
      expect(find.text('En semaine · Favoris'), findsOneWidget);
      expect(find.text('Le week-end · Téléchargements'), findsOneWidget);
      expect(find.text('Sonne dans 1 h 00'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));

      await tester.tap(find.text('07:00'));
      await tester.pumpAndSettle();
      expect(find.text('Modifier le réveil'), findsOneWidget);
      expect(find.text('Montée du volume'), findsOneWidget);
      expect(find.text('Enregistrer'), findsOneWidget);
      await tester.ensureVisible(find.text('Supprimer'));
      expect(find.text('Supprimer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Android does not allow exact alarms: a way out', (
      tester,
    ) async {
      coverScreen(tester);
      channel.answer = const ReveilStatus(exact: false);
      BreezeReveil.status.value = channel.answer;
      await tester.pumpWidget(_app(const ReveilPage()));
      await tester.pump();
      expect(find.text('Alarmes exactes désactivées'), findsOneWidget);
      await tester.tap(find.text('Autoriser'));
      await tester.pump();
      expect(channel.calls, contains('open exact'));
    });

    for (final text in [1.3, 2.0]) {
      testWidgets('ringing screen, cover screen, text ×$text', (tester) async {
        coverScreen(tester, text: text);
        BreezeReveil.ringing.value = const ReveilRing(
          id: 1,
          hour: 7,
          minute: 0,
          label: 'Favoris',
          snoozeMinutes: 5,
          phase: 'dart',
          title: 'Clair de lune',
          artist: 'Debussy',
        );
        await tester.pumpWidget(_app(const ReveilRingPage()));
        await tester.pump();
        expect(find.text('Arrêter'), findsOneWidget);
        expect(find.text('Répéter · 5 min'), findsOneWidget);
        expect(find.text('Clair de lune'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Arrêter'));
        await tester.pump();
        expect(channel.calls, contains('stop'));
        expect(BreezeReveil.ringing.value, isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('ringing during a call: the music waits', (tester) async {
      coverScreen(tester);
      BreezeReveil.ringing.value = const ReveilRing(
        id: 1,
        hour: 7,
        minute: 0,
        phase: 'held',
      );
      await tester.pumpWidget(_app(const ReveilRingPage()));
      await tester.pump();
      expect(find.text('Après l’appel'), findsOneWidget);
      expect(find.text('Arrêter'), findsOneWidget);
      expect(find.textContaining('Répéter'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
