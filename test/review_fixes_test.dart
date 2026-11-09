import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/user_preferences_services.dart';
import 'package:grigoras/services/windows_access.dart';
import 'package:grigoras/widgets/settings_dialog.dart';

class PlatformStore extends InMemorySharedPreferencesStore {
  PlatformStore()
    : super.withData({'flutter.sound': true, 'flutter.username': 'Alex'});
  bool fail = false, throwError = false;
  Completer<void>? gate;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    await gate?.future;
    if (throwError) throw StateError('Disk unavailable');
    if (fail) return false;
    return super.setValue(type, key, value);
  }
}

class FailFirstStore extends PlatformStore {
  int calls = 0;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    calls++;
    if (calls == 1) {
      await gate!.future;
      return false;
    }
    return super.setValue(type, key, value);
  }
}

class SlowPreferences extends UserPreferencesServices {
  final gate = Completer<void>();
  bool sound = true;
  @override
  Future<void> saveSound(bool value) async {
    await gate.future;
    sound = value;
  }

  @override
  Future<UserSettings> loadSettings() async => UserSettings(sound: sound);
}

class QueuedRepository extends LocalRepository {
  QueuedRepository() : super(Directory('unused'));
  bool gated = false;
  final gates = <Completer<void>>[];
  AppData disk = AppData();
  Future<void> tail = Future.value();
  Completer<AppData>? loading;
  @override
  Future<AppData> load() async =>
      loading == null ? AppData() : await loading!.future;
  @override
  Future<void> save(AppData data) {
    final snapshot = AppData.fromJson(data.toJson());
    final gate = Completer<void>();
    if (gated) {
      gates.add(gate);
    } else {
      gate.complete();
    }
    final result = tail.then((_) async {
      await gate.future;
      disk = snapshot;
    });
    tail = result;
    return result;
  }
}

class SlowWindows implements WindowsAccess {
  final gate = Completer<WindowsState>();
  @override
  Future<WindowsState> read() => gate.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Preference rollback', () {
    late SharedPreferencesStorePlatform original;
    late PlatformStore store;
    setUp(() {
      SharedPreferences.resetStatic();
      original = SharedPreferencesStorePlatform.instance;
      store = PlatformStore();
      SharedPreferencesStorePlatform.instance = store;
    });
    tearDown(() {
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = original;
    });
    for (final throwsError in [false, true]) {
      test(
        'A ${throwsError ? 'throwing' : 'false'} write restores both existing and missing values',
        () async {
          final p = UserPreferencesServices();
          store.fail = !throwsError;
          store.throwError = throwsError;
          await expectLater(p.saveSound(false), throwsStateError);
          await expectLater(p.saveTracking(false), throwsStateError);
          await expectLater(p.saveUserName('Changed'), throwsStateError);
          final settings = await UserPreferencesServices().loadSettings();
          expect(settings.sound, true);
          expect(settings.tracking, true);
          expect(await p.getUserName(), 'Alex');
          expect(
            (await SharedPreferences.getInstance()).containsKey('tracking'),
            false,
          );
          final disk = await store.getAll();
          expect(disk['flutter.sound'], true);
          expect(disk['flutter.username'], 'Alex');
        },
      );
    }
    test(
      'Closing waits for a preference write and rejects subsequent writes',
      () async {
        final p = UserPreferencesServices();
        store.gate = Completer<void>();
        final write = p.saveSound(false);
        await Future<void>.delayed(Duration.zero);
        var closed = false;
        final closing = p.prepareToClose().then((_) => closed = true);
        await expectLater(p.saveTracking(false), throwsStateError);
        expect(closed, false);
        store.gate!.complete();
        await write;
        await closing;
        expect((await p.loadSettings()).sound, false);
        p.cancelClose();
        await p.saveTracking(false);
        expect((await p.loadSettings()).tracking, false);
      },
    );
    test(
      'Concurrent service writes cannot be undone by an earlier rollback',
      () async {
        final scripted = FailFirstStore()..gate = Completer<void>();
        store = scripted;
        SharedPreferencesStorePlatform.instance = store;
        final p = UserPreferencesServices();
        final failed = expectLater(p.saveSound(false), throwsStateError);
        await Future<void>.delayed(Duration.zero);
        final second = UserPreferencesServices().saveSound(false);
        await Future<void>.delayed(Duration.zero);
        expect(scripted.calls, 1);
        scripted.gate!.complete();
        await failed;
        await second;
        expect(scripted.calls, 3);
        expect((await p.loadSettings()).sound, false);
        expect((await store.getAll())['flutter.sound'], false);
      },
    );
  });
  for (final escape in [false, true]) {
    testWidgets(
      'Successful write notifies parent after ${escape ? 'Escape' : 'barrier'} dismissal',
      (tester) async {
        final p = SlowPreferences();
        final updates = <UserSettings>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => SettingsDialog(
                    settings: const UserSettings(),
                    preferences: p,
                    onChanged: updates.add,
                    onCloseApplication: () async => true,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sunete de notificare'));
        await tester.pump();
        if (escape) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tapAt(const Offset(5, 5));
        }
        await tester.pumpAndSettle();
        expect(find.byType(SettingsDialog), findsNothing);
        p.gate.complete();
        await tester.pumpAndSettle();
        expect(updates.single.sound, false);
        expect(tester.takeException(), isNull);
      },
    );
  }
  test(
    'Close freezes mutations and waits for queued writes plus final snapshot',
    () async {
      final r = QueuedRepository();
      final c = AppController(r);
      await c.load(runTimer: false);
      r.gated = true;
      final edit = c.putTask(Task(id: 'accepted', title: 'Accepted task'));
      final closing = c.prepareToClose();
      await c.putTask(Task(id: 'late', title: 'Late task'));
      await c.putNote(Note('late-note', 'Late note', 'Content'));
      await c.complete(c.task('accepted')!);
      await c.startFocus(c.task('accepted')!);
      await c.tick();
      await Future<void>.delayed(Duration.zero);
      expect(c.closing, true);
      expect(c.task('late'), isNull);
      expect(c.data.notes, isEmpty);
      expect(c.task('accepted')!.done, false);
      expect(c.data.focus, isNull);
      expect(r.gates.length, 2);
      var closed = false;
      final finished = closing.then((value) => closed = value);
      r.gates.first.complete();
      await edit;
      expect(closed, false);
      r.gates.last.complete();
      await finished;
      expect(closed, true);
      expect(r.disk.tasks.single.id, 'accepted');
      c.cancelClose();
      r.gated = false;
      await c.putNote(Note('after', 'After cancelled exit', 'Content'));
      expect(c.data.notes.single.id, 'after');
      c.dispose();
    },
  );
  test('Close waits for an in-flight tick before final save', () async {
    final r = QueuedRepository(), windows = SlowWindows();
    var now = DateTime.utc(2026, 10, 26);
    final c = AppController(r, clock: () => now, windows: windows);
    await c.load(runTimer: false);
    await c.putTask(
      Task(
        id: 'alarm',
        title: 'Alarm',
        alarm: now.add(const Duration(seconds: 5)),
      ),
    );
    now = now.add(const Duration(seconds: 30));
    r.gated = true;
    final ticking = c.tick();
    final closing = c.prepareToClose();
    await Future<void>.delayed(Duration.zero);
    expect(r.gates, isEmpty);
    windows.gate.complete(const WindowsState(0, 0, 0));
    await ticking;
    await Future<void>.delayed(Duration.zero);
    expect(r.gates.length, 1);
    r.gates.single.complete();
    expect(await closing, true);
    expect(r.disk.queue, ['alarm']);
    c.dispose();
  });
  test('Closing during loading never writes an empty replacement', () async {
    final r = QueuedRepository()..loading = Completer<AppData>();
    final c = AppController(r);
    final loading = c.load(runTimer: false);
    final closing = c.prepareToClose();
    await Future<void>.delayed(Duration.zero);
    expect(c.loaded, false);
    r.loading!.complete(
      AppData()..tasks = [Task(id: 'existing', title: 'Existing task')],
    );
    await loading;
    expect(await closing, true);
    expect(r.disk.tasks.single.id, 'existing');
    c.dispose();
  });
}
