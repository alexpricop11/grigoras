import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/compact_input_region.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

class ReactionRepository extends LocalRepository {
  ReactionRepository() : super(Directory('unused'));
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {}
}

class CountingReactionRepository extends ReactionRepository {
  int writes = 0;
  @override
  Future<void> save(AppData data) async {
    writes++;
  }
}

void main() {
  testWidgets(
    'Feeding stays happy, then returns to neutral; alarms and focus retain priority',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var now = DateTime(2026, 11, 9, 12);
      final c = AppController(ReactionRepository(), clock: () => now);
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
      now = now.add(const Duration(seconds: 10));
      await c.tick();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.happy);
      expect(find.text('Mulțumesc pentru semințe!'), findsNothing);
      final t = Task(id: 'alarm', title: 'Ședință', alarm: now);
      await c.putTask(t);
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.thinking);
      await c.dismiss(t);
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.happy);
      await c.startFocus(t);
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.thinking);
      await c.stopFocus();
      now = now.add(const Duration(seconds: 25));
      await c.tick();
      await tester.pumpAndSettle();
      expect(mood(), MascotMood.neutral);
      now = now.add(const Duration(minutes: 10));
      await c.tick();
      await tester.pumpAndSettle();
      expect(mood(), isNot(MascotMood.sad));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets(
    'Native compact region excludes outer blank space and is restored after a reset',
    (tester) async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(CompactInputRegion.channel, (call) async {
            calls.add(call);
            return null;
          });
      Widget content() => MaterialApp(
        home: Align(
          alignment: Alignment.topCenter,
          child: CompactInputRegion(
            active: () => true,
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Salut'),
                SizedBox(height: 6),
                SizedBox(width: 180, height: 220),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(content());
      await tester.pumpAndSettle();
      final rects = (calls.last.arguments as List)
          .map(
            (v) => Rect.fromLTRB(
              (v[0] as num).toDouble(),
              (v[1] as num).toDouble(),
              (v[2] as num).toDouble(),
              (v[3] as num).toDouble(),
            ),
          )
          .toList();
      expect(rects.any((r) => r.contains(const Offset(10, 100))), false);
      expect(rects.any((r) => r.contains(const Offset(400, 100))), true);
      final before = calls.length;
      await CompactInputRegion.reset();
      expect(calls.last.arguments, isNull);
      await tester.pumpWidget(content());
      await tester.pumpAndSettle();
      expect(calls.length, greaterThan(before + 1));
      expect(calls.last.arguments, isA<List>());
      await tester.pumpWidget(const SizedBox());
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(CompactInputRegion.channel, null);
    },
  );
  test('Task ordering prioritizes live alarms and deadlines, then priority, with completed tasks last', () async {
    final now = DateTime(2026, 11, 9, 12);
    final c = AppController(ReactionRepository(), clock: () => now);
    addTearDown(c.dispose);
    await c.load(runTimer: false);
    final plain = Task(id: 'plain', title: 'Fără termen');
    final priority = Task(id: 'priority', title: 'Prioritate', priority: 2);
    final due = Task(
      id: 'due',
      title: 'Termen',
      due: now.add(const Duration(hours: 2)),
    );
    final alarm = Task(
      id: 'alarm',
      title: 'Alarmă mai devreme',
      alarm: now.add(const Duration(hours: 1)),
      due: now.add(const Duration(days: 1)),
    );
    final handled = Task(
      id: 'handled',
      title: 'Alarmă închisă',
      alarm: now.subtract(const Duration(hours: 1)),
      alarmHandled: true,
    );
    final completed = Task(
      id: 'completed',
      title: 'Finalizat',
      due: now.subtract(const Duration(days: 1)),
    )..completed = now;
    for (final t in [plain, priority, due, alarm, handled, completed]) {
      await c.putTask(t);
    }
    expect(c.filtered('').map((t) => t.id), [
      'alarm',
      'due',
      'priority',
      'handled',
      'plain',
      'completed',
    ]);
    expect(c.filtered('', done: false).map((t) => t.id), [
      'alarm',
      'due',
      'priority',
      'handled',
      'plain',
    ]);
    expect(c.filtered('TERMEN').map((t) => t.id), ['due', 'plain']);
  });

  test('Focus rejects missing and completed work tasks and never replaces an active session', () async {
    final c = AppController(ReactionRepository());
    addTearDown(c.dispose);
    await c.load(runTimer: false);
    final missing = Task(id: 'missing', title: 'Inexistent');
    await c.startFocus(missing);
    expect(c.data.focus, isNull);
    final finished = Task(id: 'finished', title: 'Finalizat')
      ..completed = DateTime.now();
    await c.putTask(finished);
    await c.startFocus(finished);
    expect(c.data.focus, isNull);
    final active = Task(id: 'active', title: 'Activ');
    await c.putTask(active);
    await c.startFocus(active);
    final session = c.data.focus;
    await c.startFocus(finished, isBreak: true);
    expect(c.data.focus, same(session));
    await c.stopFocus();
    await c.deleteTask(active);
    await c.startFocus(active);
    expect(c.data.focus, isNull);
  });

  test('Expired focus changes to a break once without completing its task or exposing an empty intermediate session', () async {
    var now = DateTime(2026, 11, 9, 12);
    final repository = CountingReactionRepository();
    final c = AppController(repository, clock: () => now);
    addTearDown(c.dispose);
    await c.load(runTimer: false);
    final task = Task(id: 'task', title: 'De lucru');
    await c.putTask(task);
    await c.startFocus(task);
    await c.finishFocus(takeBreak: true);
    expect(
      c.data.focus!.isBreak,
      false,
      reason: 'The work session has not expired yet.',
    );
    now = now.add(const Duration(minutes: 25));
    await c.tick();
    final observed = <FocusSession?>[];
    c.addListener(() => observed.add(c.data.focus));
    final before = repository.writes;
    await Future.wait([
      c.finishFocus(takeBreak: true),
      c.finishFocus(takeBreak: true),
    ]);
    expect(repository.writes, before + 1);
    expect(observed, isNotEmpty);
    expect(observed.every((s) => s != null && s.isBreak), true);
    expect(c.data.focus!.remaining, 300);
    expect(c.data.focus!.end, now.add(const Duration(minutes: 5)).toUtc());
    expect(task.done, false);
  });

  test('Repeated confirmation of expired focus completes a recurring task exactly once and cannot reopen it', () async {
    var now = DateTime(2026, 11, 9, 12);
    final repository = CountingReactionRepository();
    final c = AppController(repository, clock: () => now);
    addTearDown(c.dispose);
    await c.load(runTimer: false);
    final task = Task(
      id: 'daily',
      title: 'Zilnic',
      due: now,
      repeat: Repeat.daily,
    );
    await c.putTask(task);
    await c.startFocus(task);
    now = now.add(const Duration(minutes: 25));
    await c.tick();
    final before = repository.writes;
    await Future.wait([
      c.finishFocus(completeTask: true),
      c.finishFocus(completeTask: true),
    ]);
    expect(repository.writes, before + 1);
    expect(task.done, true);
    expect(c.data.focus, isNull);
    expect(c.data.tasks.length, 2);
    expect(c.task(task.nextId!)!.done, false);
    await c.finishFocus(completeTask: true);
    expect(task.done, true);
    expect(c.data.tasks.length, 2);
  });

  test(
    'An expired work session or break cannot be restarted by pause/resume',
    () async {
      var now = DateTime(2026, 11, 9, 12);
      final c = AppController(ReactionRepository(), clock: () => now);
      addTearDown(c.dispose);
      await c.load(runTimer: false);
      final task = Task(id: 'task', title: 'Activ');
      await c.putTask(task);
      await c.startFocus(task);
      now = now.add(const Duration(minutes: 25));
      await c.tick();
      final end = c.data.focus!.end;
      await c.pauseFocus();
      expect(c.data.focus!.remaining, 0);
      expect(c.data.focus!.paused, true);
      expect(c.data.focus!.end, end);
      await c.finishFocus(takeBreak: true);
      now = now.add(const Duration(minutes: 5));
      await c.tick();
      final breakEnd = c.data.focus!.end;
      await c.pauseFocus();
      expect(c.data.focus!.remaining, 0);
      expect(c.data.focus!.paused, true);
      expect(c.data.focus!.end, breakEnd);
    },
  );
}
