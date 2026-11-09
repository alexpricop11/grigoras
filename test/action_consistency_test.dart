import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/productivity_services.dart';

class ActionRepository extends LocalRepository {
  ActionRepository() : super(Directory('unused'));
  int writes = 0;
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async => writes++;
}

void main() {
  test(
    'Dismiss targets the current task after an edit replaces its object',
    () async {
      final now = DateTime.utc(2026, 11, 9, 12);
      final controller = AppController(ActionRepository(), clock: () => now);
      await controller.load(runTimer: false);
      final stale = Task(id: 'task', title: 'Original', alarm: now);
      await controller.putTask(stale);
      final current = Task(id: stale.id, title: 'Edited', alarm: now);
      await controller.putTask(current);
      await controller.dismiss(stale);
      expect(current.alarmHandled, isTrue);
      expect(stale.alarmHandled, isFalse);
      expect(controller.data.queue, isEmpty);
      expect(controller.task(stale.id), same(current));
      controller.dispose();
    },
  );

  test(
    'Snooze targets the current task and ignores deleted or completed tasks',
    () async {
      final now = DateTime.utc(2026, 11, 9, 12);
      final repository = ActionRepository();
      final controller = AppController(repository, clock: () => now);
      await controller.load(runTimer: false);
      final stale = Task(id: 'task', title: 'Original', alarm: now);
      await controller.putTask(stale);
      final current = Task(id: stale.id, title: 'Edited', alarm: now);
      await controller.putTask(current);
      await controller.snooze(stale);
      expect(current.alarm, now.add(const Duration(minutes: 10)));
      expect(stale.alarm, now);
      expect(controller.data.queue, isEmpty);

      await controller.complete(current);
      final alarmAfterCompletion = current.alarm;
      var writes = repository.writes;
      await controller.snooze(stale);
      await controller.dismiss(stale);
      expect(current.alarm, alarmAfterCompletion);
      expect(current.alarmHandled, isTrue);
      expect(repository.writes, writes);

      await controller.deleteTask(current);
      writes = repository.writes;
      await controller.snooze(stale);
      await controller.dismiss(stale);
      expect(controller.task(stale.id), isNull);
      expect(stale.alarm, now);
      expect(stale.alarmHandled, isFalse);
      expect(repository.writes, writes);
      controller.dispose();
    },
  );

  test(
    'Focus expires at its deadline rather than truncating its last second',
    () {
      final end = DateTime.utc(2026, 11, 9, 12, 25);
      final session = FocusSession('task', remaining: 1500, end: end);
      final service = FocusService();
      expect(
        service.tick(session, end.subtract(const Duration(microseconds: 1))),
        isFalse,
      );
      expect(session.remaining, 1);
      expect(session.paused, isFalse);
      expect(service.tick(session, end), isTrue);
      expect(session.remaining, 0);
      expect(session.paused, isTrue);
      expect(
        service.tick(session, end.add(const Duration(seconds: 1))),
        isFalse,
      );
    },
  );
}
