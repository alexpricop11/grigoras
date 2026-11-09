import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:window_manager/window_manager.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/services/windows_access.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';
import 'package:grigoras/screens/start_screen.dart';
import 'package:grigoras/services/user_preferences_services.dart';
import 'package:screen_retriever/screen_retriever.dart';

class IntegrationRepository extends LocalRepository {
  IntegrationRepository(super.directory);
  bool failWrites = false;
  @override
  Future<void> save(AppData data) async {
    if (failWrites) throw const FileSystemException('Test write failure');
    await super.save(data);
  }
}

class IntegrationPreferences extends UserPreferencesServices {
  String? name;
  @override
  Future<String?> getUserName() async => name;
  @override
  Future<String?> saveUserName(String value) async => name = value.trim();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow();
  });
  testWidgets(
    'Windows channel, real panel size, anchor restoration and screenshot',
    (tester) async {
      await windowManager.ensureInitialized();
      await windowManager.setAsFrameless();
      await windowManager.setSize(const Size(280, 320));
      await windowManager.setPosition(const Offset(100, 100));
      await windowManager.show();
      final native = NativeWindowsAccess();
      final state = await native.read();
      expect(state.x.isFinite, true);
      expect(state.y.isFinite, true);
      expect(state.idleSeconds, greaterThanOrEqualTo(0));
      expect(state.localX, isNotNull);
      final dir = await Directory.systemTemp.createTemp('grigoras_integration');
      final repository = IntegrationRepository(dir);
      final c = AppController(repository, windows: native);
      await c.load(runTimer: false);
      await c.putTask(
        Task(
          id: c.id(),
          title: 'Pregătește raportul',
          description: 'Revizuiește ideile și trimite varianta finală.',
          due: DateTime.now(),
          priority: 2,
        ),
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.dark(useMaterial3: true),
            home: Companion(username: 'Alex', controller: c),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MascotImage).first);
      await tester.pumpAndSettle();
      expect(find.text('Taskuri'), findsOneWidget);
      final size = await windowManager.getSize();
      expect(size.width, closeTo(420, 2));
      expect(size.height, closeTo(580, 2));
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('D:/grigoras/.qa/ui').create(recursive: true);
      await File('D:/grigoras/.qa/ui/panel.png')
          .writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
      await tester.tap(find.byTooltip('Înapoi la mascotă'));
      await tester.pumpAndSettle();
      final pos = await windowManager.getPosition();
      expect(pos.dx, closeTo(100, 2));
      expect(pos.dy, closeTo(100, 2));
      final collapsed = await windowManager.getSize();
      expect(collapsed.width, closeTo(280, 2));
      final alarm = Task(
        id: c.id(),
        title: 'Verificare alarmă Windows',
        alarm: DateTime.now(),
      );
      await c.putTask(alarm);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if ((await windowManager.getSize()).width > 300) break;
      }
      await tester.pumpAndSettle();
      expect((await windowManager.getSize()).width, closeTo(360, 2));
      expect(find.text('Închide notificarea'), findsOneWidget);
      final alertImage = await boundary.toImage(pixelRatio: 1);
      final alertPng = await alertImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      await File('D:/grigoras/.qa/ui/alarm.png')
          .writeAsBytes(alertPng!.buffer.asUint8List());
      alertImage.dispose();
      await tester.tap(find.text('Închide notificarea'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if ((await windowManager.getSize()).width < 300) break;
      }
      await tester.pumpAndSettle();
      expect((await windowManager.getSize()).width, closeTo(280, 2));
      expect(c.data.queue, isEmpty);
      expect(await windowManager.isPreventClose(), true);
      repository.failWrites = true;
      await windowManager.close();
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Taskuri').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(c.error, contains('Salvarea a eșuat'));
      expect(find.text('Taskuri'), findsOneWidget);
      expect(find.text('Reîncearcă salvarea'), findsOneWidget);
      final errorImage = await boundary.toImage(pixelRatio: 1);
      final errorBytes = await errorImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      await File('D:/grigoras/.qa/ui/storage-error.png')
          .writeAsBytes(errorBytes!.buffer.asUint8List());
      errorImage.dispose();
      repository.failWrites = false;
      await tester.tap(find.text('Reîncearcă salvarea'));
      await tester.pumpAndSettle();
      expect(c.error, isNull);
      await tester.tap(find.byTooltip('Setări'));
      await tester.pumpAndSettle();
      final settingsImage = await boundary.toImage(pixelRatio: 1);
      final settingsBytes = await settingsImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      await File('D:/grigoras/.qa/ui/settings-alexandru.png')
          .writeAsBytes(settingsBytes!.buffer.asUint8List());
      settingsImage.dispose();
      await tester.tap(find.text('Înapoi'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await dir.delete(recursive: true);
    },
  );
  testWidgets(
    'Windows startup saves name and places the mascot on the visible monitor',
    (tester) async {
      await windowManager.ensureInitialized();
      await windowManager.setSize(const Size(500, 500));
      await windowManager.setPosition(const Offset(100, 100));
      final prefs = IntegrationPreferences();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: StartScreen(
            preferences: prefs,
            companionBuilder: (name) =>
                Center(child: Text('Mascotă pentru $name')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Alexandru');
      await tester.ensureVisible(find.text('Începe sesiunea'));
      await tester.tap(find.text('Începe sesiunea'));
      await tester.pumpAndSettle();
      expect(find.text('Mascotă pentru Alexandru'), findsOneWidget);
      expect(prefs.name, 'Alexandru');
      final display = await screenRetriever.getPrimaryDisplay();
      final area =
          (display.visiblePosition ?? Offset.zero) &
          (display.visibleSize ?? display.size);
      final bounds = await windowManager.getBounds();
      expect(bounds.left, greaterThanOrEqualTo(area.left));
      expect(bounds.top, greaterThanOrEqualTo(area.top));
      expect(bounds.right, lessThanOrEqualTo(area.right + 2));
      expect(bounds.bottom, lessThanOrEqualTo(area.bottom + 2));
      expect(await windowManager.isAlwaysOnTop(), true);
      expect(await windowManager.isSkipTaskbar(), true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'A second Windows launch exits without creating another application',
    (tester) async {
      final exe = Platform.resolvedExecutable;
      expect(exe.toLowerCase(), endsWith('grigoras.exe'));
      final secondary = await Process.start(
        exe,
        [],
        workingDirectory: File(exe).parent.path,
      );
      try {
        final exit = await secondary.exitCode.timeout(
          const Duration(seconds: 10),
        );
        expect(exit, 0);
        expect(await windowManager.isVisible(), true);
        expect((await NativeWindowsAccess().read()).x.isFinite, true);
      } finally {
        secondary.kill();
      }
      await tester.pump();
    },
  );
}
