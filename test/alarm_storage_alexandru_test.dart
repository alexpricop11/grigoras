import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/productivity_services.dart';

class MemoryRepository extends LocalRepository {
  MemoryRepository() : super(Directory('unused'));
  bool fail = false;
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {
    if (fail) throw StateError('write failed');
  }
}

void main() {
  test('Alarm check uses 30 elapsed seconds, not callback count, and recovers suspend', () async {
    var now = DateTime.utc(2026, 10, 26, 12);
    final c = AppController(MemoryRepository(), clock: () => now);
    await c.load(runTimer: false);
    await c.putTask(
      Task(id: 'a', title: 'A', alarm: now.add(const Duration(seconds: 5))),
    );
    await c.putTask(
      Task(id: 'b', title: 'B', alarm: now.add(const Duration(hours: 1))),
    );
    now = now.add(const Duration(seconds: 29));
    for (var i = 0; i < 40; i++) {
      await c.tick();
    }
    expect(c.data.queue, isEmpty);
    now = now.add(const Duration(seconds: 1));
    await c.tick();
    expect(c.data.queue, ['a']);
    await c.dismiss(c.task('a')!);
    now = now.add(const Duration(hours: 2));
    await c.tick();
    expect(c.data.queue, ['b']);
    c.dispose();
  });
  test(
    'Queue removes duplicates and is ordered again after editing an alarm',
    () {
      final now = DateTime.utc(2026, 10, 26);
      final a = Task(
        id: 'a',
        title: 'A',
        alarm: now.subtract(const Duration(minutes: 2)),
      );
      final b = Task(
        id: 'b',
        title: 'B',
        alarm: now.subtract(const Duration(minutes: 1)),
      );
      final d = AppData()
        ..tasks = [a, b]
        ..queue = ['a', 'a', 'missing', 'b'];
      final service = AlarmService();
      expect(service.check(d, now), true);
      expect(d.queue, ['a', 'b']);
      b.alarm = now.subtract(const Duration(minutes: 3));
      service.check(d, now);
      expect(d.queue, ['b', 'a']);
      b.completed = now;
      service.check(d, now);
      expect(d.queue, ['a']);
      a.alarmHandled = true;
      service.check(d, now);
      expect(d.queue, isEmpty);
    },
  );
  test('Editing the time rearms a dismissed alarm even if the form preserves handled state', () async {
    final now = DateTime.utc(2026, 10, 26);
    final c = AppController(MemoryRepository(), clock: () => now);
    await c.load(runTimer: false);
    final a = Task(id: 'a', title: 'A', alarm: now);
    await c.putTask(a);
    await c.dismiss(a);
    final edit = Task.fromJson(a.toJson())
      ..alarm = now.subtract(const Duration(minutes: 1));
    await c.putTask(edit);
    expect(edit.alarmHandled, false);
    expect(c.data.queue, ['a']);
    c.dispose();
  });
  test('Closing waits for successful saving, but corrupt source can be closed without writing', () async {
    final repo = MemoryRepository();
    final c = AppController(repo);
    await c.load(runTimer: false);
    repo.fail = true;
    expect(await c.prepareToClose(), false);
    expect(c.error, contains('Salvarea a eșuat'));
    repo.fail = false;
    expect(await c.prepareToClose(), true);
    repo.fail = true;
    c.blocked = true;
    expect(await c.prepareToClose(), true);
    c.dispose();
  });
  test(
    'Backup restores all data and preserves corrupt primary for inspection',
    () async {
      final dir = await Directory.systemTemp.createTemp('grigoras_storage');
      try {
        final repo = LocalRepository(dir);
        final data = AppData()
          ..tasks = [
            Task(id: 't', title: 'Task', alarm: DateTime.utc(2026, 10, 26)),
          ]
          ..notes = [Note('n', 'Notiță', 'Conținut')]
          ..queue = ['t']
          ..focus = FocusSession('t', remaining: 420, paused: true);
        await repo.save(data);
        await repo.save(data);
        await repo.file.writeAsString('{corrupt');
        final recovered = await repo.load();
        expect(recovered.tasks.single.title, 'Task');
        expect(recovered.notes.single.content, 'Conținut');
        expect(recovered.queue, ['t']);
        expect(recovered.focus!.remaining, 420);
        expect(await repo.corrupt.readAsString(), '{corrupt');
        expect(repo.warning, isNotNull);
        final c = AppController(repo);
        await c.load(runTimer: false);
        expect(c.blocked, false);
        c.dispose();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test('Semantically corrupt JSON falls back to a valid backup', () async {
    final dir = await Directory.systemTemp.createTemp('grigoras_validation');
    try {
      final repo = LocalRepository(dir);
      final data = AppData()..tasks = [Task(id: 't', title: 'Valid')];
      await repo.save(data);
      await repo.save(data);
      final invalid = data.toJson();
      (invalid['tasks'] as List).first['priority'] = 999;
      await repo.file.writeAsString(jsonEncode(invalid));
      expect((await repo.load()).tasks.single.priority, 1);
      expect(repo.warning, isNotNull);
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
