import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/screens/start_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Start form scrolls in a short window without overflowing', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(400, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(home: StartScreen()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    final button = find.byType(ElevatedButton);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();

    expect(button.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(const Size(800, 700));
    await tester.pumpAndSettle();

    expect(button.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
