import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:bg_tutor/lesson_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

void main() {
  test('only the recorder owns Android focus during hands-free replies', () {
    expect(playbackContext(true).android.audioFocus, AndroidAudioFocus.none);
    expect(playbackContext(false).android.audioFocus, AndroidAudioFocus.gain);
    expect(
      recordingConfig(true).audioInterruption,
      AudioInterruptionMode.pauseResume,
    );
    expect(recordingConfig(true).audioRouteChange, AudioRouteChangeMode.follow);
    expect(
      recordingConfig(false).audioInterruption,
      AudioInterruptionMode.pause,
    );
  });

  testWidgets(
    'silence is valid input, a stalled recorder reports failure once',
    (tester) async {
      final mic = StreamController<Uint8List>.broadcast();
      var losses = 0, frames = 0;
      final sub = monitorMicrophone(
        mic.stream,
        (_) => frames++,
        () => losses++,
      );
      for (var i = 0; i < 4; i++) {
        mic.add(Uint8List(960));
        await tester.pump(const Duration(seconds: 3));
      }
      expect(frames, 4);
      expect(losses, 0);
      await tester.pump(const Duration(seconds: 10));
      expect(losses, 1);
      unawaited(mic.close());
      unawaited(sub.cancel());
      await tester.pump();
      expect(losses, 1);
    },
  );

  test(
    'unexpected end and errors signal loss, deliberate cancellation does not',
    () async {
      for (final event in ['done', 'error', 'cancel']) {
        final mic = StreamController<Uint8List>.broadcast();
        var losses = 0;
        final sub = monitorMicrophone(mic.stream, (_) {}, () => losses++);
        if (event == 'cancel') await sub.cancel();
        if (event == 'error') mic.addError(StateError('input lost'));
        await mic.close();
        await Future<void>.delayed(Duration.zero);
        expect(losses, event == 'cancel' ? 0 : 1);
      }
    },
  );
}
