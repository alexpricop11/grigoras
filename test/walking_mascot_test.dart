import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

Widget walkingHost({
  bool walking = false,
  double direction = 1,
  bool reduced = false,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: MascotImage(
      mood: MascotMood.neutral,
      walking: walking,
      walkingDirection: direction,
    ),
  ),
);

List<Transform> mascotTransforms(WidgetTester tester) => tester
    .widgetList<Transform>(
      find.descendant(
        of: find.byType(MascotImage),
        matching: find.byType(Transform),
      ),
    )
    .toList();

void main() {
  testWidgets(
    'Walking starts a bounded test gait, moves the body and stops when disabled',
    (tester) async {
      await tester.pumpWidget(walkingHost());
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(walkingHost(walking: true));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 90));
      final transforms = mascotTransforms(tester);
      expect(transforms.first.transform.storage[13], lessThan(-2));
      expect(transforms[1].transform.storage[1].abs(), greaterThan(0.01));
      await tester.pumpWidget(walkingHost());
      await tester.pumpAndSettle();
      expect(mascotTransforms(tester).first.transform.storage[13], 0);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Direction changes the lean without reflecting the sprite', (
    tester,
  ) async {
    await tester.pumpWidget(walkingHost(walking: true, direction: -1));
    final left = mascotTransforms(tester)[1].transform.storage[1];
    await tester.pumpWidget(walkingHost(walking: true, direction: 1));
    final right = mascotTransforms(tester)[1].transform.storage[1];
    expect(left, lessThan(0));
    expect(right, greaterThan(0));
    expect(mascotTransforms(tester)[2].transform.storage[0], greaterThan(0));
    await tester.pumpAndSettle();
    expect(
      tester.binding.transientCallbackCount,
      0,
      reason: 'Tests use a finite gait, not a permanent ticker.',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Reduced motion is static and switching it on stops a walking ticker',
    (tester) async {
      await tester.pumpWidget(walkingHost(walking: true));
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpWidget(walkingHost(walking: true, reduced: true));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MascotImage),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );
      expect(find.byType(Image), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Disposing a moving mascot releases all animation controllers', (
    tester,
  ) async {
    await tester.pumpWidget(walkingHost(walking: true));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
}
