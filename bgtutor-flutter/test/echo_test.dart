import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bg_tutor/echo.dart';
import 'package:bg_tutor/voice.dart';
import 'package:flutter_test/flutter_test.dart';

Int16List sample(String speaker) {
  final wav = File('assets/voices/$speaker-bg.wav').readAsBytesSync();
  return Int16List.view(wav.buffer, 44);
}

double power(Int16List audio) =>
    audio.fold<double>(0, (sum, x) => sum + x * x) / audio.length;

Int16List feed(Int16List reference, Int16List mic, {bool stalled = false}) {
  final filter = PlaybackFilter(
    Uint8List.view(
      reference.buffer,
      reference.offsetInBytes,
      reference.lengthInBytes,
    ),
  );
  final bytes = Uint8List.sublistView(mic);
  final result = BytesBuilder();
  // Uneven recorder writes, unrelated to playback update boundaries.
  for (int i = 0; i < bytes.length; i += 2851) {
    final end = min(i + 2851, bytes.length);
    final ms = end * 1000 ~/ (Voice.rate * 2);
    result.add(
      filter.process(
        Uint8List.sublistView(bytes, i, end),
        Duration(milliseconds: stalled ? 0 : ms ~/ 60 * 60),
      ),
    );
  }
  result.add(filter.flush());
  return Int16List.sublistView(result.takeBytes());
}

void main() {
  test('Delayed speaker echo with reversed polarity and room reflections is suppressed', () {
    final reference = sample('marin');
    final mic = Int16List(reference.length + 9600);
    for (int i = 0; i < reference.length; i++) {
      mic[i + 2723] -= reference[i] ~/ 2;
      mic[i + 3159] += reference[i] ~/ 8;
      mic[i + 3513] += reference[i] ~/ 13;
    }
    final result = feed(reference, mic);
    expect(power(result), lessThan(power(mic) * .01));
  });

  test('Real speech during playback survives the echo filter', () {
    final reference = sample('cedar');
    final learner = sample('ash');
    final mic = Int16List(learner.length);
    for (int i = 0; i < mic.length; i++) {
      mic[i] = learner[i] ~/ 2;
      if (i >= 1700 && i - 1700 < reference.length) {
        mic[i] += reference[i - 1700] ~/ 5;
      }
    }
    final filtered = feed(reference, mic);
    expect(power(filtered), greaterThan(power(learner) * .12));
    expect(power(feed(reference, learner)), greaterThan(power(learner) * .75));
    expect(
      power(feed(reference, mic, stalled: true)),
      greaterThan(power(learner) * .12),
    );
  });

  test('A delayed player clock cannot let the speaker interrupt itself', () {
    final reference = sample('marin');
    final mic = Int16List(reference.length + 4800);
    mic.setAll(2400, reference);
    final result = feed(reference, mic, stalled: true);
    expect(power(result), lessThan(power(mic) * .01));
  });

  test('Silence stays silent and no VAD audio is synthesized', () {
    final mic = Int16List(Voice.rate);
    expect(power(feed(sample('cedar'), mic)), 0);
  });
}
