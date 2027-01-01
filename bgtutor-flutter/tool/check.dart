// Live smoke check. No real microphone, progress writes or printed transcripts.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'package:bg_tutor/tutor.dart';
import 'package:bg_tutor/voice.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> args) async {
  final access = await Access.vault();
  final tutor = Tutor(access, http.Client());
  try {
    final chapters = await tutor.chapters();
    final lesson = await tutor.lesson(chapters.first);
    stdout.writeln(
      'f3s v${tutor.version}, ${chapters.length} sections, ${tutor.tools.length} tools, ${lesson.length} characters, ${chapters.first.title}',
    );
    if (args.isNotEmpty) {
      await exercise(tutor, lesson, File(args.single).readAsBytesSync());
    }
  } finally {
    tutor.client.close();
  }
}

Future<void> exercise(Tutor tutor, String lesson, Uint8List pcm) async {
  final done = Completer<void>();
  late Voice voice;
  var heard = false, captioned = false, replied = false;
  var bytes = 0;
  voice = Voice(
    (event) {
      if (done.isCompleted) return;
      switch (event['type']) {
        case 'session.updated':
          stdout.writeln('Realtime ready');
          voice.audio(pcm);
          voice.commit();
        case 'tool.finished':
          stdout.writeln('Tool ${event["name"]}: ${event["success"]}');
        case 'error':
          final e = event['error'];
          stdout.writeln([e['code'], e['param']]);
          done.completeError(StateError('Realtime request rejected'));
        case 'conversation.item.input_audio_transcription.completed':
          heard = (event['transcript'] as String).trim().isNotEmpty;
          stdout.writeln(
            RegExp('[а-яА-Я]').hasMatch(event['transcript'])
                ? 'Cyrillic'
                : 'Not Cyrillic',
          );
          stdout.writeln('Recognized synthetic speech: $heard');
        case 'response.output_audio_transcript.done':
          captioned = (event['transcript'] as String).trim().isNotEmpty;
        case 'response.output_audio.delta':
          bytes += base64Decode(event['delta']).length;
        case 'response.done':
          stdout.writeln(
            'Tutor: ${event["response"]["status"]}, caption $captioned, $bytes PCM bytes',
          );
          replied = true;
        case 'disconnected':
          done.completeError(StateError('Disconnected'));
      }
      if (heard && replied && captioned && bytes > 0) done.complete();
    },
    tutor,
    (_, _) async => false,
  );
  try {
    await voice.connect(lesson);
    await done.future.timeout(const Duration(seconds: 35));
  } finally {
    voice.close();
  }
}
