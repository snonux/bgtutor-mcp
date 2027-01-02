// With no arguments start a fresh local server. --live runs only reads on f3s.
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:bg_tutor/tutor.dart';

void check(bool valid, String what) {
  if (!valid) throw StateError(what);
}

Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--live') {
    final tutor = Tutor(await Access.vault(), http.Client());
    try {
      await verify(tutor);
    } finally {
      tutor.client.close();
    }
    return;
  }
  check(args.isEmpty, 'Use no arguments or --live');
  final dir = await Directory.systemTemp.createTemp('bg-tutor-test-');
  try {
    final assets = Directory('../../bgtutor-assets/citizenship-test')
        .resolveSymbolicLinksSync();
    await Link('${dir.path}/citizenship-test').create(assets);
    final bin = '${dir.path}/bgtutor';
    final build = await Process.run('go', [
      'build',
      '-o',
      bin,
      './cmd/bgtutor',
    ], workingDirectory: '../bgtutor-mcp');
    check(build.exitCode == 0, 'Go build failed');
    await local(bin, dir.path);
  } finally {
    await dir.delete(recursive: true);
  }
}

Future<void> local(String bin, String root) async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  final process = await Process.start(
    bin,
    [
      'serve',
      '--addr',
      '127.0.0.1:$port',
      '--data-dir',
      root,
      '--mode',
      'citizenship',
    ],
    environment: {'BGTUTOR_TOKEN': ''},
  );
  final tutor = Tutor.localTest(http.Client(), port);
  try {
    for (int n = 0; n < 40; n++) {
      try {
        final r = await tutor.client.get(tutor.endpoint.resolve('/healthz'));
        if (r.statusCode == 200) break;
      } on http.ClientException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    await verify(tutor);
  } finally {
    tutor.client.close();
    process.kill();
    await process.exitCode;
  }
}

Future<void> verify(Tutor t) async {
  final sections = await t.chapters();
  check(
    t.tools.length == 30 &&
        t.functions.length == 28 &&
        t.toolsFor(null).length == 18,
    'Tool discovery',
  );
  check(
    (await t.tool(Tutor.syncTool))['seconds'] is Json &&
        !t.modelTool(Tutor.syncTool),
    'Read study history',
  );
  final scenes = await t.tool('list_scenarios');
  check(scenes['scenarios'].length >= 30, 'Scenario library');
  final data = await t.tool('start_conversation', {'scenario': 'restaurant'});
  final scene = Chapter.talk(data);
  check(
    t.toolsFor(scene).length == 16 && !t.offered(Tutor.talkSync, scene),
    'Conversation tools',
  );
  check(
    (await t.tool('get_conversation_context', {
          'scenario': 'free',
        }))['scene']['id'] ==
        'free',
    'Free talk',
  );
  check(
    (await t.tool('introduce_complication', {
          'scenario': 'restaurant',
          'number': 1,
        }))['line'] ==
        data['scene']['twist'],
    'Twist',
  );
  check(
    (await t.tool('get_conversation_stats'))['suggested_level'] != null,
    'Practice level',
  );
  await t.tool('resume_conversation');
  final episodes = await t.tool('list_episodes');
  final episode = (episodes['episodes'] as List)
      .where((e) => e['ready'] == true)
      .firstOrNull;
  if (episode != null) {
    await t.tool('get_paragraph', {
      'episode_id': episode['episode_id'],
      'index': 1,
    });
    await t.tool('read_episode', {'episode_id': episode['episode_id']});
  }
  stdout.writeln(
    'PASS ${scenes["scenarios"].length} scenarios, ${episodes["count"]} podcasts',
  );
  final first = sections.firstWhere((c) => c.grammar);
  check((await t.lesson(first)).contains('Gender of nouns'), 'Grammar');
  final exam = {'test_id': t.tests.first['test_id']};
  final question = {...exam, 'index': 1};
  final q = await t.tool('get_citizenship_question', question);
  check(q['question']['choices'].length == 4, 'Choices');
  final f = await t.tool('check_citizenship_answer', {
    ...question,
    'answer': 'А',
  });
  check(f['correct_answer'] is String, 'Feedback');
  final full = await t.tool('get_citizenship_exam', exam);
  check(full['questions'].length == 20 && !full.containsKey('answers'), 'Exam');
  for (final name in [
    'list_vocabulary',
    'get_vocabulary_drill',
    'list_mistakes',
    'get_mistake_quiz',
  ]) {
    check((await t.tool(name)).isNotEmpty, name);
  }
  stdout.writeln(
    'PASS ${t.endpoint.host}: 30 tools discovered, citizenship and conversations OK',
  );
  if (t.endpoint.host != '127.0.0.1') return;
  await writes(t, exam, first);
  final talk = data['talk'];
  final cp = {
    'material_id': scene.id,
    'index': 0,
    'talk': talk,
    'turns': 3,
    'updated_ms': DateTime.now().millisecondsSinceEpoch,
    'prompt': 'Какво ще желаете?',
    'status': 'awaiting_answer',
  };
  await t.tool(Tutor.talkSync, {'resume': cp});
  check(
    (await t.tool('resume_conversation'))['talk']['id'] == talk['id'],
    'Resume scene',
  );
  final result = await t.tool('finish_conversation', {
    'session_id': talk['id'],
    'confidence': 'steady',
    'comprehension': 'strong',
    'feedback': 'Браво!',
  });
  check(result['completed']['restaurant'] == 1, 'Conversation feedback');
  stdout.writeln('PASS independent conversation resume and review');
}

Future<void> writes(Tutor t, Json exam, Chapter c) async {
  check(
    t.endpoint.host == '127.0.0.1' && t.access.token.isEmpty,
    'Local fixture required',
  );
  final progress = await t.tool('record_citizenship_progress', {
    'material_id': c.id,
    'index': 1,
    'status': 'review',
    'note': 'Test',
  });
  check(
    progress['status'] == 'review' &&
        (await t.plan()).any((c) => c.note == 'Test'),
    'Progress',
  );
  final grade = await t.tool('grade_citizenship_exam', {
    ...exam,
    'answers': [
      for (int i = 1; i <= 20; i++) {'index': i, 'answer': ''},
    ],
  });
  check(grade['score'] == 0, 'Grade');
  const term = {'term': 'книга'};
  await t.tool('save_vocabulary', {...term, 'translation': 'book'});
  check((await t.tool('get_vocabulary_drill'))['due_count'] == 1, 'Drill');
  await t.tool('record_vocabulary_review', {...term, 'result': 'recalled'});
  await t.tool('delete_vocabulary', term);
  check(
    (await t.tool('get_vocabulary_drill'))['total_saved'] == 0,
    'Delete word',
  );
  final entry = await t.tool('log_mistake', {
    'said': 'нов книга',
    'correct': 'нова книга',
    'meaning': 'a new book',
  });
  final id = {'id': entry['mistake']['id']};
  check((await t.tool('get_mistake_quiz'))['due_count'] == 1, 'Quiz');
  await t.tool('record_mistake_review', {...id, 'result': 'recalled'});
  await t.tool('delete_mistake', id);
  check(
    (await t.tool('get_mistake_quiz'))['total_logged'] == 0,
    'Delete mistake',
  );
  final day = DateTime.now().toIso8601String().substring(0, 10);
  final payload = {
    'device': 'a' * 32,
    'seconds': {day: 75},
    'resume': {
      'material_id': c.id,
      'index': c.index,
      'prompt': 'Как се казвате?',
      'turns': 2,
      'status': 'awaiting_answer',
      'updated_ms': DateTime.now().millisecondsSinceEpoch,
    },
  };
  await t.tool(Tutor.syncTool, payload);
  await t.tool(Tutor.syncTool, {
    'device': 'b' * 32,
    'seconds': {day: 100},
  });
  check(
    (await t.tool(Tutor.syncTool, payload))['seconds'][day] == 175,
    'Two devices and retry',
  );
  await t.plan();
  check(
    t.matches(c) && t.resume?['prompt'] == 'Как се казвате?',
    'Resume lesson from plan',
  );
  stdout.writeln('PASS all 9 writes in disposable library');
}
