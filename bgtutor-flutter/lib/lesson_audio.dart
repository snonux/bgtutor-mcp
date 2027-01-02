import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:record/record.dart';

import 'voice.dart';

// The recorder holds Android audio focus throughout a hands-free session.
// A second GAIN from the player permanently revokes the recorder's focus.
// Always reset the player context for the next manual turn.
AudioContext playbackContext(bool handsFree) => AudioContext(
  android: AudioContextAndroid(
    contentType: AndroidContentType.speech,
    audioFocus: handsFree ? AndroidAudioFocus.none : AndroidAudioFocus.gain,
  ),
);

RecordConfig recordingConfig(bool handsFree) => RecordConfig(
  encoder: AudioEncoder.pcm16bits,
  sampleRate: Voice.rate,
  numChannels: 1,
  audioInterruption: handsFree
      ? AudioInterruptionMode.pauseResume
      : AudioInterruptionMode.pause,
  audioRouteChange: handsFree
      ? AudioRouteChangeMode.follow
      : AudioRouteChangeMode.pause,
  androidConfig: const AndroidRecordConfig(
    audioSource: AndroidAudioSource.voiceCommunication,
  ),
  echoCancel: true,
  noiseSuppress: true,
);

// A quiet mic still delivers PCM. If the OS pauses capture permanently or
// the device disappears, leave listening mode instead of waiting for VAD.
StreamSubscription<Uint8List> monitorMicrophone(
  Stream<Uint8List> input,
  void Function(Uint8List) onChunk,
  void Function() onLost,
) => input
    .where((bytes) => bytes.isNotEmpty)
    .timeout(const Duration(seconds: 8), onTimeout: (sink) => sink.close())
    .listen(
      onChunk,
      onError: (_) => onLost(),
      onDone: onLost,
      cancelOnError: true,
    );
