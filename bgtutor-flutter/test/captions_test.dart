import 'dart:typed_data';

import 'package:bg_tutor/conversation.dart';
import 'package:bg_tutor/session.dart';
import 'package:bg_tutor/voice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const rate = Voice.rate * 2;
const delta = 'response.output_audio_transcript.delta';
const done = 'response.output_audio_transcript.done';

void main() {
  test('A delayed transcript batch cannot hold back most of a phrase', () {
    final transcript = Transcript();
    transcript.update({'type': delta, 'delta': 'едно'});
    transcript.update({
      'type': delta,
      'delta': ' две три четири',
    }, audioBytes: 3 * rate);
    final pcm = Uint8List(4 * rate)..fillRange(0, 4 * rate, 20);
    final track = transcript.takeTrack(pcm);
    track.advance(const Duration(milliseconds: 1250));
    expect(transcript.lines.single.visible, 'едно две');
    track.advance(const Duration(milliseconds: 2150));
    expect(transcript.lines.single.visible, 'едно две три');
  });

  test(
    'A batch inside a sentence pause does not reveal several words at once',
    () {
      final t = Transcript();
      t.update({'type': delta, 'delta': 'Здравейте!'});
      t.update({'type': delta, 'delta': '\n\n'}, audioBytes: 1200 * 48);
      t.update({'type': delta, 'delta': 'Как се'}, audioBytes: 1200 * 48);
      t.update({
        'type': delta,
        'delta': ' казвате и от коя страна сте?',
      }, audioBytes: 1600 * 48);
      final pcm = Uint8List(4450 * 48)
        ..fillRange(0, 650 * 48, 20)
        ..fillRange(2060 * 48, 4030 * 48, 20);
      final track = t.takeTrack(pcm);
      track.advance(const Duration(milliseconds: 2059));
      expect(t.lines.single.visible, 'Здравейте!');
      track.advance(const Duration(milliseconds: 2060));
      expect(t.lines.single.visible, 'Здравейте!\n\nКак');
      track.advance(const Duration(milliseconds: 2400));
      expect(t.lines.single.visible, 'Здравейте!\n\nКак се');
    },
  );

  test('Interruption truncates only unheard audio across tool rounds', () {
    final transcript = Transcript();
    for (final (i, id) in ['first', 'second', 'last'].indexed) {
      transcript.update({
        'type': done,
        'transcript': 'едно две три',
        'item_id': id,
      }, audioBytes: (i + 1) * rate);
      transcript.update({
        'type': 'response.output_audio.done',
      }, audioBytes: (i + 1) * rate);
    }
    final track = transcript.takeTrack(Uint8List(3 * rate));
    final truncations = <String, int>{};
    track.interrupt(
      const Duration(milliseconds: 1120),
      (id, ms) => truncations[id] = ms,
    );
    expect(truncations, {'second': 120, 'last': 0});
    expect(transcript.lines.map((l) => l.visible), [
      'едно две три',
      'едно…',
      '',
    ]);
  });

  testWidgets('Bubble hides buffered text and reveals only whole words', (
    tester,
  ) async {
    final transcript = Transcript();
    transcript.update({'type': delta, 'delta': 'Но'});
    transcript.update({'type': delta, 'delta': 'ва'});
    transcript.update({
      'type': delta,
      'delta': ' книга.',
    }, audioBytes: rate ~/ 4);
    transcript.update({
      'type': done,
      'transcript': 'Нова книга.',
    }, audioBytes: rate);
    final track = transcript.takeTrack(Uint8List(rate));
    final line = transcript.lines.single;
    Future<void> draw() =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: Bubble(line))));
    await draw();
    expect(find.text('Нова книга.'), findsNothing);
    expect(find.text('Transcribing…'), findsNothing);
    expect(track.advance(Duration.zero), isTrue);
    await draw();
    expect(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == 'Нова'),
      findsOneWidget,
    );
    expect(track.advance(const Duration(milliseconds: 249)), isFalse);
    expect(track.advance(const Duration(milliseconds: 250)), isTrue);
    await draw();
    expect(
      find.byWidgetPredicate(
        (w) => w is SelectableText && w.data == 'Нова книга.',
      ),
      findsOneWidget,
    );
    track.rewind();
    expect(line.visible, isEmpty);
    track.advance(Duration.zero);
    expect(line.visible, 'Нова');
    track.revealAll();
    expect(line.visible, 'Нова книга.');
  });

  test('Leading silence and pauses do not advance words', () {
    final transcript = Transcript()
      ..update({'type': done, 'transcript': 'нов стол'});
    final pcm = Uint8List(rate * 2);
    pcm.fillRange(rate ~/ 4, rate ~/ 2, 20);
    pcm.fillRange(rate, rate + rate ~/ 4, 20);
    final track = transcript.takeTrack(pcm);
    expect(track.advance(const Duration(milliseconds: 200)), isFalse);
    track.advance(const Duration(milliseconds: 250));
    expect(transcript.lines.single.visible, 'нов');
    expect(track.advance(const Duration(milliseconds: 999)), isFalse);
    track.advance(const Duration(seconds: 1));
    expect(transcript.lines.single.visible, 'нов стол');
  });

  test('Tool-separated audio parts, corrections and previous replies', () {
    final transcript = Transcript();
    transcript.update({'type': delta, 'delta': 'Ново'});
    transcript.update({'type': delta, 'delta': ' село'}, audioBytes: rate ~/ 2);
    transcript.update({'type': 'response.output_audio.done'}, audioBytes: rate);
    transcript.update({'type': done, 'transcript': 'Да!'}, audioBytes: rate);
    transcript.lines.add(Line(false, 'MCP', tool: true));
    transcript.update({
      'type': done,
      'transcript': 'Браво!',
    }, audioBytes: rate * 2);
    final track = transcript.takeTrack(Uint8List(rate * 2));
    track.advance(const Duration(milliseconds: 900));
    expect(transcript.lines.map((l) => l.visible), ['Да!', 'MCP', '']);
    track.advance(const Duration(seconds: 1));
    expect(transcript.lines.last.visible, 'Браво!');
    transcript.update({'type': done, 'transcript': 'Отлично!'});
    final next = transcript.takeTrack(Uint8List(0));
    next.revealAll();
    expect(transcript.lines.last.visible, 'Отлично!');
    next.rewind();
    expect(transcript.lines[2].visible, 'Браво!');
  });
}
