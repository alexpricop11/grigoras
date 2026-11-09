import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/services/user_preferences_services.dart';
import 'package:grigoras/widgets/settings_dialog.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';

class TestPreferences extends UserPreferencesServices {
  bool fail = false, unreadable = false;
  @override
  Future<UserSettings> loadSettings() async {
    if (unreadable) throw StateError('read failed');
    return super.loadSettings();
  }

  @override
  Future<void> saveSound(bool value) async {
    if (fail) throw StateError('write failed');
    await super.saveSound(value);
  }
}

class TestRepository extends LocalRepository {
  TestRepository() : super(Directory('unused'));
  bool fail = false;
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {
    if (fail) throw StateError('write failed');
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Preferences survive a new service instance', () async {
    final p = UserPreferencesServices();
    expect(await p.saveUserName('   '), isNull);
    expect(await p.saveUserName(' Alex '), 'Alex');
    await p.saveSound(false);
    await p.saveTracking(false);
    final restored = UserPreferencesServices();
    expect(await restored.getUserName(), 'Alex');
    expect((await restored.loadSettings()).sound, false);
    expect((await restored.loadSettings()).tracking, false);
  });
  testWidgets('Failed settings write retains prior value; retry persists it', (
    tester,
  ) async {
    final p = TestPreferences()..fail = true;
    final changes = <UserSettings>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsDialog(
          settings: const UserSettings(),
          preferences: p,
          onChanged: changes.add,
          onCloseApplication: () async => false,
        ),
      ),
    );
    await tester.tap(find.text('Sunete de notificare'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Preferința nu a putut fi salvată'),
      findsOneWidget,
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
      true,
    );
    expect(changes, isEmpty);
    p.fail = false;
    await tester.tap(find.text('Sunete de notificare'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
      false,
    );
    expect((await p.loadSettings()).sound, false);
    expect(changes.single.sound, false);
  });
  testWidgets('Closing fails visibly when data cannot be saved', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsDialog(
          settings: const UserSettings(),
          preferences: TestPreferences(),
          onChanged: (_) {},
          onCloseApplication: () async => false,
          dataError: () => 'Salvarea a eșuat: disc indisponibil',
        ),
      ),
    );
    await tester.tap(find.text('Închide aplicația'));
    await tester.pumpAndSettle();
    expect(find.text('Salvarea a eșuat: disc indisponibil'), findsOneWidget);
    expect(find.text('Închide aplicația'), findsOneWidget);
  });
  testWidgets(
    'Saved mute suppresses alarms; each queued notification sounds once',
    (tester) async {
      SharedPreferences.setMockInitialValues({'sound': false});
      final c = AppController(TestRepository());
      await c.load(runTimer: false);
      await c.putTask(Task(id: 'a', title: 'Alarmă A', alarm: DateTime.now()));
      var sounds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Companion(
            username: 'Alex',
            controller: c,
            native: false,
            playAlarmSound: () async {
              sounds++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(sounds, 0);
      expect(find.text('Alarmă A'), findsOneWidget);
      await tester.tap(find.byType(MascotImage).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Setări'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sunete de notificare'));
      await tester.pumpAndSettle();
      expect(sounds, 1, reason: 'Enabling sound must start the pending alarm.');
      await tester.tap(find.text('Înapoi'));
      await tester.pumpAndSettle();
      await c.dismiss(c.task('a')!);
      await c.putTask(Task(id: 'b', title: 'Alarmă B', alarm: DateTime.now()));
      await tester.pumpAndSettle();
      expect(sounds, 2);
      await c.tick();
      await tester.pumpAndSettle();
      expect(sounds, 2);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets('Unreadable preferences do not prevent loading app data', (
    tester,
  ) async {
    final c = AppController(TestRepository());
    await tester.pumpWidget(
      MaterialApp(
        home: Companion(
          username: 'Alex',
          controller: c,
          native: false,
          preferences: TestPreferences()..unreadable = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(c.loaded, true);
    expect(
      find.textContaining('Preferințele nu pot fi citite'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'Alarm opens the selected task without dismissing it and can finalize it',
    (tester) async {
      final c = AppController(TestRepository());
      await c.load(runTimer: false);
      final task = Task(
        id: 'alarm-task',
        title: 'De consultat',
        description: 'Detalii alarmă',
        alarm: DateTime.now(),
      );
      await c.putTask(task);
      await tester.pumpWidget(
        MaterialApp(
          home: Companion(username: 'Alex', controller: c, native: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deschide taskul'));
      await tester.pumpAndSettle();
      expect(find.text('Editează taskul'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        'De consultat',
      );
      expect(c.data.queue, ['alarm-task']);
      await tester.tap(find.text('Anulează'));
      await tester.pumpAndSettle();
      expect(c.data.queue, ['alarm-task']);
      await tester.tap(find.text('Finalizează'));
      await tester.pumpAndSettle();
      expect(c.task('alarm-task')!.done, true);
      expect(c.data.queue, isEmpty);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
