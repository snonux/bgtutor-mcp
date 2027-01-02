import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'usage.dart';
import 'echo.dart';
import 'lesson_audio.dart';
import 'speech.dart';

import 'package:record/record.dart';

import 'captions.dart';
import 'tutor.dart';
import 'voice.dart';

export 'captions.dart' show Line;

enum Phase {
  connecting,
  thinking,
  speaking,
  ready,
  listening,
  switching,
  ended,
}

/// Input captions can arrive after the next tutor reply has already started.
/// Reserve a row on commit and route transcription updates by server item ID.
class Transcript {
  final lines = <Line>[];
  final _pending = Queue<Line>();
  final _inputs = <String, Line>{};
  Line? _reply;
  CaptionTrack _track = CaptionTrack();

  CaptionTrack takeTrack(Uint8List pcm) {
    final track = _track;
    _track = CaptionTrack();
    track.prepare(pcm);
    return track;
  }

  void revealPending() => _track.revealAll();

  void typed(String text) => lines.add(Line(false, text));
  void spoken() {
    final line = Line(false, '');
    lines.add(line);
    _pending.add(line);
  }

  bool update(Json e, {int audioBytes = 0}) {
    final id = e['item_id'];
    switch (e['type']) {
      case 'input_audio_buffer.committed':
        if (_pending.isNotEmpty) _inputs[id] = _pending.removeFirst();
        return false;
      case 'conversation.item.input_audio_transcription.delta':
        final line = _inputs[id];
        if (line != null) line.text += e['delta'] as String;
      case 'conversation.item.input_audio_transcription.completed':
      case 'conversation.item.input_audio_transcription.failed':
        final text = (e['transcript'] as String?)?.trim() ?? '';
        _inputs.remove(id)?.text = text.isEmpty
            ? 'No clear speech detected.'
            : text;
      case 'response.output_audio_transcript.delta':
      case 'response.output_audio_transcript.done':
        if (_reply == null) lines.add(_reply = Line(true, ''));
        _track.append(
          _reply!,
          audioBytes,
          e['delta'] ?? '',
          e['transcript'],
          itemId: id,
        );
        if (e['type'] == 'response.output_audio_transcript.done') _reply = null;
        return false;
      case 'response.output_audio.done':
        _track.audioDone(audioBytes);
        return false;
      case 'response.done':
        _reply = null;
        return false;
      default:
        return false;
    }
    return true;
  }
}

/// Track only the bytes forwarded to Realtime, without retaining recordings.
class ManualTurn {
  int _bytes = 0;
  bool _signal = false;
  void add(Uint8List pcm) {
    _bytes += pcm.length;
    // Some devices emit tiny signed samples even with the microphone muted.
    // 16 PCM units is about -66 dBFS, far below the playback echo gate.
    if (_signal) return;
    final samples = ByteData.sublistView(pcm);
    for (var i = 0; i + 1 < pcm.length; i += 2) {
      if (samples.getInt16(i, Endian.little).abs() > 16) {
        _signal = true;
        break;
      }
    }
  }

  String? get problem {
    if (_bytes < Voice.rate ~/ 2) return 'Recording too short. Try again.';
    if (!_signal) return 'Recording was silent. Check your microphone.';
    return null;
  }
}

class Session extends ChangeNotifier {
  final transcript = Transcript();
  final _speaker = AudioPlayer();
  final _mic = AudioRecorder();
  final _pcm = BytesBuilder(copy: false);
  late Voice _voice;
  Speech get speech => _voice.speech;
  late final Chapter _chapter;
  String language = 'bg';

  void toggleLanguage() {
    if (phase != Phase.ready) return;
    language = language == 'bg' ? 'en' : 'bg';
    _voice.language(language);
    notifyListeners();
  }

  static const _service = MethodChannel('bg_tutor/lesson');
  bool handsFree = false, speechDetected = false;
  bool _background = false;

  void background(bool hidden) {
    _background = hidden;
    if (!hidden || handsFree) return;
    if (phase == Phase.listening) unawaited(finish(cancel: true));
    if (phase == Phase.speaking) unawaited(silence());
  }

  bool allowInterruptions = true;
  PlaybackFilter? _filter;
  final _tail = Stopwatch();
  bool _replaying = false;

  Future<void> startHandsFree() async {
    if (phase != Phase.ready || _background) return;
    _phase(Phase.switching);
    try {
      if (!await _mic.hasPermission()) {
        _phase(Phase.ready, 'Allow microphone access for hands-free practice.');
        return;
      }
      if (phase == Phase.ended) return;
      if (Platform.isAndroid) {
        final ok = await _service.invokeMethod<bool>('start');
        if (ok != true) {
          _phase(
            Phase.ready,
            'Allow notifications so you can stop hands-free practice from the lock screen.',
          );
          return;
        }
        if (phase == Phase.ended) {
          await _service.invokeMethod<void>('stop');
          return;
        }
        _service.setMethodCallHandler((call) async {
          if (call.method == 'stop') await stopHandsFree();
        });
      }
      handsFree = true;
      await _openMic(automatic: true);
    } catch (_) {
      _phase(Phase.ready, 'Hands-free mode unavailable. Try manual recording.');
    }
  }

  void _disable() {
    if (!handsFree) return;
    handsFree = false;
    speechDetected = false;
    if (Platform.isAndroid) {
      _service.setMethodCallHandler(null);
      unawaited(_service.invokeMethod<void>('stop'));
    }
  }

  void _microphoneLost() {
    if (!handsFree || _disposed) return;
    unawaited(
      stopHandsFree(
        warning: 'Microphone interrupted. Check your audio device and restart hands-free.',
      ),
    );
  }

  Future<void> stopHandsFree({String? warning}) async {
    if (!handsFree) return;
    _disable();
    level = 0;
    _voice.detection(false);
    _voice.discard();
    final listening = phase == Phase.listening;
    if (listening) _phase(Phase.switching);
    try {
      await _closeMic();
    } catch (_) {
      warning = 'Could not close the microphone. Check your audio device.';
    }
    if (phase == Phase.ended) return;
    if (listening) {
      _phase(Phase.ready, warning);
    } else {
      if (phase == Phase.speaking && _background) await silence();
      if (warning != null) error = warning;
      if (!_disposed) notifyListeners();
    }
  }

  String? activeTool;

  StreamSubscription<Uint8List>? _input;
  StreamSubscription<void>? _completed;
  StreamSubscription<Duration>? _position;
  CaptionTrack? _captions;
  Timer? _timer;
  Duration _elapsed = Duration.zero;
  Phase phase = Phase.connecting;
  String? error;
  ManualTurn _turn = ManualTurn();
  double level = 0;
  Uint8List? _last;
  bool get canReplay => _last != null && phase == Phase.ready;
  Directory? _cache;
  bool _disposed = false;

  Future<void> start(
    Tutor tutor,
    Chapter chapter,
    Future<bool> Function(String, Json) approve, {
    required Speech speech,
    bool practice = false,
    Future<void> Function()? beforeFinish,
  }) async {
    _chapter = chapter;
    _voice = Voice(
      _event,
      tutor,
      (name, args) async {
        _timer?.cancel();
        return approve(name, args);
      },
      chapter: chapter,
      beforeFinish: beforeFinish,
      speech: speech,
      practice: practice,
      onUsage: (data) => usage.record(data, model: speech.model),
    );
    // Frame callbacks pause on a locked phone. Keep a playback clock for
    // voice interruption even while the screen is off.
    _speaker.positionUpdater = TimerPositionUpdater(
      getPosition: _speaker.getCurrentPosition,
      interval: const Duration(milliseconds: 30),
    );
    _position = _speaker.onPositionChanged.listen((position) {
      if (phase != Phase.speaking) return;
      _elapsed = position;
      if (_captions?.advance(position) == true) {
        notifyListeners();
      }
    });
    _completed = _speaker.onPlayerComplete.listen((_) {
      if (phase == Phase.speaking) _phase(Phase.ready);
    });
    _deadline();
    try {
      if (practice) {
        await _voice.connect('');
        return;
      }
      final lesson = await tutor.lesson(chapter);
      if (phase != Phase.ended) {
        transcript.lines.add(
          Line(
            false,
            chapter.activity
                ? 'MCP · ${tutor.tools.length} tools'
                : 'MCP · get_citizenship_lesson',
            tool: true,
          ),
        );
        notifyListeners();
        await _voice.connect(lesson);
      }
    } catch (_) {
      _end(
        practice
            ? 'Could not open the sample chat. Check API access and connection.'
            : 'Could not open the lesson. Check f3s, your OpenAI key and network.',
      );
    }
  }

  // Keep the old socket usable until the new voice and model are accepted.
  Future<void> changeVoice(Speech selected) async {
    if (phase != Phase.ready ||
        (selected.speaker == speech.speaker &&
            selected.model == speech.model)) {
      return;
    }
    _phase(Phase.switching);
    final ready = Completer<void>();
    late final Voice next;
    next = Voice(
      (e) {
        if (_voice == next) {
          _event(e);
        } else if (!ready.isCompleted) {
          if (e['type'] == 'session.updated') ready.complete();
          if (e['type'] == 'error' || e['type'] == 'disconnected') {
            ready.completeError(StateError('Voice unavailable'));
          }
        }
      },
      _voice.tutor,
      _voice.approve,
      chapter: _chapter,
      beforeFinish: _voice.beforeFinish,
      practice: _voice.practice,
      speech: selected,
      onUsage: (data) => usage.record(data, model: selected.model),
    );
    try {
      await next.connect(_voice.lesson).timeout(const Duration(seconds: 15));
      await ready.future.timeout(const Duration(seconds: 15));
      if (phase == Phase.ended) {
        next.close();
        return;
      }
      _resumeWith(next);
    } catch (_) {
      next.close();
      _phase(
        Phase.ready,
        'Could not change voice. The previous voice is still active.',
      );
    }
  }

  void _resumeWith(Voice next) {
    final recent = transcript.lines.reversed
        .where((line) => !line.tool && line.visible.isNotEmpty)
        .take(24)
        .toList()
        .reversed;
    next.restoreHistory([
      for (final line in recent)
        {'role': line.tutor ? 'assistant' : 'user', 'text': line.visible},
    ]);
    if (language != 'bg') next.language(language);
    _voice.close();
    _voice = next;
    _last = null;
    _phase(Phase.ready);
  }

  void _deadline() {
    _timer?.cancel();
    _timer = Timer(
      const Duration(seconds: 60),
      () => _end('No response. Reopen this lesson to retry.'),
    );
  }

  void _phase(Phase next, [String? message]) {
    if (phase == Phase.ended) return;
    _timer?.cancel();
    if (phase == Phase.speaking) {
      _tail
        ..reset()
        ..start();
    }
    if (phase == Phase.speaking || next == Phase.ready || next == Phase.ended) {
      _captions?.revealAll();
    }
    if (next == Phase.ended || message != null) {
      if (handsFree && next != Phase.ended) {
        _voice.detection(false);
        unawaited(_closeMic());
      }
      _disable();
    }
    if (next == Phase.ready && handsFree) {
      next = Phase.listening;
      speechDetected = false;
      _timer = Timer(const Duration(minutes: 5), stopHandsFree);
    }
    phase = next;
    error = message;
    if (next == Phase.thinking) _deadline();
    notifyListeners();
  }

  void _event(Json e) {
    if (phase == Phase.ended) return;
    final detected =
        handsFree &&
        phase == Phase.listening &&
        e['type'] == 'input_audio_buffer.committed';
    if (detected) transcript.spoken();
    if (transcript.update(e, audioBytes: _pcm.length)) notifyListeners();
    if (detected) {
      unawaited(finish(detected: true));
      return;
    }
    switch (e['type']) {
      case 'input_audio_buffer.speech_started':
        if (handsFree && phase == Phase.speaking) _interrupt();
        if (handsFree && phase == Phase.listening) {
          speechDetected = true;
          _timer?.cancel();
          _timer = Timer(const Duration(seconds: 45), finish);
          notifyListeners();
        }
      case 'session.updated':
        if (phase == Phase.connecting) {
          _phase(Phase.thinking);
          _voice.begin(_chapter);
        }
      case 'scene.changed':
        _chapter.everyday?.switchScene(e['data'], transcript.lines.length);
        notifyListeners();
      case 'tool.started':
        activeTool = e['name'];
        _deadline();
        notifyListeners();
      case 'tool.finished':
        activeTool = null;
        transcript.lines.add(
          Line(
            false,
            '${e["success"] ? "MCP" : "Skipped or failed"} · ${e["name"]}',
            tool: true,
          ),
        );
        _deadline();
        notifyListeners();
      case 'response.output_audio.delta':
        _pcm.add(base64Decode(e['delta']));
      case 'response.done':
        final reply = e['response'];
        if (reply['status'] == 'failed') {
          _end('OpenAI could not answer. Check credits and model access.');
          return;
        }
        _last = _pcm.takeBytes();
        _captions = transcript.takeTrack(_last!);
        unawaited(play(replay: false));
      case 'error':
        _end(
          'Realtime error (${e["error"]["code"] ?? "unknown"}). Check key, model access and credits.',
        );
      case 'disconnected':
        _end('Connection closed. Reopen the lesson to continue.');
    }
  }

  Future<void> play({bool replay = true}) async {
    if (_last == null || _last!.isEmpty) {
      _phase(Phase.ready, 'No audio returned.');
      return;
    }
    if (_background && !handsFree) {
      _phase(Phase.ready);
      return;
    }
    _elapsed = Duration.zero;
    _replaying = replay;
    _filter = PlaybackFilter(_last!);
    _tail.stop();
    _captions?.rewind();
    _phase(Phase.speaking);
    try {
      final bytes = wave(_last!);
      // The Linux BytesSource adapter caches files without removing them.
      // Keep just the most recent reply in a private temporary directory.
      if (Platform.isLinux) {
        final dir = _cache ??= Directory.systemTemp.createTempSync('bg-tutor-');
        final file = File('${dir.path}/reply.wav');
        await file.writeAsBytes(bytes);
        if (phase == Phase.speaking) {
          await _speaker.play(DeviceFileSource(file.path));
        }
      } else {
        await _speaker.play(
          BytesSource(bytes, mimeType: 'audio/wav'),
          ctx: playbackContext(handsFree),
        );
      }
    } catch (_) {
      _phase(
        Phase.ready,
        'Audio playback failed. The caption is still available.',
      );
    }
  }

  void _interrupt() {
    // Change state synchronously. A late playback completion must not
    // swallow the new turn or reveal the rest of the interrupted answer.
    if (!_replaying) {
      _captions?.interrupt(_elapsed, _voice.truncate);
      _captions = null;
      _last = null;
    }
    _phase(Phase.ready);
    unawaited(_speaker.stop());
  }

  Future<void> silence() async {
    if (handsFree) {
      _interrupt();
      return;
    }
    await _speaker.stop();
    _phase(Phase.ready);
  }

  void requestFeedback() {
    if (phase != Phase.ready || _chapter.everyday == null) return;
    _phase(Phase.thinking);
    _voice.text(
      'Приключваме разговора. Използвай finish_conversation и ми дай кратка обратна връзка.',
    );
  }

  void send(String value) {
    final text = value.trim();
    if (phase != Phase.ready || text.isEmpty) return;
    transcript.typed(text);
    _phase(Phase.thinking);
    _voice.text(text);
  }

  bool holdingSpace = false;

  void releaseSpace(bool cancel) {
    if (!holdingSpace) return;
    holdingSpace = false;
    if (phase == Phase.listening) unawaited(finish(cancel: cancel));
  }

  Future<void> listen({bool held = false}) async {
    if (phase == Phase.speaking && !handsFree) _interrupt();
    if (phase != Phase.ready) return;
    holdingSpace = held;
    _phase(Phase.switching);
    try {
      if (!await _mic.hasPermission()) {
        _phase(
          Phase.ready,
          'Microphone access denied. Type or enable the microphone in settings.',
        );
        return;
      }
      if (phase != Phase.switching) return;
      if (held && !holdingSpace) {
        _phase(Phase.ready);
        return;
      }
      await _openMic(automatic: false, held: held);
    } catch (_) {
      _phase(
        Phase.ready,
        'Could not start your microphone. You can type instead.',
      );
    }
  }

  Future<void> _openMic({required bool automatic, bool held = false}) async {
    final stream = await _mic.startStream(recordingConfig(automatic));
    if (phase != Phase.switching ||
        automatic != handsFree ||
        (held && !holdingSpace) ||
        (_background && !handsFree)) {
      await _mic.cancel();
      _phase(Phase.ready);
      return;
    }
    _turn = ManualTurn();
    speechDetected = false;
    if (automatic) _voice.detection(true);
    _phase(automatic ? Phase.ready : Phase.listening);
    _input = automatic
        ? monitorMicrophone(stream, _chunk, _microphoneLost)
        : stream.listen(
            _chunk,
            onError: (_) => _end('Microphone disconnected.'),
          );
    if (!automatic) _timer = Timer(const Duration(seconds: 45), finish);
  }

  Future<void> _closeMic() async {
    final stream = _input;
    _input = null;
    if (stream == null) return;
    await stream.cancel();
    await _mic.stop();
  }

  // Suppress playback before it can create a VAD event or a conversation
  // item. Keep matching for the device's buffered audio after playback ends.
  Uint8List _filterMic(Uint8List bytes) {
    final filter = _filter;
    if (filter == null) return bytes;
    final speaking = phase == Phase.speaking;
    if (speaking || (_tail.isRunning && _tail.elapsedMilliseconds < 450)) {
      if (handsFree && !allowInterruptions) return Uint8List(0);
      return filter.process(bytes, _elapsed);
    }
    _filter = null;
    final remaining = filter.flush();
    if (remaining.isEmpty) return bytes;
    return (BytesBuilder()
          ..add(remaining)
          ..add(bytes))
        .takeBytes();
  }

  void _chunk(Uint8List bytes) {
    if (phase != Phase.listening && !(handsFree && phase == Phase.speaking)) {
      return;
    }
    final filtered = _filterMic(bytes);
    if (filtered.isEmpty) return;
    _voice.audio(filtered);
    if (phase == Phase.speaking) return;
    _turn.add(filtered);
    final samples = ByteData.sublistView(bytes);
    int peak = 0;
    for (int i = 0; i + 1 < bytes.length; i += 8) {
      final v = samples.getInt16(i, Endian.little).abs();
      if (v > peak) peak = v;
    }
    level = (peak / 12000).clamp(0, 1);
    notifyListeners();
  }

  Future<void> finish({bool cancel = false, bool detected = false}) async {
    if (phase != Phase.listening) return;
    holdingSpace = false;
    _phase(Phase.switching);
    try {
      // In hands-free mode the same stream spans listening and playback.
      // No audio is forwarded while waiting for the server or approving tools.
      if (detected) _voice.discard();
      if (!detected && !cancel && _filter != null) {
        final tail = _filter!.flush();
        if (tail.isNotEmpty) {
          _voice.audio(tail);
          _turn.add(tail);
        }
      }
      _filter = null;
      if (!handsFree) await _closeMic();
      if (phase == Phase.ended) return;
      final problem = detected || cancel ? null : _turn.problem;
      if (cancel || problem != null) {
        _voice.discard();
        _phase(Phase.ready, problem);
        return;
      }
      if (!detected) transcript.spoken();
      _phase(Phase.thinking);
      _voice.commit(detected: detected);
    } catch (_) {
      _end('Could not finish recording.');
    }
  }

  void _end(String message) {
    if (_disposed || phase == Phase.ended) return;
    transcript.revealPending();
    _phase(Phase.ended, message);
    _voice.close();
    _input?.cancel();
    _mic.cancel();
    _speaker.stop();
  }

  @override
  void dispose() {
    _disable();
    _disposed = true;
    phase = Phase.ended;
    _timer?.cancel();
    _voice.close();
    _input?.cancel();
    _mic.dispose();
    _completed?.cancel();
    _position?.cancel();
    _speaker.dispose().whenComplete(() async {
      final dir = _cache;
      if (dir != null && await dir.exists()) await dir.delete(recursive: true);
    });
    super.dispose();
  }
}
