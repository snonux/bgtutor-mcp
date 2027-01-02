import 'package:bg_tutor/permissions.dart';
import 'package:bg_tutor/tutor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('always approve is per login and tool and revocable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = http.Client();
    addTearDown(client.close);
    Tutor connect(String token) => Tutor(Access(token, ''), client)
      ..tools.addAll({
        'save_vocabulary': {},
        'delete_vocabulary': {},
        Tutor.syncTool: {},
      });
    final tutor = connect('first');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    Future<bool> choose(Tutor t, String name, String choice) async {
      final result = approveChange(context, t, name, {'term': 'дума'});
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      return result;
    }

    expect(await choose(tutor, 'save_vocabulary', 'Allow once'), true);
    expect(await Permissions(tutor).grants(), isEmpty);
    expect(await choose(tutor, 'save_vocabulary', 'Always approve'), true);
    expect(
      await approveChange(context, connect('first'), 'save_vocabulary', {
        'term': 'нова',
      }),
      true,
    );
    expect(await choose(connect('second'), 'save_vocabulary', 'Skip'), false);
    expect(await choose(tutor, 'delete_vocabulary', 'Skip'), false);
    expect(await approveChange(context, tutor, Tutor.syncTool, {}), false);
    final dialog = showPermissions(context, tutor);
    await tester.pumpAndSettle();
    expect(find.text('save_vocabulary'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await dialog;
    expect(await choose(tutor, 'save_vocabulary', 'Skip'), false);
  });
}
