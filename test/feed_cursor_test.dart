import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/mascot_state_service.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

class FeedCursorRepository extends LocalRepository {
  FeedCursorRepository() : super(Directory('unused'));
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {}
}

void main() {
  final service = MascotStateService();
  MascotMood resolve({
    MascotMood cursor = MascotMood.neutral,
    bool fed = false,
    bool greeting = false,
    bool allDone = false,
    bool idle = false,
    bool alarm = false,
    bool celebration = false,
    bool focus = false,
  }) => service.resolve(
    alarm: alarm,
    celebration: celebration,
    focus: focus,
    greeting: greeting,
    idle: idle,
    allDone: allDone,
    cursor: cursor,
    fed: fed,
  );

  test(
    'Each cursor direction overrides feeding, greeting and daily happiness',
    () {
      for (final direction in [
        MascotMood.left,
        MascotMood.right,
        MascotMood.up,
        MascotMood.down,
      ]) {
        expect(resolve(cursor: direction, fed: true), direction);
        expect(resolve(cursor: direction, greeting: true), direction);
        expect(resolve(cursor: direction, allDone: true), direction);
        expect(
          resolve(cursor: direction, fed: true, greeting: true, allDone: true),
          direction,
        );
      }
      expect(resolve(fed: true, greeting: true), MascotMood.happy);
      expect(resolve(greeting: true), MascotMood.hello);
      expect(resolve(allDone: true), MascotMood.happy);
      expect(resolve(), MascotMood.neutral);
    },
  );

  test('Actionable reactions and actual inactivity still override a cursor direction', () {
    for (final direction in [
      MascotMood.left,
      MascotMood.right,
      MascotMood.up,
      MascotMood.down,
    ]) {
      expect(
        resolve(
          cursor: direction,
          fed: true,
          alarm: true,
          celebration: true,
          focus: true,
        ),
        MascotMood.thinking,
      );
      expect(
        resolve(cursor: direction, fed: true, celebration: true, focus: true),
        MascotMood.taskDone,
      );
      expect(
        resolve(cursor: direction, fed: true, focus: true),
        MascotMood.thinking,
      );
      expect(
        resolve(
          cursor: direction,
          fed: true,
          greeting: true,
          allDone: true,
          idle: true,
        ),
        MascotMood.bored,
      );
    }
  });

  testWidgets(
    'A fed mascot immediately follows all local cursor directions without losing the feeding state',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 11, 23, 12);
      final c = AppController(FeedCursorRepository(), clock: () => now);
      await c.load(runTimer: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Companion(username: 'Ana', controller: c, native: false),
        ),
      );
      await tester.pumpAndSettle();
      MascotMood mood() =>
          tester.widget<MascotImage>(find.byType(MascotImage)).mood;
      await tester.tap(find.text('🌻'));
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.happy);
      final fedUntil = c.fedUntil;
      expect(fedUntil, now.add(const Duration(seconds: 30)));
      final bounds = tester.getRect(find.byType(MascotImage));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1, 1));
      for (final entry in <Offset, MascotMood>{
        Offset(bounds.right - 10, bounds.center.dy): MascotMood.right,
        Offset(bounds.left + 10, bounds.center.dy): MascotMood.left,
        Offset(bounds.center.dx, bounds.top + 10): MascotMood.up,
        Offset(bounds.center.dx, bounds.bottom - 10): MascotMood.down,
      }.entries) {
        await mouse.moveTo(entry.key);
        await tester.pumpAndSettle();
        expect(mood(), entry.value);
        expect(
          c.fedUntil,
          fedUntil,
          reason: 'Following the cursor must not cancel feeding happiness.',
        );
      }
      await mouse.moveTo(bounds.center);
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.happy);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
