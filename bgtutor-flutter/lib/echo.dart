import 'dart:math';
import 'dart:typed_data';

import 'voice.dart';

/// Compare input with the actual PCM being played, before server-side VAD.
/// Mic and speaker clocks have different buffering delays. Search the nearby
/// waveform, including audio just before a player position update.
class PlaybackFilter {
  PlaybackFilter(Uint8List pcm) : _reference = _samples(pcm) {
    _coarse = _downsample(_reference);
  }

  static const _stride = 4;
  static const _count = Voice.rate * 80 ~/ 1000;
  static const _size = _count * 2;
  final Int16List _reference;
  late final Int16List _coarse;
  final _buffer = Uint8List(_size);
  int _used = 0;
  int _micEnd = 0;
  Uint8List? _pending;
  bool _passing = false;

  /// Use whole frames even when the recorder splits a 16-bit sample.
  Uint8List process(Uint8List input, Duration position) {
    final out = BytesBuilder(copy: false);
    for (var offset = 0; offset < input.length;) {
      final take = min(_size - _used, input.length - offset);
      _buffer.setRange(_used, _used + take, input, offset);
      _used += take;
      offset += take;
      if (_used != _size) continue;
      _used = 0;
      final end =
          position.inMilliseconds * Voice.rate ~/ 1000 -
          (input.length - offset) ~/ 2;
      // Player updates can stall while the recorder keeps delivering frames.
      // Keep an independent sample clock, corrected by strong matches below.
      _micEnd += _count;
      _gate(_clean(_samples(_buffer), end), out);
    }
    return out.takeBytes();
  }

  // Hold a single candidate frame so a click or a brief echo at a boundary
  // can't trigger an interruption. Keep the onset of real overlapping speech.
  void _gate(Uint8List? frame, BytesBuilder out) {
    if (frame == null) {
      _pending = null;
      _passing = false;
      out.add(Uint8List(_size));
    } else if (_passing || _pending != null) {
      if (_pending != null) out.add(_pending!);
      _pending = null;
      _passing = true;
      out.add(frame);
    } else {
      _pending = frame;
    }
  }

  Uint8List flush() {
    final out = BytesBuilder();
    if (_pending != null) out.add(_pending!);
    out.add(Uint8List.sublistView(_buffer, 0, _used));
    _used = 0;
    _pending = null;
    return out.takeBytes();
  }

  Uint8List? _clean(Int16List mic, int end) {
    final energy = _power(mic, 0, _count);
    if (energy < _count * 95 * 95) return null;
    final coarse = _downsample(mic);
    final drift = (end - _micEnd).abs();
    int? guess;
    if (drift > Voice.rate ~/ 6) {
      // Prefer the last measured echo delay when the clocks disagree.
      guess = _align(coarse, _micEnd);
    }
    guess ??= _align(coarse, end);
    if (guess == null) return Uint8List.fromList(_buffer);

    // Refine to a single sample, then project the delayed speaker signal
    // out of the microphone. Gain and polarity can differ across devices.
    var start = 0, gain = 0.0, explained = 0.0;
    for (
      var i = max(0, guess - _stride);
      i <= min(guess + _stride, _reference.length - _count);
      i++
    ) {
      final power = _power(_reference, i, _count);
      if (power == 0) continue;
      final dot = _dot(mic, _reference, i);
      final match = dot * dot / power;
      if (match <= explained) continue;
      explained = match;
      start = i;
      gain = dot / power;
    }
    // Weak matches occur by chance between vowels. Preserve the learner's
    // voice unless the speaker explains at least a quarter of its energy.
    if (explained < energy * .25) return Uint8List.fromList(_buffer);
    if (explained > energy * .85) _micEnd = start + _count;
    final residual = energy - explained;
    if (residual < energy * .38 || residual < _count * 140 * 140) return null;
    final clean = Int16List(_count);
    for (var i = 0; i < _count; i++) {
      clean[i] = (mic[i] - gain * _reference[start + i]).round().clamp(
        -32768,
        32767,
      );
    }
    return clean.buffer.asUint8List();
  }

  // Normalized cross-correlation at 6 kHz keeps the search affordable on
  // phones. The reference is downsampled once per reply.
  int? _align(Int16List mic, int end) {
    final first = max(0, (end - Voice.rate * 9 ~/ 10) ~/ _stride);
    final last = min(
      _coarse.length - mic.length,
      (end + Voice.rate ~/ 5) ~/ _stride,
    );
    if (first > last) return null;
    var power = _power(_coarse, first, mic.length);
    var best = _power(mic, 0, mic.length) * .32 * .32;
    int? offset;
    for (var i = first; i <= last; i++) {
      if (i > first) {
        final add = _coarse[i + mic.length - 1], drop = _coarse[i - 1];
        power += add * add - drop * drop;
      }
      if (power < mic.length * 25 * 25) continue;
      final dot = _dot(mic, _coarse, i);
      final score = dot * dot / power;
      if (score > best) {
        best = score;
        offset = i * _stride;
      }
    }
    return offset;
  }

  static Int16List _samples(Uint8List pcm) =>
      Int16List.view(pcm.buffer, pcm.offsetInBytes, pcm.length ~/ 2);

  static Int16List _downsample(Int16List input) {
    final output = Int16List(input.length ~/ _stride);
    for (var i = 0; i < output.length; i++) {
      final j = i * _stride;
      output[i] =
          (input[j] + input[j + 1] + input[j + 2] + input[j + 3]) ~/ _stride;
    }
    return output;
  }

  static double _power(Int16List samples, int start, int length) {
    var total = 0;
    for (var i = start; i < start + length; i++) {
      total += samples[i] * samples[i];
    }
    return total.toDouble();
  }

  static double _dot(Int16List mic, Int16List ref, int offset) {
    var dot = 0;
    for (var j = 0; j < mic.length; j++) {
      dot += mic[j] * ref[offset + j];
    }
    return dot.toDouble();
  }
}
