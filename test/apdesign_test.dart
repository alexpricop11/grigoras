import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:grigoras/controllers/app_controller.dart';
import 'package:grigoras/models/app_data.dart';
import 'package:grigoras/repositories/local_repository.dart';
import 'package:grigoras/widgets/companion.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';
import 'package:grigoras/theme/grigoras_theme.dart';

class DesignRepository extends LocalRepository {
  DesignRepository() : super(Directory('unused'));
  @override
  Future<AppData> load() async => AppData();
  @override
  Future<void> save(AppData data) async {}
}

Future<AppController> setup(
  WidgetTester tester,
  Size size,
  GlobalKey key, {
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  final c = AppController(
    DesignRepository(),
    clock: () => DateTime(2026, 11, 9, 12),
  );
  await c.load(runTimer: false);
  await c.putTask(
    Task(
      id: 'overdue',
      title: 'Pregătește raportul',
      description: 'Revizuiește ideile pentru întâlnirea echipei.',
      due: DateTime(2026, 11, 8, 16),
      priority: 2,
    ),
  );
  await c.putTask(
    Task(
      id: 'alarm',
      title: 'Discuție cu echipa',
      due: DateTime(2026, 11, 9, 16),
      alarm: DateTime(2026, 11, 9, 15, 50),
    ),
  );
  await c.putTask(Task(id: 'free', title: 'O idee pentru mâine'));
  await c.putNote(
    Note(
      'note',
      'Idei pentru proiect',
      'Un singur loc pentru taskuri, notițe și concentrare.',
    ),
  );
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: GrigorasTheme.dark,
        debugShowCheckedModeBanner: false,
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Companion(username: 'Alex', controller: c, native: false),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final context = tester.element(find.byType(MascotImage));
    final ratio = MediaQuery.devicePixelRatioOf(context);
    await Future.wait([
      for (final mood in MascotMood.values)
        for (final width in [44.0, 180.0])
          precacheImage(
            ResizeImage(AssetImage(mood.asset), width: (width * ratio).round()),
            context,
          ),
    ]);
  });
  await tester.pumpAndSettle();
  await tester.tap(find.byType(MascotImage));
  await tester.pumpAndSettle();
  return c;
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('.qa/apdesign');
    await dir.create(recursive: true);
    await File('${dir.path}/$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final font = File('C:/Windows/Fonts/segoeui.ttf');
    if (await font.exists()) {
      final loader = FontLoader('Segoe UI')
        ..addFont(
          font.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        );
      await loader.load();
    }
  });
  testWidgets('Task scopes filter actual data and combine with search', (
    tester,
  ) async {
    final c = await setup(tester, const Size(420, 650), GlobalKey());
    await tester.tap(find.text('Taskuri'));
    await tester.pumpAndSettle();
    Future<void> scope(String value) async {
      await tester.tap(find.byTooltip('Filtrează taskurile'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, value),
      );
      await tester.pumpAndSettle();
    }

    await scope('Cu alarmă');
    expect(find.text('Discuție cu echipa'), findsOneWidget);
    expect(find.text('O idee pentru mâine'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('task-search')),
      'nu există',
    );
    await tester.pumpAndSettle();
    expect(find.text('Niciun task în această listă.'), findsOneWidget);
    await tester.tap(find.text('Resetează căutarea și filtrele'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('task-search')))
          .controller!
          .text,
      isEmpty,
    );
    expect(find.text('Pregătește raportul'), findsOneWidget);
    expect(find.byTooltip('Elimină filtrul'), findsNothing);
    await scope('Întârziate');
    expect(find.text('Pregătește raportul'), findsOneWidget);
    expect(find.text('Discuție cu echipa'), findsNothing);
    await scope('Scadente azi');
    expect(find.text('Discuție cu echipa'), findsOneWidget);
    expect(find.text('Pregătește raportul'), findsNothing);
    expect(find.widgetWithText(InputChip, 'Scadente azi'), findsOneWidget);
    await tester.tap(find.byTooltip('Elimină filtrul'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    expect(find.text('Pregătește raportul'), findsOneWidget);
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();
    expect(
      c.data.focus,
      isNull,
      reason: 'Opening Focus must let the user select a task.',
    );
    expect(find.byKey(const ValueKey('focus-task-search')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.binding.setSurfaceSize(null);
  });

  for (final width in [320.0, 390.0, 420.0, 768.0, 1024.0, 1440.0]) {
    testWidgets('All sections render at width $width without overflow', (
      tester,
    ) async {
      final key = GlobalKey();
      final c = await setup(tester, Size(width, 650), key);
      for (final destination in ['Astăzi', 'Taskuri', 'Notițe', 'Focus']) {
        await tester.tap(find.text(destination));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final nav = tester.getRect(find.byType(NavigationBar));
        for (final label in ['Astăzi', 'Taskuri', 'Notițe', 'Focus']) {
          expect(nav.contains(tester.getCenter(find.text(label))), isTrue);
        }
        if (width == 420 || destination == 'Astăzi') {
          await capture(
            tester,
            key,
            '${destination.toLowerCase()}-${width.toInt()}',
          );
        }
      }
      await tester.tap(find.byTooltip('Setări'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (width == 420) await capture(tester, key, 'settings-420');
      await tester.tap(find.text('Înapoi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Taskuri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Task nou'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (width == 420) await capture(tester, key, 'task-form-420');
      await tester.tap(find.text('Anulează'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.binding.setSurfaceSize(null);
    });
  }

  testWidgets(
    'Narrow window supports larger system text in navigation and forms',
    (tester) async {
      final c = await setup(
        tester,
        const Size(320, 500),
        GlobalKey(),
        scale: 1.5,
      );
      for (final destination in ['Taskuri', 'Notițe', 'Focus']) {
        await tester.tap(find.text(destination));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );
  testWidgets('Alarm remains actionable in the compact window and the panel', (
    tester,
  ) async {
    final key = GlobalKey();
    final c = await setup(tester, const Size(380, 580), key);
    await c.putTask(
      Task(id: 'now', title: 'Este timpul pentru întâlnire', alarm: c.clock()),
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'alarm-panel');
    await tester.tap(find.byTooltip('Înapoi la mascotă'));
    await tester.pumpAndSettle();
    expect(find.text('Închide notificarea'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, key, 'alarm-compact');
    await tester.ensureVisible(find.text('Amână 10 minute'));
    await tester.tap(find.text('Amână 10 minute'));
    await tester.pumpAndSettle();
    expect(c.data.queue, isEmpty);
    expect(
      c.task('now')!.alarm,
      c.clock().add(const Duration(minutes: 10)).toUtc(),
    );
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
    'Reduced motion shows a static mascot without animation tickers',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const MascotImage(mood: MascotMood.taskDone),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedSwitcher), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
