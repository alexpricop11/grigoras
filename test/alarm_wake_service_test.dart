import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/services/alarm_wake_service.dart';

Task alarm(
  String id,
  DateTime when, {
  bool handled = false,
  bool done = false,
}) => Task(
  id: id,
  title: id,
  alarm: when,
  alarmHandled: handled,
  completed: done ? when.subtract(const Duration(days: 1)) : null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Schedules the earliest future active alarm as UTC and leaves data unchanged', () async {
    final now = DateTime.utc(2026, 11, 23, 12);
    final calls = <DateTime?>[];
    final data = AppData()
      ..tasks = [
        alarm('later', now.add(const Duration(hours: 2))),
        alarm('overdue', now.subtract(const Duration(seconds: 1))),
        alarm('exactly-now', now),
        alarm('done', now.add(const Duration(minutes: 1)), done: true),
        alarm('handled', now.add(const Duration(minutes: 2)), handled: true),
        alarm('earliest', now.add(const Duration(minutes: 10)).toLocal()),
      ];
    data.queue = ['overdue'];
    final before = data.toJson().toString();
    final service = AlarmWakeService(
      scheduleNative: (value) async => calls.add(value),
      clock: () => now,
    );
    await service.sync(data);
    expect(calls, [now.add(const Duration(minutes: 10))]);
    expect(calls.single!.isUtc, true);
    expect(data.toJson().toString(), before);
  });

  test(
    'Snoozing, completing and deleting alarms update or clear the native task',
    () async {
      final now = DateTime.utc(2026, 11, 23, 12);
      final calls = <DateTime?>[];
      final first = alarm('first', now.add(const Duration(minutes: 5)));
      final second = alarm('second', now.add(const Duration(minutes: 8)));
      final data = AppData()..tasks = [first, second];
      final service = AlarmWakeService(
        scheduleNative: (value) async => calls.add(value),
        clock: () => now,
      );
      await service.sync(data);
      first.alarm = now.add(const Duration(minutes: 10));
      await service.sync(data);
      second.completed = now;
      await service.sync(data);
      data.tasks.remove(first);
      await service.sync(data);
      expect(calls, [
        now.add(const Duration(minutes: 5)),
        now.add(const Duration(minutes: 8)),
        now.add(const Duration(minutes: 10)),
        null,
      ]);
    },
  );

  test('An initial empty snapshot clears leftovers; successful identical snapshots deduplicate', () async {
    final now = DateTime.utc(2026, 11, 23, 12);
    final calls = <DateTime?>[];
    final service = AlarmWakeService(
      scheduleNative: (value) async => calls.add(value),
      clock: () => now,
    );
    final data = AppData();
    await service.sync(data);
    await service.sync(data);
    data.tasks.add(alarm('task', now.add(const Duration(minutes: 5))));
    await service.sync(data);
    await service.sync(data);
    expect(calls, [null, now.add(const Duration(minutes: 5))]);
  });

  test(
    'Failed updates throw, report status, and allow an identical retry',
    () async {
      final now = DateTime.utc(2026, 11, 23, 12);
      final errors = <Object>[];
      var attempts = 0;
      final failure = StateError('Native scheduler unavailable');
      final service = AlarmWakeService(
        scheduleNative: (_) async {
          if (++attempts == 1) throw failure;
        },
        clock: () => now,
        onError: errors.add,
      );
      final data = AppData()
        ..tasks = [alarm('task', now.add(const Duration(minutes: 5)))];
      await expectLater(service.sync(data), throwsA(same(failure)));
      expect(service.lastError, same(failure));
      expect(errors, [same(failure)]);
      await service.settled;
      await service.sync(data);
      expect(attempts, 2);
      expect(service.lastError, isNull);
    },
  );

  test('Concurrent updates serialize native calls, skip stale pending snapshots and capture values', () async {
    final now = DateTime.utc(2026, 11, 23, 12);
    final gate = Completer<void>();
    final entered = Completer<void>();
    final calls = <DateTime?>[];
    var active = 0;
    var maxActive = 0;
    final service = AlarmWakeService(
      scheduleNative: (value) async {
        active++;
        if (active > maxActive) maxActive = active;
        calls.add(value);
        if (calls.length == 1) {
          entered.complete();
          await gate.future;
        }
        active--;
      },
      clock: () => now,
    );
    final task = alarm('task', now.add(const Duration(minutes: 5)));
    final data = AppData()..tasks = [task];
    final first = service.sync(data);
    await entered.future;
    task.alarm = now.add(const Duration(minutes: 6));
    final stale = service.sync(data);
    task.alarm = now.add(const Duration(minutes: 7));
    final latest = service.sync(data);
    task.alarm = now.add(const Duration(minutes: 99));
    gate.complete();
    await Future.wait([first, stale, latest, service.settled]);
    expect(calls, [
      now.add(const Duration(minutes: 5)),
      now.add(const Duration(minutes: 7)),
    ]);
    expect(maxActive, 1);
  });

  test(
    'Alarms that become overdue while queued do not schedule an immediate wake',
    () async {
      var now = DateTime.utc(2026, 11, 23, 12);
      final gate = Completer<void>();
      final entered = Completer<void>();
      final calls = <DateTime?>[];
      final service = AlarmWakeService(
        scheduleNative: (value) async {
          calls.add(value);
          if (calls.length == 1) {
            entered.complete();
            await gate.future;
          }
        },
        clock: () => now,
      );
      final first = service.sync(AppData());
      await entered.future;
      final queued = service.sync(
        AppData()..tasks = [alarm('task', now.add(const Duration(seconds: 1)))],
      );
      now = now.add(const Duration(seconds: 2));
      gate.complete();
      await Future.wait([first, queued]);
      expect(calls, [null]);
    },
  );

  test('Default native scheduler sends UTC ISO strings and null through the method channel', () async {
    final now = DateTime.utc(2026, 11, 23, 12);
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AlarmWakeService.channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AlarmWakeService.channel, null),
    );
    final service = AlarmWakeService(clock: () => now);
    await service.sync(
      AppData()
        ..tasks = [
          alarm('task', now.add(const Duration(minutes: 5)).toLocal()),
        ],
    );
    await service.sync(AppData());
    expect(calls.map((call) => call.method), everyElement('scheduleAlarmWake'));
    expect(calls.map((call) => call.arguments), [
      now.add(const Duration(minutes: 5)).toIso8601String(),
      null,
    ]);
  });
}
