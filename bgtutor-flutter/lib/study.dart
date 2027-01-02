import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';
import 'tutor.dart';
import 'usage.dart';

final study = StudyLog();
final talkStudy = StudyLog(conversation: true);

class StudyStats {
  StudyStats(this.now, this.seconds);
  final DateTime now;
  final Map<String, int> seconds;
  DateTime day(int ago) => DateTime(now.year, now.month, now.day - ago);
  int on(int ago) => seconds[date(day(ago))] ?? 0;
  int sum(int days) => List.generate(days, on).fold(0, (a, b) => a + b);
  int get week => sum(now.weekday);
  int get month => sum(now.day);
  int get activeDays => List.generate(now.day, on).where((n) => n > 0).length;
}

// A cumulative counter for this installation. The server merges with max,
// so a failed upload can be retried without replaying individual sessions.
class StudyLog extends ChangeNotifier {
  StudyLog({this.now = DateTime.now, this.conversation = false});
  final bool conversation;
  final DateTime Function() now;
  Tutor? _tutor;
  String? _device;
  SharedPreferences? _prefs;
  String get _key =>
      'bgTutor.${conversation ? 'conversation' : 'study'}.v1.${_tutor!.scope}';
  final _local = <String, int>{}, _others = <String, int>{};
  Json? _pending;
  Timer? _refresh, _clock;
  int _request = 0;
  String state = 'Connecting to f3s…';
  Json? get resume => conversation ? _pending : _tutor?.resume;
  StudyStats get stats => StudyStats(now(), {
    ..._others,
    for (final e in _local.entries) e.key: e.value + (_others[e.key] ?? 0),
  });

  Future<void> connect(Tutor tutor, String? device) async {
    disconnect();
    _device = device;
    _tutor = tutor;
    state = 'Connecting to f3s…';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_tutor != tutor) return;
      _prefs = prefs;
      final data = jsonDecode(prefs.getString(_key) ?? '{}');
      if (data['device'] == device && device != null) {
        _local.addAll(Map<String, int>.from(data['seconds']));
        _pending = data['resume'];
        if (!conversation) tutor.acceptCheckpoint(_pending);
      }
    } catch (_) {
      state = 'Local history unavailable';
    }
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) => save());
    unawaited(sync());
  }

  void disconnect() {
    _refresh?.cancel();
    _clock?.cancel();
    _request++;
    _chapter = null;
    _transcript = null;
    _pending = null;
    _tutor = null;
    _prefs = null;
    _others.clear();
    _local.clear();
    _fraction = Duration.zero;
  }

  void _persist() {
    if (_prefs == null || _device == null) return;
    final value = jsonEncode({
      'device': _device,
      'seconds': _local,
      'resume': ?_pending,
    });
    unawaited(_prefs!.setString(_key, value).catchError((_) => false));
  }

  Future<void> sync() async {
    final tutor = _tutor;
    if (tutor == null) return;
    final request = ++_request;
    final sent = Map.of(_local);
    try {
      if (_device == null) throw StateError('No installation ID');
      final result = await tutor.tool(
        conversation ? Tutor.talkSync : Tutor.syncTool,
        {'device': _device, 'seconds': sent, 'resume': ?_pending},
      );
      if (request != _request) return;
      final totals = Map<String, int>.from(result['seconds']);
      _others
        ..clear()
        ..addAll(
          totals.map(
            (key, value) => MapEntry(key, max(0, value - (sent[key] ?? 0))),
          ),
        );
      if (!conversation) tutor.acceptCheckpoint(result['resume']);
      _pending = null;
      _persist();
      state = 'Synced with f3s';
    } catch (_) {
      if (request != _request) return;
      state = 'Sync unavailable · retrying every minute';
    }
    notifyListeners();
  }

  Chapter? _chapter;
  Transcript? _transcript;
  int _previousTurns = 0;
  Json? _lastCheckpoint;
  Phase _phase = Phase.connecting;
  bool _active = false, _hidden = false, _hands = false;
  late DateTime _last, _idle;
  Duration _fraction = Duration.zero;

  void begin(Chapter chapter, Transcript transcript) {
    _lastCheckpoint = null;
    _chapter = chapter;
    _transcript = transcript;
    _previousTurns = _tutor?.matches(chapter) == true ? resume!['turns'] : 0;
    _phase = Phase.connecting;
    _active = _hidden = _hands = false;
    _last = _idle = now();
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      _tick();
      if (timer.tick % 15 == 0) _persist();
      notifyListeners();
    });
  }

  void observe(Phase phase, {required bool handsFree, required bool detected}) {
    if (_chapter == null) return;
    final active =
        phase == Phase.speaking ||
        (phase == Phase.listening && (!handsFree || detected));
    if (_phase == phase && _active == active && _hands == handsFree) return;
    _tick();
    final answered = phase == Phase.thinking && _phase != Phase.connecting;
    final heard = _phase == Phase.speaking;
    _phase = phase;
    _active = active;
    _hands = handsFree;
    if (heard || active) _idle = now().add(const Duration(minutes: 1));
    if (phase == Phase.ended) {
      finish();
    } else if (heard || answered) {
      save();
    }
  }

  void typing() {
    _tick();
    _idle = now().add(const Duration(minutes: 1));
  }

  void background(bool hidden) {
    if (_hidden == hidden) return;
    _tick();
    _hidden = hidden;
    if (hidden) save();
  }

  void _tick() {
    if (_chapter == null) return;
    var start = _last;
    _last = now();
    if (_hidden && !_hands) return;
    if (!_active && _phase != Phase.ready && _phase != Phase.listening) return;
    final end = !_active && _idle.isBefore(_last) ? _idle : _last;
    // Do not count laptop suspend or large wall-clock adjustments.
    if (_last.difference(start).inSeconds > 90) return;
    while (start.isBefore(end)) {
      final midnight = DateTime(start.year, start.month, start.day + 1);
      final until = midnight.isBefore(end) ? midnight : end;
      final elapsed = until.difference(start) + _fraction;
      _fraction = elapsed - Duration(seconds: elapsed.inSeconds);
      if (elapsed.inSeconds > 0) {
        final key = date(start);
        _local[key] = min(90000, (_local[key] ?? 0) + elapsed.inSeconds);
      }
      start = until;
    }
  }

  // Read only already revealed tutor captions. Count submitted learner
  // turns without copying any learner text, tool arguments or audio.
  void _checkpoint() {
    final chapter = _chapter!;
    final talk = chapter.everyday;
    if (conversation != (talk != null) || talk?.finished == true) return;
    final lines = _transcript!.lines
        .skip(talk?.startLine ?? 0)
        .where((line) => !line.tool);
    final prompt = lines
        .where((line) => line.tutor && line.visible.isNotEmpty)
        .lastOrNull
        ?.visible;
    final turns = lines.where((line) => !line.tutor).length;
    if (prompt == null && turns == 0) return;
    final status = lines.last.tutor
        ? (_phase == Phase.speaking ? 'in_progress' : 'awaiting_answer')
        : 'answered';
    final runes = (prompt ?? '').runes.toList();
    final checkpoint = <String, dynamic>{
      'material_id': talk?.material ?? chapter.id,
      if (talk != null) 'talk': talk.talk,
      'index': chapter.index,
      'status': status,
      'turns': (talk?.turns ?? _previousTurns) + turns,
      'prompt': String.fromCharCodes(runes.skip(max(0, runes.length - 360))),
    };
    // An idle screen must never replace a newer lesson on another device.
    if (mapEquals(checkpoint, _lastCheckpoint)) return;
    _lastCheckpoint = checkpoint;
    _pending = {...checkpoint, 'updated_ms': now().millisecondsSinceEpoch};
    if (!conversation) _tutor?.acceptCheckpoint(_pending);
  }

  void save() {
    _tick();
    if (_chapter != null) _checkpoint();
    final cutoff = date(now().subtract(const Duration(days: 365)));
    _local.removeWhere((key, _) => key.compareTo(cutoff) < 0);
    _persist();
    unawaited(sync());
  }

  void finish() {
    if (_chapter == null) return;
    _clock?.cancel();
    save();
    _chapter = null;
    _transcript = null;
  }
}
