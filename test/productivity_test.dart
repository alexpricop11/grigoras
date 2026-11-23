import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/mascot_state_service.dart';
import 'package:grigoras/services/windows_access.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

class FakeWindows implements WindowsAccess {
  int idle = 0;
  @override
  Future<WindowsState> read() async => WindowsState(10, 20, idle);
}

class FailingRepository extends LocalRepository {
  FailingRepository(super.directory);
  bool fail = true;
  @override
  Future<void> save(AppData data) async {
    if (fail) throw const FileSystemException('Test write failure');
    return super.save(data);
  }
}

void main() {
  late Directory dir;
  late AppController c;
  late DateTime now;
  late FakeWindows windows;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('grigoras_test');
    now = DateTime(2026, 10, 12, 12);
    windows = FakeWindows();
    c = AppController(LocalRepository(dir), clock: () => now, windows: windows);
    await c.load(runTimer: false);
  });
  tearDown(() async {
    c.dispose();
    await dir.delete(recursive: true);
  });
  Task create(
    String title, {
    DateTime? due,
    DateTime? alarm,
    Repeat repeat = Repeat.none,
  }) => Task(id: c.id(), title: title, due: due, alarm: alarm, repeat: repeat);
  test(
    'CRUD, title validation, filters, progress and note conversion',
    () async {
      await expectLater(c.putTask(create('  ')), throwsArgumentError);
      final t = create('Raport', due: now);
      await c.putTask(t);
      expect(c.filtered('rap').length, 1);
      expect(c.daily.length, 1);
      t.description = 'Actualizat';
      await c.putTask(t);
      expect(c.filtered('actualizat').single, t);
      await c.complete(t);
      expect(c.daily.length, 1);
      expect(c.dailyDone, 1);
      expect(c.filtered('', done: false), isEmpty);
      await c.complete(t);
      expect(t.done, false);
      final n = Note(c.id(), 'Idee', 'Conținut');
      await c.putNote(n);
      final converted = c.fromNote(n);
      expect(converted.title, n.title);
      expect(converted.description, n.content);
      await c.putTask(converted);
      expect(c.data.notes.single, n);
      n.content = 'Nou';
      await c.putNote(n);
      expect(c.data.notes.single.content, 'Nou');
      await c.deleteNote(n);
      expect(c.data.notes, isEmpty);
      await c.deleteTask(t);
      expect(c.task(t.id), isNull);
    },
  );
  test(
    'Simultaneous alarms persist, snooze, dismiss, edit, complete, delete',
    () async {
      final a = create('A', alarm: now.subtract(const Duration(minutes: 1))),
          b = create('B', alarm: now);
      await c.putTask(a);
      await c.putTask(b);
      expect(c.data.queue, [a.id, b.id]);
      final restored = await LocalRepository(dir).load();
      expect(restored.queue, [a.id, b.id]);
      await c.snooze(a);
      expect(c.data.queue, [b.id]);
      expect(a.alarm, now.add(const Duration(minutes: 10)).toUtc());
      await c.dismiss(b);
      await c.tick();
      expect(c.data.queue, isEmpty);
      now = now.add(const Duration(minutes: 11));
      await c.tick();
      expect(c.data.queue, [a.id]);
      a.alarm = now.add(const Duration(days: 1));
      await c.putTask(a);
      expect(c.data.queue, isEmpty);
      a.alarm = now;
      await c.putTask(a);
      await c.complete(a);
      expect(c.data.queue, isEmpty);
      final d = create('Delete', alarm: now);
      await c.putTask(d);
      await c.deleteTask(d);
      expect(c.data.queue, isEmpty);
    },
  );
  test(
    'Restart recovers missed alarm and dismissed alarms stay dismissed',
    () async {
      final t = create('Later', alarm: now.add(const Duration(hours: 1)));
      await c.putTask(t);
      now = now.add(const Duration(hours: 2));
      final other = AppController(LocalRepository(dir), clock: () => now);
      await other.load(runTimer: false);
      expect(other.data.queue, [t.id]);
      await other.dismiss(other.task(t.id)!);
      other.dispose();
      final third = AppController(LocalRepository(dir), clock: () => now);
      await third.load(runTimer: false);
      expect(third.data.queue, isEmpty);
      third.dispose();
    },
  );
  test(
    'Daily and weekly recurrence skips old dates and avoids duplicates',
    () async {
      for (final repeat in [Repeat.daily, Repeat.weekly]) {
        final t = create(
          repeat.name,
          due: now.subtract(const Duration(days: 20)),
          alarm: now.subtract(const Duration(days: 20, minutes: 30)),
          repeat: repeat,
        );
        await c.putTask(t);
        await c.complete(t);
        final next = c.task(t.nextId!)!;
        expect(next.due!.isAfter(now), true);
        expect(next.due!.toLocal().hour, t.due!.toLocal().hour);
        expect(next.due!.difference(next.alarm!), const Duration(minutes: 30));
        final count = c.data.tasks.length;
        await c.complete(t);
        await c.complete(t);
        expect(c.data.tasks.length, count);
      }
    },
  );
  test('Today sections contain each daily task once and include completion without due date', () async {
    final overdue = create('Yesterday', due: DateTime(2026, 10, 11, 9));
    final lateToday = create('Earlier today', due: DateTime(2026, 10, 12, 9));
    final later = create('Later today', due: DateTime(2026, 10, 12, 18));
    final noDue = create('No due date');
    final both = create('Due and completed today', due: now);
    final completedBefore = create('Completed yesterday, due today', due: now)
      ..completed = DateTime(2026, 10, 11, 18);
    final futureDone = create(
      'Future due completed today',
      due: DateTime(2026, 10, 15),
    );
    for (final t in [
      overdue,
      lateToday,
      later,
      noDue,
      both,
      completedBefore,
      futureDone,
    ]) {
      await c.putTask(t);
    }
    for (final t in [noDue, both, futureDone]) {
      await c.complete(t);
    }
    expect(c.overdue, [overdue, lateToday]);
    expect(c.upcomingToday, [later]);
    expect(
      c.completedDaily,
      unorderedEquals([noDue, both, completedBefore, futureDone]),
    );
    expect(c.completedDaily.last, completedBefore);
    expect(c.daily.length, 6);
    expect(c.dailyDone, 4);
    final visible = [...c.overdue, ...c.upcomingToday, ...c.completedDaily];
    expect(visible.length, 7);
    expect(visible.map((t) => t.id).toSet().length, visible.length);
    await c.complete(noDue);
    expect(c.daily.contains(noDue), false);
    expect(c.dailyDone, 3);
  });
  test(
    'Alarm-only and unscheduled recurrence preserve independent dates',
    () async {
      for (final repeat in [Repeat.daily, Repeat.weekly]) {
        final alarm = DateTime(2026, 9, 1, 8, 15, 12, 345, 678);
        final t = create('Alarm only', alarm: alarm, repeat: repeat);
        await c.putTask(t);
        await c.complete(t);
        final next = c.task(t.nextId!)!;
        expect(next.due, isNull);
        expect(next.alarm!.isAfter(now), true);
        expect(next.alarm!.toLocal().hour, alarm.hour);
        expect(next.alarm!.toLocal().minute, alarm.minute);
        expect(next.alarm!.millisecond, alarm.millisecond);
        expect(next.alarm!.microsecond, alarm.microsecond);
        expect(t.done, true);
        final unscheduled = create('No dates', repeat: repeat);
        await c.putTask(unscheduled);
        await c.complete(unscheduled);
        final unscheduledNext = c.task(unscheduled.nextId!)!;
        expect(unscheduledNext.due, isNull);
        expect(unscheduledNext.alarm, isNull);
      }
    },
  );
  test('Serialized writes, UTC and backup recovery', () async {
    final t = create('Persist', due: now);
    await c.putTask(t);
    await Future.wait(List.generate(8, (_) => c.save()));
    final loaded = await LocalRepository(dir).load();
    expect(loaded.tasks.single.due!.isUtc, true);
    await c.repository.file.writeAsString('{broken');
    final repository = LocalRepository(dir);
    final recovered = await repository.load();
    expect(recovered.tasks.single.title, 'Persist');
    expect(repository.warning, isNotNull);
    await repository.file.writeAsString('{broken');
    await repository.backup.writeAsString('{broken');
    await expectLater(repository.load(), throwsFormatException);
  });
  test(
    'Focus pause, resume, expiry and restart require user confirmation',
    () async {
      final t = create('Work');
      await c.putTask(t);
      await c.startFocus(t);
      now = now.add(const Duration(minutes: 5));
      await c.tick();
      expect(c.data.focus!.remaining, 1200);
      await c.pauseFocus();
      now = now.add(const Duration(minutes: 2));
      await c.tick();
      expect(c.data.focus!.remaining, 1200);
      await c.pauseFocus();
      now = now.add(const Duration(minutes: 20));
      await c.tick();
      expect(c.data.focus!.remaining, 0);
      expect(t.done, false);
      await c.stopFocus();
      await c.startFocus(t);
      final other = AppController(LocalRepository(dir), clock: () => now);
      await other.load(runTimer: false);
      expect(other.data.focus!.recovery, true);
      expect(other.data.focus!.paused, true);
      await other.pauseFocus();
      expect(other.data.focus!.recovery, false);
      await other.stopFocus();
      other.dispose();
      await c.stopFocus();
      await c.startFocus(t, isBreak: true);
      expect(c.data.focus!.remaining, 300);
    },
  );
  test('Windows inactivity return summary is emitted once', () async {
    windows.idle = 301;
    await c.tick();
    expect(c.idle, true);
    windows.idle = 0;
    await c.tick();
    expect(c.summary, contains('Astăzi'));
    c.summary = null;
    await c.tick();
    expect(c.summary, isNull);
  });
  test('Expression priority preserves actionable states and inactivity before cursor feedback', () {
    final s = MascotStateService();
    MascotMood resolve(int level) => s.resolve(
      alarm: level <= 0,
      celebration: level <= 1,
      focus: level <= 2,
      greeting: level <= 3,
      idle: level <= 4,
      allDone: level <= 5,
      cursor: MascotMood.left,
    );
    expect(List.generate(7, resolve), [
      MascotMood.thinking,
      MascotMood.taskDone,
      MascotMood.thinking,
      MascotMood.bored,
      MascotMood.bored,
      MascotMood.left,
      MascotMood.left,
    ]);
  });
  test('Write errors are visible and a successful retry clears them', () async {
    final repository = FailingRepository(dir);
    final controller = AppController(repository, clock: () => now);
    await controller.load(runTimer: false);
    expect(controller.error, contains('Salvarea a eșuat'));
    expect(await controller.save(), false);
    repository.fail = false;
    expect(await controller.save(), true);
    expect(controller.error, isNull);
    controller.dispose();
  });
  test('Restart recovers remaining focus time and expired sessions without completion', () async {
    final t = create('Restart focus');
    await c.putTask(t);
    await c.startFocus(t);
    now = now.add(const Duration(minutes: 10));
    final second = AppController(LocalRepository(dir), clock: () => now);
    await second.load(runTimer: false);
    expect(second.data.focus!.remaining, 900);
    expect(second.data.focus!.recovery, true);
    await second.pauseFocus();
    now = now.add(const Duration(minutes: 16));
    final third = AppController(LocalRepository(dir), clock: () => now);
    await third.load(runTimer: false);
    expect(third.data.focus!.remaining, 0);
    expect(third.task(t.id)!.done, false);
    second.dispose();
    third.dispose();
  });
  test(
    'Corrupt primary and backup block editing without replacing source files',
    () async {
      await c.repository.file.writeAsString('broken-primary');
      await c.repository.backup.writeAsString('broken-backup');
      final second = AppController(LocalRepository(dir), clock: () => now);
      await second.load(runTimer: false);
      expect(second.blocked, true);
      expect(await second.save(), false);
      expect(await c.repository.file.readAsString(), 'broken-primary');
      expect(await c.repository.backup.readAsString(), 'broken-backup');
      second.dispose();
    },
  );
  test(
    'Recurrence preserves local wall time across an autumn timezone transition',
    () async {
      now = DateTime(2026, 10, 26, 12);
      final due = DateTime(2026, 10, 24, 9, 15);
      final t = create(
        'Calendar recurrence',
        due: due,
        alarm: due.subtract(const Duration(minutes: 30)),
        repeat: Repeat.daily,
      );
      await c.putTask(t);
      await c.complete(t);
      final next = c.task(t.nextId!)!;
      expect(next.due!.toLocal(), DateTime(2026, 10, 27, 9, 15));
      expect(next.due!.difference(next.alarm!), const Duration(minutes: 30));
    },
  );
  test('Overdue today is grouped once, recurrence links survive restart and focus stays unique', () async {
    final t = create(
      'Today overdue',
      due: now.subtract(const Duration(minutes: 1)),
      repeat: Repeat.daily,
    );
    await c.putTask(t);
    expect(c.overdue, [t]);
    expect(c.upcomingToday, isEmpty);
    expect(c.daily.length, 1);
    await c.complete(t);
    final nextId = t.nextId;
    final second = AppController(LocalRepository(dir), clock: () => now);
    await second.load(runTimer: false);
    final restored = second.task(t.id)!;
    await second.complete(restored);
    await second.complete(restored);
    expect(second.data.tasks.length, 2);
    expect(restored.nextId, nextId);
    final next = second.task(nextId!)!;
    await second.startFocus(next);
    final extra = Task(id: second.id(), title: 'Other');
    await second.putTask(extra);
    await second.startFocus(extra);
    expect(second.data.focus!.taskId, next.id);
    second.dispose();
  });
}
