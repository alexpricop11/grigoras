import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/alarm_wake_service.dart';
import 'package:grigoras/screens/start_screen.dart';

class WakeRepository extends LocalRepository {
  WakeRepository() : super(Directory('unused'));
  bool fail = false;
  AppData persisted = AppData();
  @override
  Future<AppData> load() async => persisted;
  @override
  Future<void> save(AppData data) async {
    if (fail) throw const FileSystemException('disk full');
    persisted = data;
  }
}

void main() {
  test('Alarm wake is synchronized only after successful persistence, including close', () async {
    final repository = WakeRepository();
    final now = DateTime.utc(2026, 11, 23, 12);
    final events = <DateTime?>[];
    final c = AppController(
      repository,
      clock: () => now,
      alarmWake: AlarmWakeService(
        clock: () => now,
        scheduleNative: (date) async {
          if (date != null) {
            expect(
              repository.persisted.tasks.any((t) => t.alarm == date),
              true,
            );
          }
          events.add(date);
        },
      ),
    );
    await c.load(runTimer: false);
    expect(events, [null]);
    final t = Task(
      id: 'alarm',
      title: 'Raport',
      alarm: now.add(const Duration(minutes: 5)),
    );
    await c.putTask(t);
    expect(events.last, t.alarm);
    repository.fail = true;
    final replacement = Task(
      id: 'alarm',
      title: 'Raport',
      alarm: now.add(const Duration(minutes: 10)),
    );
    await c.putTask(replacement);
    expect(events.last, t.alarm);
    expect(c.error, contains('Salvarea a eșuat'));
    repository.fail = false;
    expect(await c.prepareToClose(), true);
    expect(events.last, replacement.alarm);
    c.dispose();
  });

  test(
    'Windows scheduler failure is separate from saved data and can be retried',
    () async {
      final now = DateTime.utc(2026, 11, 23, 12);
      var fail = false;
      final repository = WakeRepository();
      final c = AppController(
        repository,
        clock: () => now,
        alarmWake: AlarmWakeService(
          clock: () => now,
          scheduleNative: (_) async {
            if (fail) throw StateError('scheduler denied');
          },
        ),
      );
      await c.load(runTimer: false);
      fail = true;
      await c.putTask(
        Task(
          id: 'alarm',
          title: 'Task',
          alarm: now.add(const Duration(hours: 1)),
        ),
      );
      expect(repository.persisted.tasks.single.id, 'alarm');
      expect(c.error, isNull);
      expect(c.alarmScheduleError, isNotNull);
      fail = false;
      await c.syncScheduledAlarms();
      expect(c.alarmScheduleError, isNull);
      c.dispose();
    },
  );

  for (final name in <String?>['Ana', null]) {
    testWidgets(
      'A scheduled alarm skips welcome without rewriting saved profile ($name)',
      (tester) async {
        final values = <String, Object>{};
        if (name != null) values['username'] = name;
        SharedPreferences.setMockInitialValues(values);
        var prepared = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: StartScreen(
              alarmWake: true,
              prepareDesktop: () async {
                prepared++;
              },
              companionBuilder: (username) => Text('Alarmă pentru $username'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Alarmă pentru ${name ?? 'prietene'}'),
          findsOneWidget,
        );
        expect(find.text('Începe sesiunea'), findsNothing);
        expect(prepared, 1);
        expect(
          (await SharedPreferences.getInstance()).getString('username'),
          name,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
