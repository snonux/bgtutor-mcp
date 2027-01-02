import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tutor.dart';
import 'speech.dart';

final usage = Usage();

String date(DateTime time) => time.toIso8601String().substring(0, 10);

/// Clamp the configured renewal day to the last day of short months.
({DateTime start, DateTime end}) cycle(DateTime now, int day) {
  DateTime boundary(int month) =>
      DateTime(now.year, month, min(day, DateTime(now.year, month + 1, 0).day));
  final month = now.isBefore(boundary(now.month)) ? now.month - 1 : now.month;
  return (start: boundary(month), end: boundary(month + 1));
}

// USD per million tokens for the Realtime 2.1 models. Reasoning tokens are
// already included in text output. Whisper bills by duration separately.
double estimate(Json data, {SpeechModel model = Speech.defaultModel}) {
  if (data['type'] == 'duration') return (data['seconds'] as num) * .017 / 60;
  final input = data['input_token_details'] as Json;
  final cached = input['cached_tokens_details'] as Json? ?? {};
  final output = data['output_token_details'] as Json;
  double cost(String kind, double rate, double hit, double out) {
    final count = (cached[kind] ?? 0) as int;
    return ((input[kind] ?? 0) as int) * rate +
        count * (hit - rate) +
        ((output[kind] ?? 0) as int) * out;
  }

  if (model == SpeechModel.full) {
    return (cost('text_tokens', 4, .40, 24) +
            cost('audio_tokens', 32, .40, 64)) /
        1000000;
  }
  return (cost('text_tokens', .60, .06, 2.40) +
          cost('audio_tokens', 10, .30, 20)) /
      1000000;
}

/// Persist only daily aggregates. Changing the renewal day can regroup the
/// current period without keeping credentials or a conversation history.
class Usage extends ChangeNotifier {
  static const _key = 'bgTutor.usage.v1';
  final _days = <String, dynamic>{};
  Json _others = {};
  String? _device;
  String? get installation => _device;
  Tutor? _tutor;
  Timer? _timer;
  int _revision = 0;
  bool syncFailed = false;
  DateTime? lastSync;
  SharedPreferences? _prefs;
  int renewal = 1;
  double? budget;
  bool saved = true;
  String since = date(DateTime.now());

  Future<void> load() async {
    try {
      final prefs = _prefs = await SharedPreferences.getInstance();
      const idKey = 'bgTutor.installation.v1';
      _device = prefs.getString(idKey);
      if (_device == null) {
        final random = Random.secure();
        final id = List.generate(
          32,
          (_) => random.nextInt(16).toRadixString(16),
        ).join();
        // Never upload a snapshot unless its identity survives a restart.
        if (await prefs.setString(idKey, id)) _device = id;
      }
      final raw = prefs.getString(_key);
      if (raw == null) return;
      final data = jsonDecode(raw) as Json;
      renewal = data['renewal'];
      budget = (data['budget'] as num?)?.toDouble();
      since = data['since'];
      _days.addAll(data['days']);
    } catch (_) {
      saved = false;
    }
  }

  void connect(Tutor tutor) {
    disconnect();
    _tutor = tutor;
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => sync());
    unawaited(sync());
  }

  void disconnect() {
    _revision++;
    _timer?.cancel();
    _tutor = null;
    _others = {};
    lastSync = null;
    syncFailed = false;
  }

  Future<void> sync() async {
    final tutor = _tutor;
    final device = _device;
    if (tutor == null) return;
    final revision = ++_revision;
    try {
      if (device == null) throw StateError('No persistent installation ID');
      final others = await tutor.syncUsage(device, _days);
      if (revision != _revision) return;
      for (final entry in others.entries) {
        final day = entry.value;
        if (DateTime.tryParse(entry.key) == null ||
            day is! Json ||
            day['usd'] is! num ||
            day['tokens'] is! int ||
            day['partial'] is! bool) {
          throw const FormatException();
        }
      }
      _others = others;
      lastSync = DateTime.now();
      syncFailed = false;
    } catch (_) {
      if (revision != _revision) return;
      syncFailed = true;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }

  ({double usd, int tokens, bool partial}) total(DateTime now) {
    final period = cycle(now, renewal);
    var usd = 0.0, tokens = 0;
    var partial = false;
    for (final entry in _days.entries.followedBy(_others.entries)) {
      final day = DateTime.parse(entry.key);
      if (day.isBefore(period.start) || !day.isBefore(period.end)) continue;
      usd += (entry.value['usd'] as num).toDouble();
      tokens += entry.value['tokens'] as int;
      partial |= entry.value['partial'] == true;
    }
    return (usd: usd, tokens: tokens, partial: partial);
  }

  void record(
    Json? data, {
    DateTime? at,
    SpeechModel model = Speech.defaultModel,
  }) {
    final now = at ?? DateTime.now();
    final today = _days.putIfAbsent(
      date(now),
      () => <String, dynamic>{'usd': 0.0, 'tokens': 0, 'partial': false},
    );
    try {
      if (data == null) throw const FormatException();
      today['usd'] += estimate(data, model: model);
      today['tokens'] += data['total_tokens'] ?? 0;
    } catch (_) {
      // A billing schema change must never break the voice session.
      today['partial'] = true;
    }
    _days.removeWhere(
      (k, _) =>
          DateTime.parse(k).isBefore(now.subtract(const Duration(days: 35))),
    );
    unawaited(_save().then((_) => sync()));
  }

  void configure(double? amount, int day) {
    budget = amount;
    renewal = day;
    _save();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      final ok = await _prefs?.setString(
        _key,
        jsonEncode({
          'days': _days,
          'renewal': renewal,
          'budget': budget,
          'since': since,
        }),
      );
      if (ok == false) throw StateError('Storage unavailable');
    } catch (_) {
      saved = false;
      notifyListeners();
    }
  }
}
