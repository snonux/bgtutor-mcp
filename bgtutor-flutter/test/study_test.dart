import 'dart:convert';

import 'package:bg_tutor/session.dart';
import 'package:bg_tutor/study.dart';
import 'package:bg_tutor/tutor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class FakeTutor extends Tutor {
  FakeTutor() : super(const Access('test', ''), http.Client());
  final uploads = <Json>[];
  bool offline = false;
  @override
  Future<Json> tool(String name, [Json arguments = const {}]) async {
    if (name != Tutor.syncTool) throw StateError(name);
    uploads.add(arguments);
    if (offline) throw const Problem('offline');
    final days = Map<String, int>.from(arguments['seconds']);
    days.update('2027-01-03', (s) => s + 20, ifAbsent: () => 20);
    return {'seconds': days, 'resume': arguments['resume']};
  }
}

void main() {
  late StudyLog log;
  late FakeTutor tutor;
  late DateTime time;
  late Transcript text;
  final chapter = Chapter.activity('Words', 'Words', 'drill');
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tutor = FakeTutor();
    time = DateTime(2027, 1, 3, 23, 59, 50);
    log = StudyLog(now: () => time);
    text = Transcript();
  });
  tearDown(() {
    log.disconnect();
    tutor.client.close();
  });
  void advance(int seconds) {
    time = time.add(Duration(seconds: seconds));
  }

  void phase(Phase phase, {bool hands = false, bool detected = false}) {
    log.observe(phase, handsFree: hands, detected: detected);
  }

  test(
    'split local midnight and Monday, add remote time once, cap idle',
    () async {
      await log.connect(tutor, 'a' * 32);
      log.begin(chapter, text);
      phase(Phase.speaking);
      advance(20);
      text.lines.add(Line(true, 'Как сте?'));
      phase(Phase.ready);
      advance(85);
      log.save();
      await log.sync();
      expect(log.stats.on(1), 30);
      expect(log.stats.week, 70);
      expect(log.stats.month, 100);
      expect(log.stats.activeDays, 2);
      log.background(true);
      advance(30);
      phase(Phase.listening, hands: true, detected: true);
      advance(10);
      phase(Phase.thinking, hands: true);
      advance(40);
      log.finish();
      expect(log.stats.month, 110);
      expect(tutor.uploads.last['seconds'], {
        '2027-01-03': 10,
        '2027-01-04': 80,
      });
    },
  );

  test('monthly totals reset separately from Monday weeks', () {
    final stats = StudyStats(DateTime(2027, 1, 1), {
      '2026-12-31': 123,
      '2027-01-01': 34,
    });
    expect(stats.week, 157);
    expect(stats.month, 34);
    expect(stats.activeDays, 1);
  });

  test('save on answer, retry offline checkpoint, exclude learner and tool content', () async {
    await log.connect(tutor, 'a' * 32);
    log.begin(chapter, text);
    tutor.offline = true;
    phase(Phase.speaking);
    text.lines.add(Line(true, 'я' * 400));
    advance(5);
    phase(Phase.ready);
    expect(log.resume?['status'], 'awaiting_answer');
    advance(3);
    text.typed('secret');
    text.lines.add(Line(false, 'secret', tool: true));
    phase(Phase.thinking);
    log.finish();
    await log.sync();
    expect(log.state, contains('unavailable'));
    final saved = log.resume!;
    expect(saved['status'], 'answered');
    expect(saved['turns'], 1);
    expect(saved['prompt'], 'я' * 360);
    expect(jsonEncode(tutor.uploads), isNot(contains('secret')));
    log.disconnect();
    tutor.resume = null;
    tutor.offline = false;
    await log.connect(tutor, 'a' * 32);
    expect(tutor.uploads.last['resume'], saved);
    expect(log.resume, saved);
    await Future<void>.delayed(Duration.zero);
    await log.sync();
    expect(log.stats.on(0), 28);
    expect(tutor.uploads.last.containsKey('resume'), false);
  });

  testWidgets(
    'minute autosave updates active progress and idle screen cannot steal resume',
    (tester) async {
      await log.connect(tutor, 'a' * 32);
      log.begin(chapter, text);
      phase(Phase.speaking);
      text.lines.add(Line(true, 'Въпрос'));
      advance(60);
      await tester.pump(const Duration(minutes: 1));
      expect(tutor.uploads.last['resume']['status'], 'in_progress');
      expect(tutor.uploads.last['seconds']['2027-01-04'], 50);
      advance(1);
      phase(Phase.ready);
      await tester.pump();
      tutor.acceptCheckpoint({
        ...log.resume!,
        'material_id': 'other',
        'updated_ms': time.millisecondsSinceEpoch + 1,
      });
      advance(60);
      await tester.pump(const Duration(minutes: 1));
      log.finish();
      expect(log.resume?['material_id'], 'other');
      expect(tutor.uploads.last.containsKey('resume'), false);
      log.disconnect();
    },
  );
}
