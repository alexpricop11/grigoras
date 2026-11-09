import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/widgets/compact_input_region.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

void main() {
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(CompactInputRegion.channel, (call) async {
          calls.add(call);
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(CompactInputRegion.channel, null);
  });

  List<Rect> regions() => (calls.last.arguments as List).map((value) {
    final edge = value as List;
    return Rect.fromLTRB(
      (edge[0] as num).toDouble(),
      (edge[1] as num).toDouble(),
      (edge[2] as num).toDouble(),
      (edge[3] as num).toDouble(),
    );
  }).toList();

  Future<void> waitForMask(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      if (calls.isNotEmpty &&
          calls.last.arguments is List &&
          (calls.last.arguments as List).length > 10) {
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    fail('The real mascot alpha mask did not finish loading.');
  }

  Widget content(
    GlobalKey mascot,
    GlobalKey feed,
    GlobalKey label,
    String asset, {
    Size size = const Size(180, 220),
  }) => MaterialApp(
    home: Align(
      alignment: Alignment.topCenter,
      child: CompactInputRegion(
        active: () => true,
        mascotKey: mascot,
        feedKey: feed,
        mascotAsset: asset,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Salut', key: label),
            const SizedBox(height: 6),
            Stack(
              children: [
                SizedBox(key: mascot, width: size.width, height: size.height),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: SizedBox(key: feed, width: 32, height: 32),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  testWidgets(
    'Real alpha mask leaves transparent mascot corners open and preserves controls across changes/reset',
    (tester) async {
      final mascot = GlobalKey(), feed = GlobalKey(), label = GlobalKey();
      await tester.pumpWidget(
        content(mascot, feed, label, MascotMood.neutral.asset),
      );
      await waitForMask(tester);
      var rects = regions();
      bool contains(Offset point) => rects.any((r) => r.contains(point));
      final box = tester.getRect(find.byKey(mascot));
      expect(contains(const Offset(10, 100)), false);
      // The PNG has a substantial transparent left/top corner. This point is
      // inside its widget box but outside the padded opaque silhouette.
      expect(contains(box.topLeft + const Offset(2, 2)), false);
      expect(contains(box.center), true);
      expect(contains(tester.getCenter(find.byKey(feed))), true);
      expect(contains(tester.getCenter(find.byKey(label))), true);

      final previous = calls.last.arguments.toString();
      calls.clear();
      await tester.pumpWidget(
        content(mascot, feed, label, MascotMood.hello.asset),
      );
      await waitForMask(tester);
      rects = regions();
      expect(calls.last.arguments.toString(), isNot(previous));
      expect(contains(box.center), true);
      expect(contains(tester.getCenter(find.byKey(feed))), true);

      await CompactInputRegion.reset();
      expect(calls.last.arguments, isNull);
      calls.clear();
      await tester.pumpWidget(
        content(mascot, feed, label, MascotMood.hello.asset),
      );
      await waitForMask(tester);
      rects = regions();
      expect(contains(box.topLeft + const Offset(2, 2)), false);
      expect(contains(box.center), true);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Finishing an image mask after unmount never touches a detached renderer',
    (tester) async {
      final mascot = GlobalKey(), feed = GlobalKey(), label = GlobalKey();
      await tester.pumpWidget(
        content(
          mascot,
          feed,
          label,
          MascotMood.sad.asset,
          size: const Size(171, 211),
        ),
      );
      await tester.pumpWidget(const SizedBox());
      final afterUnmount = calls.length;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(calls.length, afterUnmount);
    },
  );
}
