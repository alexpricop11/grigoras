import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/widgets/companion.dart';

class FeedbackRepository extends LocalRepository {
  FeedbackRepository() : super(Directory('unused'));
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {}
}

void main() {
  testWidgets(
    'Focus expiry sounds once and compact action opens Focus directly',
    (tester) async {
      SharedPreferences.setMockInitialValues({'sound': true});
      var now = DateTime(2026, 11, 9, 12);
      var sounds = 0;
      final c = AppController(FeedbackRepository(), clock: () => now);
      await c.load(runTimer: false);
      final t = Task(id: 'work', title: 'Scrie raportul');
      await c.putTask(t);
      await c.startFocus(t);
      await tester.pumpWidget(
        MaterialApp(
          home: Companion(
            username: 'Ana',
            controller: c,
            native: false,
            playAlarmSound: () async {
              sounds++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      now = now.add(const Duration(minutes: 25));
      await c.tick();
      await tester.pumpAndSettle();
      expect(t.done, false);
      expect(sounds, 1);
      await c.tick();
      await tester.pumpAndSettle();
      expect(sounds, 1);
      await tester.tap(find.text('Sesiune focus • deschide panoul'));
      await tester.pumpAndSettle();
      expect(find.text('0:00'), findsOneWidget);
      expect(find.text('Confirmă finalizarea'), findsOneWidget);
      expect(find.text('Alege ce vrei să faci în continuare.'), findsOneWidget);
      await tester.ensureVisible(find.text('Pauză 5 min'));
      await tester.tap(find.text('Pauză 5 min'));
      await tester.pumpAndSettle();
      expect(c.data.focus!.isBreak, true);
      expect(t.done, false);
      now = now.add(const Duration(minutes: 5));
      await c.tick();
      await tester.pumpAndSettle();
      expect(sounds, 2);
      expect(find.text('Încheie pauza'), findsOneWidget);
      await tester.ensureVisible(find.text('Încheie pauza'));
      await tester.tap(find.text('Încheie pauza'));
      await tester.pumpAndSettle();
      expect(c.data.focus, isNull);
      expect(t.done, false);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
