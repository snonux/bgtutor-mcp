import 'dart:collection';
import 'dart:typed_data';

import 'package:collection/collection.dart' show lowerBound;

import 'voice.dart';

class Line {
  Line(this.tutor, this.text, {this.tool = false});
  final bool tool;
  final bool tutor;
  String text;
  int? _end;

  String get visible => _end == null ? text : text.substring(0, _end);
}

/// Text deltas can split a word. Keep the final spelling and reveal whole
/// words on the native player's clock, even when replaying a buffered turn.
class CaptionTrack {
  final _parts = <_Part>[];
  final _cues = <({int ms, Line line, int end})>[];
  int _next = 0;
  int _partStart = 0;

  void append(
    Line line,
    int bytes,
    String delta,
    String? finalText, {
    String? itemId,
  }) {
    if (_parts.isEmpty || _parts.last.line != line) {
      _parts.add(_Part(line, _partStart, itemId));
      line._end = 0;
    }
    final part = _parts.last;
    if (finalText != null) {
      // A corrected transcript invalidates offsets into the draft.
      if (finalText != line.text) part.anchors.clear();
      line.text = finalText;
    } else {
      if (bytes > part.start && line.text.isNotEmpty) {
        // A leading space belongs to the new word, not to its duration.
        final padding = delta.length - delta.trimLeft().length;
        part.anchors.putIfAbsent(bytes, () => line.text.length + padding);
      }
      line.text += delta;
    }
  }

  // Tool calls may separate several spoken parts in one playback buffer.
  void audioDone(int bytes) => _partStart = bytes;

  void prepare(Uint8List pcm) {
    for (var i = 0; i < _parts.length; i++) {
      final part = _parts[i];
      final end = i + 1 < _parts.length ? _parts[i + 1].start : pcm.length;
      final frames = _speechFrames(pcm, part.start, end);
      if (frames.isEmpty) continue;
      final timing = part.timing(frames);
      for (final word in RegExp(r'\S+').allMatches(part.line.text)) {
        final ms = timing.timeAt(word.start);
        _cues.add((ms: ms, line: part.line, end: word.end));
      }
    }
  }

  // The model has already generated the whole answer. Keep only the heard
  // portion of each item in its context, including replies spanning tool calls.
  void interrupt(Duration position, void Function(String, int) truncate) {
    advance(position);
    for (var i = 0; i < _parts.length; i++) {
      final part = _parts[i];
      final start = part.start * 1000 ~/ (Voice.rate * 2);
      if (i + 1 < _parts.length &&
          _parts[i + 1].start * 1000 ~/ (Voice.rate * 2) <=
              position.inMilliseconds) {
        part.line._end = null;
        continue;
      }
      final heard = part.line.visible;
      part.line.text = heard.isEmpty ? '' : '$heard…';
      part.line._end = null;
      if (part.itemId != null) {
        truncate(
          part.itemId!,
          position.inMilliseconds > start ? position.inMilliseconds - start : 0,
        );
      }
    }
  }

  void rewind() {
    _next = 0;
    for (final part in _parts) {
      part.line._end = 0;
    }
  }

  bool advance(Duration position) {
    final before = _next;
    while (_next < _cues.length && _cues[_next].ms <= position.inMilliseconds) {
      final cue = _cues[_next++];
      cue.line._end = cue.end;
    }
    return _next != before;
  }

  void revealAll() {
    _next = _cues.length;
    for (final part in _parts) {
      part.line._end = null;
    }
  }
}

class _Part {
  _Part(this.line, this.start, this.itemId);
  final String? itemId;
  final Line line;
  final int start;
  final anchors = <int, int>{};

  // Transcript chunks can lead or trail their audio by whole seconds.
  // Align sentence boundaries to real pauses first, then accept only chunk
  // timings close to the estimated point inside that phrase.
  _Timing timing(List<int> frames) {
    final breaks = _Timing(frames, line.text.length);
    final punctuation = RegExp(r'(?:[.!?…]+\s+|\n+)');
    var previous = 0;
    for (final match in punctuation.allMatches(line.text)) {
      if (match.end >= line.text.length) break;
      final expected = breaks.indexAt(match.end);
      final gap = breaks.pauseNear(expected, previous);
      if (gap != null) {
        breaks.points[match.end] = gap;
        previous = gap;
      }
    }
    final result = _Timing(frames, line.text.length);
    result.points.addAll(breaks.points);
    for (final entry in anchors.entries) {
      final frame = lowerBound(frames, entry.key);
      if (frame == 0 || frame == frames.length) continue;
      if (breaks.points.containsKey(entry.value)) continue;
      final distance = frame - breaks.indexAt(entry.value);
      // Frames are 10 ms. Bound lag more tightly than early delivery.
      if (distance < -22 || distance > 12) continue;
      if (frames[frame] - frames[frame - 1] > _bytesPerMs * 150) continue;
      result.addAnchor(entry.value, frame);
    }
    return result;
  }
}

const _bytesPerMs = Voice.rate * 2 ~/ 1000;

class _Timing {
  _Timing(this.frames, int length) {
    points[0] = 0;
    points[length] = frames.length;
  }
  final List<int> frames;
  final points = SplayTreeMap<int, int>();

  // Keep the cue order monotonic even if a chunk overlaps a sentence break.
  void addAnchor(int offset, int frame) {
    final left = points.lastKeyBefore(offset);
    final right = points.firstKeyAfter(offset);
    if (left == null || right == null) return;
    if (frame > points[left]! && frame < points[right]!) points[offset] = frame;
  }

  int? pauseNear(int expected, int previous) {
    int? best;
    var score = 0;
    for (var i = previous + 1; i < frames.length; i++) {
      final distance = (i - expected).abs();
      if (distance > 110 || distance * 4 > frames.length) continue;
      final gap = (frames[i] - frames[i - 1]) ~/ _bytesPerMs;
      if (gap < 250 || gap - distance * 4 <= score) continue;
      score = gap - distance * 4;
      best = i;
    }
    return best;
  }

  int indexAt(int offset) {
    final exact = points[offset];
    if (exact != null) return exact;
    final left = points.lastKeyBefore(offset)!;
    final right = points.firstKeyAfter(offset)!;
    final from = points[left]!, to = points[right]!;
    return from + (to - from) * (offset - left) ~/ (right - left);
  }

  int timeAt(int offset) => frames[indexAt(offset)] ~/ _bytesPerMs;
}

// Offsets are bytes of mono 16-bit PCM. Exclude quiet 10 ms frames and
// fall back to the full interval if the entire recording is very soft.
List<int> _speechFrames(Uint8List pcm, int start, int end) {
  const size = Voice.rate * 2 ~/ 100;
  final data = ByteData.sublistView(pcm);
  final frames = <int>[];
  for (int i = start; i < end; i += size) {
    var loud = 0;
    for (int j = i; j < i + size && j + 1 < end; j += 2) {
      // Ignore isolated clicks inside a pause.
      if (data.getInt16(j, Endian.little).abs() >= 300 && ++loud >= 5) {
        frames.add(i);
        break;
      }
    }
  }
  if (frames.isEmpty) {
    for (int i = start; i < end; i += size) {
      frames.add(i);
    }
  }
  return frames;
}
