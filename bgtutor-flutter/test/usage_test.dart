import 'dart:convert';

import 'package:bg_tutor/tutor.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:bg_tutor/speech.dart';
import 'package:bg_tutor/usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'Existing local totals sync once per device and survive offline refresh',
    () async {
      final now = DateTime.now();
      final day = date(now);
      SharedPreferences.setMockInitialValues({
        'bgTutor.usage.v1': jsonEncode({
          'days': {
            day: {'tokens': 80, 'usd': .35, 'partial': false},
          },
          'since': day,
          'budget': 5,
          'renewal': 1,
        }),
      });
      final ids = <String>{};
      var online = true;
      final client = MockClient((req) async {
        expect(req.url.path, '/usage');
        expect(req.headers['Authorization'], 'Bearer f3s-token');
        expect(req.followRedirects, false);
        expect(req.body, isNot(contains('openai-key')));
        final snapshot = jsonDecode(req.body);
        ids.add(snapshot['device']);
        expect(snapshot['days'][day]['tokens'], 80);
        expect(snapshot.keys, unorderedEquals(['device', 'days']));
        if (!online) return http.Response('', 503);
        return http.Response(
          jsonEncode({
            'others': {
              day: {'usd': 1, 'tokens': 20, 'partial': true},
            },
          }),
          200,
        );
      });
      addTearDown(client.close);
      for (var i = 0; i < 2; i++) {
        final meter = Usage();
        addTearDown(meter.dispose);
        await meter.load();
        expect(meter.total(now).tokens, 80);
        online = true;
        meter.connect(Tutor(const Access('f3s-token', 'openai-key'), client));
        await meter.sync();
        expect(meter.total(now), (usd: 1.35, tokens: 100, partial: true));
        online = false;
        await meter.sync();
        expect(meter.syncFailed, isTrue);
        expect(meter.total(now).tokens, 100);
        meter.disconnect();
        expect(meter.total(now).tokens, 80);
      }
      expect(ids.single, matches(RegExp(r'^[0-9a-f]{32}$')));
    },
  );

  test('Billing day rolls across years and short months', () {
    expect(cycle(DateTime(2027, 1, 1), 31).start, DateTime(2026, 12, 31));
    final period = cycle(DateTime(2028, 2, 29), 31);
    expect(period.start, DateTime(2028, 2, 29));
    expect(period.end, DateTime(2028, 3, 31));
    expect(cycle(DateTime(2027, 2, 27), 30).end, DateTime(2027, 2, 28));
  });

  test('Cached audio and text are discounted and reasoning counted once', () {
    final cost = estimate({
      'input_token_details': {
        'text_tokens': 100,
        'audio_tokens': 200,
        'cached_tokens_details': {'text_tokens': 50, 'audio_tokens': 100},
      },
      'output_token_details': {
        'audio_tokens': 200,
        'text_tokens': 50,
        'reasoning_tokens': 10,
      },
    }, model: SpeechModel.mini);
    expect(cost, closeTo((30 + 3 + 1000 + 30 + 4000 + 120) / 1000000, 1e-10));
    expect(estimate({'type': 'duration', 'seconds': 30}), closeTo(.0085, 1e-9));
  });

  test(
    'Restart, renewal and changes to monthly budget preserve daily costs',
    () async {
      SharedPreferences.setMockInitialValues({});
      final today = DateTime(2027, 1, 11);
      final meter = Usage();
      await meter.load();
      meter.configure(10, 11);
      meter.record({
        'type': 'duration',
        'seconds': 60,
      }, at: DateTime(2027, 1, 10));
      meter.record({'type': 'duration', 'seconds': 30}, at: today);
      meter.record({
        'total_tokens': 40,
        'input_token_details': {'text_tokens': 30},
        'output_token_details': {'text_tokens': 10},
      }, at: today);
      final next = Usage();
      await next.load();
      expect(next.budget, 10);
      expect(next.renewal, 11);
      expect(next.total(today).tokens, 40);
      expect(next.total(today).usd, closeTo(.00886, 1e-9));
      next.configure(null, 1);
      expect(next.total(today).usd, closeTo(.02586, 1e-9));
      next.record(null, at: today);
      expect(next.total(today).partial, true);
      expect(next.total(DateTime(2027, 2, 1)).partial, false);
    },
  );
}
