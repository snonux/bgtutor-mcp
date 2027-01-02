// Billable end-to-end voice check. No real microphone or learner writes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bg_tutor/tutor.dart';
import 'package:bg_tutor/voice.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> args) async {
  final tutor = Tutor(await Access.vault(), http.Client());
  late Voice voice;
  final done = Completer<void>();
  var turns = 0, bytes = 0;
  var caption = false, started = false, detected = false, switched = false;
  try {
    await tutor.chapters();
    final data = await tutor.tool('start_conversation', {
      'scenario': 'restaurant',
      'level': 'A2',
    });
    data.remove('vocabulary');
    data.remove('practice');
    final chapter = Chapter.talk(data);
    final pcm = await File(args.single).readAsBytes();
    voice = Voice(
      (event) {
        if (done.isCompleted) return;
        switch (event['type']) {
          case 'session.updated':
            if (!started) {
              started = true;
              voice.begin(chapter);
            }
          case 'response.output_audio.delta':
            bytes += base64Decode(event['delta']).length;
          case 'response.output_audio_transcript.done':
            caption = RegExp('[А-Яа-я]').hasMatch(event['transcript']);
          case 'scene.changed':
            switched = event['data']['scene']['id'] == 'taxi';
          case 'input_audio_buffer.speech_started':
            detected = true;
          case 'input_audio_buffer.committed':
            voice.detection(false);
            voice.commit(detected: true);
          case 'error':
            done.completeError(
              StateError('Realtime error ${event["error"]["code"]}'),
            );
          case 'disconnected':
            done.completeError(StateError('Disconnected'));
          case 'response.done':
            if (!caption ||
                bytes == 0 ||
                event['response']['status'] != 'completed') {
              done.completeError(
                StateError('Missing Bulgarian audio or captions'),
              );
              return;
            }
            stdout.writeln('PASS Bulgarian turn ${++turns}, $bytes bytes');
            bytes = 0;
            caption = false;
            if (turns == 1) {
              voice.detection(true);
              voice.audio(pcm);
              voice.audio(Uint8List(Voice.rate * 3));
            } else if (turns == 2) {
              voice.text(
                'Смени ситуацията. Започни нова ролева игра с такси, използвай start_conversation със scenario taxi.',
              );
            } else if (switched && detected) {
              done.complete();
            } else {
              done.completeError(
                StateError('Missing speech detection or scenario change'),
              );
            }
        }
      },
      tutor,
      (_, _) async => false,
      chapter: chapter,
    );
    try {
      await voice.connect(await tutor.lesson(chapter));
      await done.future.timeout(const Duration(seconds: 70));
      stdout.writeln('PASS server VAD and MCP scene switch');
    } finally {
      voice.close();
    }
  } finally {
    tutor.client.close();
  }
}
