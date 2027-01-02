import 'package:bg_tutor/everyday.dart';
import 'package:bg_tutor/session.dart';
import 'package:bg_tutor/study.dart';
import 'package:bg_tutor/tutor.dart';
import 'package:bg_tutor/voice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

Json scene(String name) => {
  'id': name,
  'title': name,
  'category': 'Transport',
  'goal': 'Ask for directions',
};
Json contextFor(String id) => {
  'scene': scene(id),
  'talk': {
    'id': id,
    'options': {
      'scenario': id,
      'level': 'A2',
      'style': 'roleplay',
      'corrections': 'natural',
    },
    'complication': 0,
  },
};

class Demo extends Tutor {
  Demo() : super(const Access('test', ''), http.Client());
  final uploads = <Json>[];
  @override
  Future<Json> tool(String name, [Json arguments = const {}]) async {
    if (name == 'list_scenarios') {
      return {
        'scenarios': [
          scene('taxi'),
          for (int i = 1; i < 30; i++) scene('train $i'),
          scene('bus'),
        ],
      };
    }
    if (name == 'get_conversation_stats') {
      return {
        'suggested_level': 'A2',
        'sessions': 0,
        'recent': [],
        'seconds': {},
        'completed': {},
      };
    }
    uploads.add({'name': name, ...arguments});
    return {'seconds': arguments['seconds'], 'resume': arguments['resume']};
  }
}

void main() {
  late Demo tutor;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tutor = Demo();
  });
  tearDown(() => tutor.client.close());
  test('mode tool separation and Bulgarian speech policy', () {
    for (final name in [
      'start_conversation',
      'save_vocabulary',
      'get_citizenship_plan',
      'get_paragraph',
      Tutor.talkSync,
      Tutor.syncTool,
    ]) {
      tutor.tools[name] = {'name': name};
    }
    final chat = Chapter.talk(contextFor('taxi'));
    final config = Voice.configuration(tutor, chapter: chat);
    expect((config['tools'] as List).map((t) => t['name']), [
      'start_conversation',
      'save_vocabulary',
    ]);
    expect(config['instructions'], endsWith(Voice.teachingLanguage));
    expect(tutor.offered('start_conversation', null), false);
    expect(
      tutor.offered(
        'get_paragraph',
        Chapter.activity('Show', 'podcast/id', ''),
      ),
      true,
    );
  });

  test('conversation time contributes to both timers and leaves citizenship bookmark intact', () async {
    var now = DateTime(2027, 1, 1);
    final all = StudyLog(now: () => now),
        chat = StudyLog(now: () => now, conversation: true);
    final transcript = Transcript();
    tutor.resume = {'material_id': 'study', 'updated_ms': 1};
    final chapter = Chapter.talk({
      ...contextFor('taxi'),
      'resume': {'turns': 3},
    });
    for (final log in [all, chat]) {
      await log.connect(tutor, 'a' * 32);
      log.begin(chapter, transcript);
      log.observe(Phase.speaking, handsFree: true, detected: false);
    }
    transcript.lines.add(Line(true, 'Накъде?'));
    now = now.add(const Duration(seconds: 8));
    transcript.typed('secret');
    for (final log in [all, chat]) {
      log.observe(Phase.thinking, handsFree: true, detected: false);
      expect(log.stats.on(0), 8);
    }
    expect(tutor.uploads.last['resume']['turns'], 4);
    expect(tutor.resume!['material_id'], 'study');
    expect(
      tutor.uploads
          .where((e) => e['name'] == Tutor.syncTool)
          .every((e) => !e.containsKey('resume')),
      true,
    );
    chapter.everyday!.switchScene(contextFor('bus'), transcript.lines.length);
    chapter.everyday!.twist(1);
    transcript.lines.add(Line(true, 'Коя спирка?'));
    now = now.add(const Duration(seconds: 1));
    chat.save();
    final saved = tutor.uploads.last['resume'];
    expect(saved['turns'], 0);
    expect(saved['talk']['complication'], 1);
    expect(saved['material_id'], 'talk/bus');
    expect(tutor.uploads.toString(), isNot(contains('secret')));
    for (final log in [all, chat]) {
      log.finish();
      log.disconnect();
    }
  });

  testWidgets('phone and desktop scene selection, walking and stats', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 600));
    await tester.pumpWidget(MaterialApp(home: EverydayPage(tutor)));
    await tester.pumpAndSettle();
    expect(find.text('Just talk'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(find.text('bus').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(find.text('taxi').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pumpAndSettle();
    expect(find.text('Immersion'), findsOneWidget);
    expect(find.text('A1'), findsOneWidget);
    expect(find.textContaining('Confirm hands-free'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pumpAndSettle();
    expect(find.text('Conversation stats'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(920, 780));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'taxi');
    await tester.pumpAndSettle();
    expect(find.text('taxi'), findsWidgets);
    expect(find.text('bus'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
