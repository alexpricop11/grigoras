import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/mascot_state_service.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryRepository extends LocalRepository {
  MemoryRepository() : super(Directory('unused'));
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {}
}

void main() {
  group('MascotStateService Priority Order', () {
    final service = MascotStateService();

    test('Order: alarm > celebration > focus > idle > directional cursor > fed > greeting > allDone', () {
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

      // Actual inactivity takes priority over greeting and allDone
      expect(
        service.resolve(
          alarm: false,
          celebration: false,
          focus: false,
          greeting: true,
          idle: true,
          allDone: true,
        ),
        MascotMood.bored,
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

      // AllDone is happy when no cursor direction is active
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
    testWidgets(
      'MascotImage renders with AnimatedSwitcher and handles mood change smoothly',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: MascotImage(mood: MascotMood.hello)),
          ),
        );

        expect(find.byType(AnimatedSwitcher), findsWidgets);
        expect(find.byType(MascotImage), findsOneWidget);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: MascotImage(mood: MascotMood.taskDone)),
          ),
        );

        // Pump through animation
        await tester.pumpAndSettle();
        expect(find.byType(MascotImage), findsOneWidget);
      },
    );

    testWidgets(
      'Tapping sunflower seed button displays Yummy! message and triggers joy',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final c = AppController(MemoryRepository());
        await c.load(runTimer: false);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Companion(username: 'Ana', controller: c, native: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('🌻'), findsOneWidget);
        await tester.tap(find.text('🌻'));
        await tester.pumpAndSettle();

        expect(find.text('Mulțumesc pentru semințe!'), findsOneWidget);
        c.dispose();
      },
    );
  });
}
