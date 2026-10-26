import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/screens/start_screen.dart';
import 'package:grigoras/services/user_preferences_services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StartupPreferences extends UserPreferencesServices {
  bool fail = false;
  int writes = 0;
  @override
  Future<String?> saveUserName(String rawName) async {
    writes++;
    if (fail) throw StateError('write failed');
    return super.saveUserName(rawName);
  }
}

void main() {
  testWidgets(
    'Blank name is explained; Enter saves trimmed name and starts once',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = StartupPreferences();
      final ready = Completer<void>();
      var preparations = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StartScreen(
            preferences: preferences,
            prepareDesktop: () {
              preparations++;
              return ready.future;
            },
            companionBuilder: (name) => Text('Sesiune pentru $name'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Începe sesiunea'));
      await tester.tap(find.text('Începe sesiunea'));
      await tester.pumpAndSettle();
      expect(find.text('Introdu numele tău.'), findsOneWidget);
      expect(preparations, 0);
      await tester.enterText(find.byType(TextField), '  Alexandru  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(preparations, 1);
      expect(preferences.writes, 1);
      ready.complete();
      await tester.pumpAndSettle();
      expect(find.text('Sesiune pentru Alexandru'), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).getString('username'),
        'Alexandru',
      );
    },
  );
  testWidgets('Name saving failure keeps form and allows retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'username': 'Alexandru'});
    final preferences = StartupPreferences()..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StartScreen(
          preferences: preferences,
          prepareDesktop: () async {},
          companionBuilder: (name) => Text('Sesiune pentru $name'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Alexandru'), findsOneWidget);
    await tester.ensureVisible(find.text('Începe sesiunea'));
    await tester.tap(find.text('Începe sesiunea'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Sesiunea nu a putut fi pornită'),
      findsOneWidget,
    );
    expect(find.text('Sesiune pentru Alexandru'), findsNothing);
    preferences.fail = false;
    await tester.ensureVisible(find.text('Începe sesiunea'));
    await tester.tap(find.text('Începe sesiunea'));
    await tester.pumpAndSettle();
    expect(find.text('Sesiune pentru Alexandru'), findsOneWidget);
  });
}
