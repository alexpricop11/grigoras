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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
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
      final c = AppController(LocalRepository(dir), windows: native);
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
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: RepaintBoundary(
            key: key,
            child: Companion(username: 'Alex', controller: c),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deschide panoul'));
      await tester.pumpAndSettle();
      expect(find.text('Taskuri'), findsOneWidget);
      final size = await windowManager.getSize();
      expect(size.width, closeTo(740, 2));
      expect(size.height, closeTo(720, 2));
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
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await dir.delete(recursive: true);
    },
  );
}
