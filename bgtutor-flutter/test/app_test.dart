import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bg_tutor/main.dart';
import 'package:bg_tutor/session.dart';
import 'package:bg_tutor/tutor.dart';
import 'package:bg_tutor/voice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Bulgarian teaching policy takes priority over bilingual MCP hints', () {
    final tutor = Tutor(const Access('', ''), http.Client())
      ..instructions = 'Explain in English when helpful.';
    addTearDown(tutor.client.close);
    final config = Voice.configuration(tutor);
    expect(config['instructions'], startsWith(tutor.instructions));
    expect(config['instructions'], endsWith(Voice.teachingLanguage));
    expect(config['instructions'], contains('Teach exclusively in Bulgarian'));
    expect(
      config['instructions'],
      contains('only when the learner explicitly asks'),
    );
    expect(config['audio']['input']['transcription']['language'], 'bg');
  });

  test('Only accepts the matching JSON-RPC result in JSON or an SSE event', () {
    const body = '{"id":42,"jsonrpc":"2.0","result":{"ok":true}}';
    expect(Tutor.decode(body, 42)['ok'], true);
    expect(
      Tutor.decode('event: message\r\ndata: $body\r\n\r\n', 42)['ok'],
      true,
    );
    expect(() => Tutor.decode(body, 41), throwsA(isA<Problem>()));
    expect(
      () => Tutor.decode('{"id":42,"result":{"isError":true}}', 42),
      throwsA(isA<Problem>()),
    );
  });

  test(
    'f3s auth, MCP startup and paging, no credentials in Realtime config',
    () async {
      final client = MockClient((request) async {
        expect(request.url.host, Tutor.host);
        expect(request.headers['Authorization'], 'Bearer mcp-test-only');
        expect(request.followRedirects, isFalse);
        final rpc = jsonDecode(utf8.decode(request.bodyBytes));
        final params = rpc['params'];
        if (rpc['method'] == 'initialize') {
          for (final dir in ['.', '../bgtutor-linux', '../bgtutor-android']) {
            final version = File('$dir/pubspec.yaml')
                .readAsLinesSync()
                .singleWhere((s) => s.startsWith('version:'))
                .split(' ')
                .last
                .split('+')
                .first;
            expect(params['clientInfo']['version'], version);
          }
        }
        if (rpc['method'] == 'notifications/initialized') {
          expect(rpc.containsKey('id'), false);
          return http.Response('', 202);
        }
        final result = switch (rpc['method']) {
          'initialize' => {
            'serverInfo': {
              'name': 'bulgarian-citizenship-tutor',
              'version': '1',
            },
            'instructions': 'Teach Bulgarian',
            'protocolVersion': '2025-03-26',
          },
          'tools/list' =>
            params['cursor'] == null
                ? {
                    'nextCursor': 'page2',
                    'tools': [
                      {
                        'name': 'list_citizenship_materials',
                        'annotations': {'readOnlyHint': true},
                      },
                    ],
                  }
                : {
                    'tools': [
                      {'name': 'get_citizenship_plan'},
                      {'name': 'delete_mistake'},
                    ],
                  },
          'tools/call' => {
            'structuredContent': params['name'] == 'list_citizenship_materials'
                ? {'tests': []}
                : {
                    'sections': [
                      {
                        'material_id': 'study/interview',
                        'index': 1,
                        'title': 'Interview',
                      },
                    ],
                  },
          },
          _ => fail('unexpected RPC'),
        };
        return http.Response(
          jsonEncode({'id': rpc['id'], 'result': result}),
          200,
        );
      });
      final tutor = Tutor(
        const Access('mcp-test-only', 'openai-test-only'),
        client,
      );
      expect((await tutor.chapters()).single.title, 'Interview');
      expect(tutor.readOnly('delete_mistake'), false);
      expect(tutor.readOnly('list_citizenship_materials'), true);
      expect(tutor.functions.length, 3);
      expect(
        jsonEncode(Voice.configuration(tutor)),
        isNot(contains('test-only')),
      );
      await expectLater(tutor.tool('not_advertised'), throwsA(isA<Problem>()));
    },
  );

  test('Transcription stays in order across late and multi-part replies', () {
    final list = Transcript()..spoken();
    list.update({'type': 'input_audio_buffer.committed', 'item_id': 'a'});
    for (final text in ['Да.', 'Точно така!']) {
      list.update({
        'type': 'response.output_audio_transcript.delta',
        'delta': 'partial',
      });
      list.update({
        'type': 'response.output_audio_transcript.done',
        'transcript': text,
      });
    }
    list.update({
      'type': 'conversation.item.input_audio_transcription.completed',
      'item_id': 'a',
      'transcript': 'нова книга',
    });
    expect(list.lines.map((l) => l.text), ['нова книга', 'Да.', 'Точно така!']);
  });

  test('Manual turns discard digital silence but keep quiet speech', () {
    final turn = ManualTurn()..add(Uint8List.fromList([0, 1]));
    expect(turn.problem, contains('short'));
    final quiet = ManualTurn()..add(Uint8List(Voice.rate));
    expect(quiet.problem, contains('silent'));
    // The Android emulator adds a low noise floor even with audio disabled.
    quiet.add(Uint8List.fromList([10, 0, 246, 255]));
    expect(quiet.problem, contains('silent'));
    quiet.add(Uint8List.fromList([30, 0]));
    expect(quiet.problem, isNull);
  });

  test('WAV has 24khz mono samples and preserves PCM bytes', () {
    final bytes = wave(Uint8List.fromList([7, 0, 9, 0]));
    final h = ByteData.sublistView(bytes);
    expect(h.getUint32(24, Endian.little), 24000);
    expect(h.getUint32(40, Endian.little), 4);
    expect(bytes.sublist(44), [7, 0, 9, 0]);
  });

  testWidgets('Compact phone and desktop can browse and filter lessons', (
    tester,
  ) async {
    final tutor = Tutor(const Access('', ''), http.Client());
    final items = [
      Chapter({
        'material_id': 'study/grammar-rules/01-noun-gender',
        'index': 1,
        'title': 'Gender of nouns',
        'status': 'review',
        'note': 'Try again',
      }),
      Chapter({
        'material_id': 'study/interview',
        'index': 1,
        'title': 'Rehearsal',
      }),
    ];
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 600));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [tutorProvider.overrideWithValue(tutor)],
        child: MaterialApp(home: Library(items)),
      ),
    );
    expect(find.text('Resume voice lesson'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(const Size(920, 760));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'interview');
    await tester.pumpAndSettle();
    expect(find.text('Rehearsal'), findsOneWidget);
    expect(find.text('Gender of nouns'), findsOneWidget);
    tutor.client.close();
  });
}
