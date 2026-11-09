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
import 'package:grigoras/widgets/settings_dialog.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

class DelayedSettingsStore extends InMemorySharedPreferencesStore {
  DelayedSettingsStore()
    : super.withData({'flutter.sound': true, 'flutter.tracking': true});
  final gate = Completer<void>();
  bool first = true;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (first) {
      first = false;
      await gate.future;
    }
    return super.setValue(type, key, value);
  }
}

class DelayedFormRepository extends LocalRepository {
  DelayedFormRepository() : super(Directory('unused'));
  bool delay = false, fail = true;
  final gate = Completer<void>();
  AppData disk = AppData();
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {
    final snapshot = AppData.fromJson(data.toJson());
    if (delay) {
      await gate.future;
      if (fail) throw StateError('Disk write failed');
    }
    disk = snapshot;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'A second dialog cannot overwrite another saved preference with its stale copy',
    (tester) async {
      SharedPreferences.resetStatic();
      final original = SharedPreferencesStorePlatform.instance;
      final store = DelayedSettingsStore();
      SharedPreferencesStorePlatform.instance = store;
      var active = const UserSettings();
      final prefs = UserPreferencesServices();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => SettingsDialog(
                  settings: active,
                  preferences: prefs,
                  onChanged: (next) => active = next,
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
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Urmărește cursorul'));
      await tester.pump();
      store.gate.complete();
      await tester.pumpAndSettle();
      final saved = await prefs.loadSettings();
      expect(saved.sound, false);
      expect(saved.tracking, false);
      expect(active.sound, saved.sound);
      expect(active.tracking, saved.tracking);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
        false,
      );
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = original;
    },
  );
  testWidgets(
    'An idle second settings dialog refreshes after an earlier dismissed write',
    (tester) async {
      SharedPreferences.resetStatic();
      final original = SharedPreferencesStorePlatform.instance;
      final store = DelayedSettingsStore();
      SharedPreferencesStorePlatform.instance = store;
      final p = UserPreferencesServices();
      var active = const UserSettings();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => SettingsDialog(
                  settings: active,
                  preferences: p,
                  onChanged: (v) => active = v,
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
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      store.gate.complete();
      await tester.pumpAndSettle();
      expect(active.sound, false);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
        false,
      );
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = original;
    },
  );
  for (final note in [false, true]) {
    testWidgets(
      'An open ${note ? 'note' : 'task'} form survives a failed close with its draft intact',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final repo = DelayedFormRepository();
        final c = AppController(repo);
        await c.load(runTimer: false);
        await tester.pumpWidget(
          MaterialApp(
            home: Companion(username: 'Alex', controller: c, native: false),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MascotImage).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(note ? 'Notițe' : 'Taskuri'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(note ? 'Notiță nouă' : 'Task nou'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Draft important',
        );
        repo.delay = true;
        final closing =
            (tester.state(find.byType(Companion)) as dynamic).closeApplication()
                as Future<bool>;
        await tester.pump();
        expect(c.closing, true);
        await tester.tap(find.text('Salvează'), warnIfMissed: false);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(c.data.tasks, isEmpty);
        expect(c.data.notes, isEmpty);
        repo.gate.complete();
        expect(await closing, false);
        await tester.pumpAndSettle();
        expect(c.closing, false);
        expect(find.text('Draft important'), findsOneWidget);
        repo.delay = false;
        await tester.tap(find.text('Salvează'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          note ? c.data.notes.single.title : c.data.tasks.single.title,
          'Draft important',
        );
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      },
    );
    testWidgets(
      'A ${note ? 'note' : 'task'} submitted just before close is included in the last snapshot',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final repo = DelayedFormRepository()..fail = false;
        final c = AppController(repo);
        await c.load(runTimer: false);
        await tester.pumpWidget(
          MaterialApp(
            home: Companion(username: 'Alex', controller: c, native: false),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MascotImage).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(note ? 'Notițe' : 'Taskuri'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(note ? 'Notiță nouă' : 'Task nou'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).first,
          'Accepted before close',
        );
        repo.delay = true;
        await tester.tap(find.text('Salvează'));
        expect(
          note ? c.data.notes.single.title : c.data.tasks.single.title,
          'Accepted before close',
        );
        final closing =
            (tester.state(find.byType(Companion)) as dynamic).closeApplication()
                as Future<bool>;
        await tester.pump();
        repo.gate.complete();
        expect(await closing, true);
        await tester.pumpAndSettle();
        expect(
          note ? repo.disk.notes.single.title : repo.disk.tasks.single.title,
          'Accepted before close',
        );
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      },
    );
  }
}
