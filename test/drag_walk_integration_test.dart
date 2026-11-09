import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/services/desktop_window_service.dart';
import 'package:grigoras/services/windows_access.dart';

class DragHarness {
  Offset physical = const Offset(400, 200);
  Offset destination = const Offset(448, 200);
  double scale = 1;
  double destinationScale = 1;
  double opacity = 1;
  bool failPosition = false;
  bool nativeWalkingSupported = true;
  Completer<bool>? dragGate;
  final dragStarted = Completer<void>();
  final events = <String>[];
  final moves = <Offset>[];
  final opacities = <double>[];
  final geometryPositions = <Offset>[];
  final logicalPositions = <Offset>[];
  static const manager = MethodChannel('window_manager');

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(manager, (call) async {
      switch (call.method) {
        case 'setOpacity':
          opacity = (call.arguments['opacity'] as num).toDouble();
          opacities.add(opacity);
          events.add('opacity:$opacity');
          return true;
        case 'isFullScreen':
          return false;
        case 'startDragging':
          physical = destination;
          return true;
        case 'getBounds':
          final logical = physical / scale;
          logicalPositions.add(logical);
          return {
            'x': logical.dx,
            'y': logical.dy,
            'width': 280 / scale,
            'height': 320 / scale,
          };
        default:
          throw StateError('Unexpected window_manager call: ${call.method}');
      }
    });
    messenger.setMockMethodCallHandler(NativeWindowsAccess.channel, (
      call,
    ) async {
      switch (call.method) {
        case 'walkGeometry':
          if (!nativeWalkingSupported) throw MissingPluginException();
          geometryPositions.add(physical);
          return {
            'x': physical.dx,
            'y': physical.dy,
            'width': 280.0,
            'height': 320.0,
            'areas': [
              [0.0, 0.0, 1920.0, 1040.0],
            ],
          };
        case 'dragForDestination':
          events.add('drag');
          if (!dragStarted.isCompleted) dragStarted.complete();
          final accepted = dragGate == null ? true : await dragGate!.future;
          physical = destination;
          scale = destinationScale;
          return accepted;
        case 'setWalkPosition':
          if (failPosition) {
            throw PlatformException(code: 'test-position-failure');
          }
          final edge = call.arguments as List;
          physical = Offset(
            (edge[0] as num).toDouble(),
            (edge[1] as num).toDouble(),
          );
          moves.add(physical);
          events.add('move:${physical.dx},${physical.dy}');
          return null;
        default:
          throw StateError('Unexpected native call: ${call.method}');
      }
    });
  }

  static void uninstall() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(manager, null);
    messenger.setMockMethodCallHandler(NativeWindowsAccess.channel, null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(DragHarness.uninstall);

  test('Drag previews at 40%, restores physical origin, then walks to the dropped destination', () async {
    final h = DragHarness()..install();
    final service = DesktopWindowService();
    final previews = <bool>[];
    final walking = <bool>[];
    await service.dragToWalk(
      reducedMotion: false,
      onPreviewChanged: previews.add,
      onStep: (_, moving) => walking.add(moving),
    );
    expect(h.opacities.first, 0.4);
    expect(h.events.take(5), [
      'opacity:0.4',
      'drag',
      'opacity:0.0',
      'move:400.0,200.0',
      'opacity:1.0',
    ]);
    expect(h.moves.first, const Offset(400, 200));
    expect(h.moves.last, h.destination);
    expect(h.moves.length, greaterThan(2));
    expect(
      h.moves.skip(1).every((p) => p.dx >= 400 && p.dx <= 448 && p.dy == 200),
      true,
    );
    expect(h.physical, h.destination);
    expect(service.anchor, h.destination);
    expect(h.opacity, 1);
    expect(previews.first, true);
    expect(previews.last, false);
    expect(walking, contains(true));
    expect(walking.last, false);
  });

  test('Changing logical DPI coordinates never changes the physical origin or walking path', () async {
    final h = DragHarness()..destinationScale = 2;
    h.install();
    final service = DesktopWindowService();
    await service.dragToWalk(reducedMotion: false);
    expect(h.geometryPositions.first, const Offset(400, 200));
    expect(h.geometryPositions, contains(const Offset(448, 200)));
    expect(
      h.moves.first,
      const Offset(400, 200),
      reason: 'The origin must not be reinterpreted as 200,100 after crossing to a 2x monitor.',
    );
    expect(h.moves.last, const Offset(448, 200));
    expect(h.moves.every((p) => p.dx >= 400 && p.dx <= 448), true);
    expect(service.anchor, const Offset(224, 100));
    expect(h.logicalPositions.last, const Offset(224, 100));
    expect(h.opacity, 1);
  });

  test('Cancelling a pending preview preserves the drop and skips origin restoration and walking', () async {
    final h = DragHarness()..dragGate = Completer<bool>();
    h.install();
    final service = DesktopWindowService();
    final walking = <bool>[];
    final operation = service.dragToWalk(
      reducedMotion: false,
      onStep: (_, moving) => walking.add(moving),
    );
    await h.dragStarted.future;
    expect(h.opacity, 0.4);
    service.cancelMovement();
    h.dragGate!.complete(true);
    await operation;
    expect(h.moves, isEmpty);
    expect(h.opacities, [0.4, 1.0]);
    expect(h.physical, h.destination);
    expect(service.anchor, h.destination);
    expect(walking, isEmpty);
  });

  test(
    'Native Escape cancellation skips walking and restores full opacity',
    () async {
      final h = DragHarness()
        ..destination = const Offset(400, 200)
        ..dragGate = Completer<bool>();
      h.install();
      final service = DesktopWindowService();
      final operation = service.dragToWalk(reducedMotion: false);
      await h.dragStarted.future;
      h.dragGate!.complete(false);
      await operation;
      expect(h.moves, isEmpty);
      expect(h.physical, const Offset(400, 200));
      expect(service.anchor, h.physical);
      expect(h.opacity, 1);
    },
  );

  test(
    'A native position exception after hiding always restores full opacity',
    () async {
      final h = DragHarness()..failPosition = true;
      h.install();
      final service = DesktopWindowService();
      await expectLater(
        service.dragToWalk(reducedMotion: false),
        throwsA(isA<PlatformException>()),
      );
      expect(h.opacities, [0.4, 0.0, 1.0]);
      expect(h.opacity, 1);
      expect(h.physical, h.destination);
    },
  );

  test('Reduced motion keeps the direct drop without preview, return trip, or walk frames', () async {
    final h = DragHarness()..install();
    final service = DesktopWindowService();
    final walking = <bool>[];
    await service.dragToWalk(
      reducedMotion: true,
      onStep: (_, moving) => walking.add(moving),
    );
    expect(h.moves, isEmpty);
    expect(h.opacities, everyElement(1.0));
    expect(h.physical, h.destination);
    expect(service.anchor, h.destination);
    expect(walking, isEmpty);
  });
  test('An old native runner retains ordinary dragging and reports that walking needs a full restart', () async {
    final h = DragHarness()..nativeWalkingSupported = false;
    h.install();
    var unavailable = false;
    final desktop = DesktopWindowService();
    try {
      await desktop.dragToWalk(
        reducedMotion: false,
        onNativeUnavailable: () => unavailable = true,
      );
      expect(unavailable, isTrue);
      expect(h.physical, h.destination);
      expect(h.moves, isEmpty);
      expect(h.opacity, 1);
      expect(desktop.anchor, h.destination);
    } finally {
      DragHarness.uninstall();
    }
  });
}
