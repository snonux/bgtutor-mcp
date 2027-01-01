import 'package:bg_tutor/keys.dart';
import 'package:bg_tutor/main.dart';
import 'package:bg_tutor/speech.dart';
import 'package:bg_tutor/tutor.dart';
import 'package:bg_tutor/usage.dart';
import 'package:bg_tutor/voice.dart';
import 'package:bg_tutor/voices_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide matches;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Space streams once on hold and sends only on release after rebuild',
    (tester) async {
      final events = <String>[];
      var active = false;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, update) => ViKeys(
              {
                if (!active)
                  Cmd.hold: () {
                    events.add('record');
                    update(() => active = true);
                  },
              },
              releaseSpace: (cancel) => events.add(cancel ? 'cancel' : 'send'),
              child: const Scaffold(body: TextField()),
            ),
          ),
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      expect(events, ['record']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      expect(events, ['record', 'send']);
      active = false;
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(events, ['record', 'send']);
    },
  );

  for (final modal in [false, true]) {
    testWidgets(
      'Cancel Space immediately on ${modal ? "dialog" : "focus loss"}',
      (tester) async {
        final events = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: ViKeys(
              {Cmd.hold: () => events.add('start')},
              releaseSpace: (cancel) => events.add(cancel ? 'cancel' : 'send'),
              child: const Scaffold(),
            ),
          ),
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
        if (modal) {
          showDialog<void>(
            context: tester.element(find.byType(Scaffold)),
            builder: (_) => const AlertDialog(title: Text('Pause')),
          );
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
        }
        await tester.pumpAndSettle();
        expect(events, ['start', 'cancel']);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
        if (modal) {
          Navigator.pop(tester.element(find.byType(AlertDialog)));
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        expect(events, ['start', 'cancel', 'start', 'send']);
      },
    );
  }

  test('Practice excludes lesson data, credentials and tools', () {
    final tutor = Tutor(const Access('secret1', 'secret2'), http.Client())
      ..instructions = 'PRIVATE';
    addTearDown(tutor.client.close);
    tutor.tools['save'] = {'name': 'save'};
    final config = Voice.configuration(
      tutor,
      speech: const Speech(speaker: Speaker.cedar),
      practice: true,
    );
    expect(config['audio']['output']['voice'], 'cedar');
    expect(config['tools'], isEmpty);
    expect(config.toString(), isNot(contains('PRIVATE')));
    expect(config.toString(), isNot(contains('secret')));
    expect(
      estimate({
        'input_token_details': {'audio_tokens': 100},
        'output_token_details': {'text_tokens': 100},
      }, model: SpeechModel.full),
      closeTo(.0056, 1e-10),
    );
  });

  testWidgets('Fuzzy help filters bindings and isolates text input', (
    tester,
  ) async {
    expect(matches(Cmd.hands, 'hndfr'), isTrue);
    await tester.pumpWidget(const ProviderScope(child: TutorApp()));
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    await press(LogicalKeyboardKey.slash);
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    await tester.enterText(field, 'hndfr');
    await tester.pumpAndSettle();
    expect(find.text(Cmd.hands.description), findsOneWidget);
    await press(LogicalKeyboardKey.keyQ);
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await press(LogicalKeyboardKey.escape);
    expect(find.text('Keyboard shortcuts'), findsNothing);
    await press(LogicalKeyboardKey.keyI);
    await press(LogicalKeyboardKey.keyV);
    expect(find.byType(Voices), findsNothing);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.keyV);
    expect(find.byType(Voices), findsOneWidget);
  });

  test(
    'A fresh profile uses full Realtime 2.1 for voice and estimates',
    () async {
      SharedPreferences.setMockInitialValues({});
      await loadSpeech();
      expect(preferredSpeech.value.model.id, 'gpt-realtime-2.1');
      expect(
        estimate({
          'input_token_details': {'audio_tokens': 100},
          'output_token_details': {'audio_tokens': 100},
        }),
        closeTo(.0096, 1e-10),
      );
    },
  );

  testWidgets('Choose Cedar and mini with vi keys and retain after reload', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => preferredSpeech.value = const Speech());
    await tester.pumpWidget(const ProviderScope(child: TutorApp()));
    for (final key in [
      LogicalKeyboardKey.keyV,
      LogicalKeyboardKey.keyJ,
      LogicalKeyboardKey.keyM,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(find.text('Change voice · Cedar'), findsOneWidget);
    preferredSpeech.value = const Speech();
    await loadSpeech();
    expect(preferredSpeech.value.speaker, Speaker.cedar);
    expect(preferredSpeech.value.model, SpeechModel.mini);
  });

  testWidgets(
    'Library jumps, filters and opens usage without leaking shortcuts',
    (tester) async {
      final tutor = Tutor(const Access('', ''), http.Client());
      addTearDown(tutor.client.close);
      final chapters = List.generate(
        60,
        (i) => Chapter({
          'material_id': 'study/$i',
          'index': i + 1,
          'title': 'Entry $i',
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [tutorProvider.overrideWithValue(tutor)],
          child: MaterialApp(home: Library(chapters)),
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(find.text('Entry 59').hitTestable(), findsOneWidget);
      await press(LogicalKeyboardKey.keyG);
      await press(LogicalKeyboardKey.keyG);
      expect(find.text('Entry 0').hitTestable(), findsOneWidget);
      await press(LogicalKeyboardKey.slash);
      await tester.enterText(find.byType(TextField), 'Entry 56');
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.keyU);
      expect(find.byType(AlertDialog), findsNothing);
      await press(LogicalKeyboardKey.escape);
      await press(LogicalKeyboardKey.keyU);
      expect(find.text('API usage · this device'), findsOneWidget);
      await press(LogicalKeyboardKey.keyQ);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Entry 56'), findsWidgets);
    },
  );
}
