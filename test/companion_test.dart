import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';

class MemoryRepository extends LocalRepository {
  MemoryRepository() : super(Directory('unused'));
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {}
}

void main() {
  testWidgets(
    'Today shows completed undated tasks once and deletion requires confirmation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 10, 26, 12);
      final c = AppController(MemoryRepository(), clock: () => now);
      await c.load(runTimer: false);
      final t = Task(id: 'completed', title: 'Finalizat fără termen');
      await c.putTask(t);
      await c.complete(t);
      await tester.pumpWidget(
        MaterialApp(
          home: Companion(username: 'Ana', controller: c, native: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MascotImage));
      await tester.pumpAndSettle();
      expect(find.text(t.title), findsOneWidget);
      expect(find.text('1 din 1 taskuri finalizate astăzi'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Acțiuni task'));
      await tester.tap(find.byTooltip('Acțiuni task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Șterge'));
      await tester.pumpAndSettle();
      expect(c.task(t.id), isNotNull);
      await tester.tap(find.text('Anulează'));
      await tester.pumpAndSettle();
      expect(c.task(t.id), isNotNull);
      await tester.tap(find.byTooltip('Acțiuni task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Șterge'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Șterge'));
      await tester.pumpAndSettle();
      expect(c.task(t.id), isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'Drag does not open panel; click opens; compact forms and navigation fit',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final c = AppController(MemoryRepository());
      await c.load(runTimer: false);
      await tester.binding.setSurfaceSize(const Size(375, 420));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Companion(username: 'Ana', controller: c, native: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(MascotImage), const Offset(50, 20));
      await tester.pumpAndSettle();
      expect(find.text('Taskuri'), findsNothing);
      await tester.tap(find.byType(MascotImage));
      await tester.pumpAndSettle();
      expect(find.text('Taskuri'), findsOneWidget);
      await tester.tap(find.text('Taskuri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Task nou'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Test');
      await tester.tap(find.text('Salvează'));
      await tester.pumpAndSettle();
      expect(c.data.tasks.single.title, 'Test');
      await tester.enterText(find.byType(TextField), 'nu există');
      await tester.pumpAndSettle();
      expect(find.text('Niciun task în această listă.'), findsOneWidget);
      await tester.tap(find.text('Focus'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('focus-task-search')), findsOneWidget);
      await tester.ensureVisible(find.text('Start Focus'));
      await tester.tap(find.text('Start Focus'));
      await tester.pumpAndSettle();
      expect(c.data.focus?.taskId, c.data.tasks.single.id);
      expect(find.text('25:00'), findsOneWidget);
      await tester.ensureVisible(find.text('Oprește'));
      await tester.tap(find.text('Oprește'));
      await tester.pumpAndSettle();
      expect(c.data.focus, isNull);
      await tester.tap(find.text('Notițe'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      await tester.tap(find.text('Notiță nouă'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Idee');
      await tester.tap(find.text('Salvează'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Transformă în task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transformă în task'));
      await tester.pumpAndSettle();
      expect(find.text('Idee'), findsWidgets);
      await tester.tap(find.text('Salvează'));
      await tester.pumpAndSettle();
      expect(c.data.notes.length, 1);
      expect(c.data.tasks.length, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();

      await tester.binding.setSurfaceSize(null);
    },
  );
  testWidgets(
    'Keyboard opens panel and simultaneous alerts fit a small window',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var now = DateTime(2026, 10, 12, 12);
      final c = AppController(MemoryRepository(), clock: () => now);
      await c.load(runTimer: false);
      await tester.binding.setSurfaceSize(const Size(320, 300));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Companion(username: 'Ana', controller: c, native: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Taskuri'), findsOneWidget);
      await tester.tap(find.byTooltip('Setări'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Sunete de notificare'));
      await tester.tap(find.text('Sunete de notificare'));
      await tester.pumpAndSettle();
      expect((await SharedPreferences.getInstance()).getBool('sound'), false);
      await tester.tap(find.text('Înapoi'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Înapoi la mascotă'));
      await tester.pumpAndSettle();
      final a = Task(
        id: c.id(),
        title: 'Un task cu un titlu lung pentru verificarea notificării',
        alarm: now,
      );
      final b = Task(id: c.id(), title: 'Al doilea task', alarm: now);
      await c.putTask(a);
      await c.putTask(b);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MascotImage>(find.byType(MascotImage)).mood,
        MascotMood.thinking,
      );
      await tester.ensureVisible(find.text('Amână 10 minute'));
      await tester.tap(find.text('Amână 10 minute'));
      await tester.pumpAndSettle();
      expect(c.data.queue, [b.id]);
      await tester.ensureVisible(find.text('Închide notificarea'));
      await tester.tap(find.text('Închide notificarea'));
      await tester.pumpAndSettle();
      expect(c.data.queue, isEmpty);
      await c.complete(a);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MascotImage>(find.byType(MascotImage)).mood,
        MascotMood.taskDone,
      );
      now = now.add(const Duration(seconds: 5));
      await c.tick();
      await tester.pumpAndSettle();
      expect(
        tester.widget<MascotImage>(find.byType(MascotImage)).mood,
        isNot(MascotMood.taskDone),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );
}
