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
      for (final word in RegExp(r'\S+').allMatches(part.line.text)) {
        final ms = part.timeAt(word.start, frames);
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

  // Realtime supplies chunk boundaries, not word timestamps. Interpolate
  // between them in voiced time so a long pause doesn't reveal more words.
  int timeAt(int offset, List<int> frames) {
    var left = 0, right = line.text.length;
    var from = 0, to = frames.length;
    for (final anchor in anchors.entries) {
      final frame = lowerBound(frames, anchor.key);
      if (frame == 0 || frame == frames.length) continue;
      if (anchor.value > offset) {
        right = anchor.value;
        to = frame;
        break;
      }
      left = anchor.value;
      from = frame;
    }
    final index = from + (to - from) * (offset - left) ~/ (right - left);
    return frames[index] * 1000 ~/ (Voice.rate * 2);
  }
}

// Offsets are bytes of mono 16-bit PCM. Exclude quiet 10 ms frames and
// fall back to the full interval if the entire recording is very soft.
List<int> _speechFrames(Uint8List pcm, int start, int end) {
  const size = Voice.rate * 2 ~/ 100;
  final data = ByteData.sublistView(pcm);
  final frames = <int>[];
  for (int i = start; i < end; i += size) {
    for (int j = i; j < i + size && j + 1 < end; j += 2) {
      if (data.getInt16(j, Endian.little).abs() >= 300) {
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
