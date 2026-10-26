import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/services/mascot_state_service.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

void main() {
  group('MascotStateService Priority Order', () {
    final service = MascotStateService();

    test('Order: alarm > celebration > focus > greeting > idle > allDone > cursor/neutral', () {
      // Alarm takes top priority
      expect(
        service.resolve(
          alarm: true,
          celebration: true,
          focus: true,
          greeting: true,
          idle: true,
          allDone: true,
        ),
        MascotMood.thinking,
      );

      // Celebration takes priority over focus, greeting, idle, allDone
      expect(
        service.resolve(
          alarm: false,
          celebration: true,
          focus: true,
          greeting: true,
          idle: true,
          allDone: true,
        ),
        MascotMood.taskDone,
      );

      // Focus takes priority over greeting, idle, allDone
      expect(
        service.resolve(
          alarm: false,
          celebration: false,
          focus: true,
          greeting: true,
          idle: true,
          allDone: true,
        ),
        MascotMood.thinking,
      );

      // Greeting takes priority over idle, allDone
      expect(
        service.resolve(
          alarm: false,
          celebration: false,
          focus: false,
          greeting: true,
          idle: true,
          allDone: true,
        ),
        MascotMood.hello,
      );

      // Idle takes priority over allDone
      expect(
        service.resolve(
          alarm: false,
          celebration: false,
          focus: false,
          greeting: false,
          idle: true,
          allDone: true,
        ),
        MascotMood.bored,
      );

      // AllDone takes priority over neutral/cursor
      expect(
        service.resolve(
          alarm: false,
          celebration: false,
          focus: false,
          greeting: false,
          idle: false,
          allDone: true,
        ),
        MascotMood.happy,
      );

      // Fallback to cursor/neutral
      expect(
        service.resolve(
          alarm: false,
          celebration: false,
          focus: false,
          greeting: false,
          idle: false,
          allDone: false,
          cursor: MascotMood.left,
        ),
        MascotMood.left,
      );
    });
  });

  group('MascotImage Widget & Animations', () {
    testWidgets('MascotImage renders with AnimatedSwitcher and handles mood change smoothly', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MascotImage(mood: MascotMood.hello),
          ),
        ),
      );

      expect(find.byType(AnimatedSwitcher), findsOneWidget);
      expect(find.byType(MascotImage), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MascotImage(mood: MascotMood.taskDone),
          ),
        ),
      );

      // Pump through animation
      await tester.pumpAndSettle();
      expect(find.byType(MascotImage), findsOneWidget);
    });
  });
}
