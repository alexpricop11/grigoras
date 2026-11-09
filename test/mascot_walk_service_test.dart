import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/services/mascot_walk_service.dart';

void main() {
  test(
    'Walking advances smoothly at 240 px/s and reads the final native position',
    () async {
      var now = DateTime.utc(2026, 11, 9);
      var position = Offset.zero;
      final positions = <Offset>[];
      final states = <bool>[];
      final walker = MascotWalkService(
        setPosition: (value) async {
          position = value;
          positions.add(value);
        },
        readPosition: () async => position,
        workAreas: () async => [const Rect.fromLTWH(0, 0, 1000, 800)],
        frameDelay: (duration) async => now = now.add(duration),
        clock: () => now,
      );
      final result = await walker.walk(
        Offset.zero,
        const Offset(240, 0),
        const Size(100, 100),
        onStep: (_, walking) => states.add(walking),
      );
      expect(result.completed, true);
      expect(result.position, const Offset(240, 0));
      expect(positions.length, greaterThan(40));
      expect(positions.first.dx, closeTo(3.84, 0.01));
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i].dx, greaterThanOrEqualTo(positions[i - 1].dx));
        expect(positions[i].dx - positions[i - 1].dx, lessThanOrEqualTo(3.85));
      }
      expect(states.first, true);
      expect(states.last, false);
    },
  );

  test('Clamps destinations and intermediate frames to monitor work areas, including negative origins and gaps', () async {
    var now = DateTime.utc(2026, 11, 9);
    var position = const Offset(-800, 100);
    final areas = [
      const Rect.fromLTWH(-1000, 0, 600, 700),
      const Rect.fromLTWH(200, 0, 800, 700),
    ];
    final positions = <Offset>[];
    final walker = MascotWalkService(
      setPosition: (value) async {
        position = value;
        positions.add(value);
      },
      readPosition: () async => position,
      workAreas: () async => areas,
      frameDelay: (duration) async => now = now.add(duration),
      clock: () => now,
    );
    final result = await walker.walk(
      position,
      const Offset(2000, 900),
      const Size(100, 100),
    );
    expect(result.position, const Offset(900, 600));
    expect(result.completed, true);
    for (final point in positions) {
      expect(
        areas.any(
          (area) =>
              area.contains(point) &&
              point.dx + 100 <= area.right &&
              point.dy + 100 <= area.bottom,
        ),
        true,
      );
    }
  });

  test('Reduced motion and a zero-distance drop perform one direct write without waiting', () async {
    var position = const Offset(20, 20);
    var writes = 0;
    var delays = 0;
    final walker = MascotWalkService(
      setPosition: (value) async {
        position = value;
        writes++;
      },
      readPosition: () async => position,
      workAreas: () async => [const Rect.fromLTWH(0, 0, 800, 600)],
      frameDelay: (_) async {
        delays++;
      },
    );
    expect(
      (await walker.walk(
        position,
        const Offset(200, 200),
        const Size(100, 100),
        reducedMotion: true,
      )).completed,
      true,
    );
    expect(position, const Offset(200, 200));
    expect(
      (await walker.walk(position, position, const Size(100, 100))).completed,
      true,
    );
    expect(writes, 2);
    expect(delays, 0);
  });

  test('Cancel during a delayed frame prevents all subsequent writes and native reads', () async {
    final frame = Completer<void>();
    var writes = 0;
    var reads = 0;
    final walker = MascotWalkService(
      setPosition: (_) async {
        writes++;
      },
      readPosition: () async {
        reads++;
        return Offset.zero;
      },
      workAreas: () async => [const Rect.fromLTWH(0, 0, 800, 600)],
      frameDelay: (_) => frame.future,
    );
    final operation = walker.walk(
      Offset.zero,
      const Offset(200, 0),
      const Size(100, 100),
    );
    await Future<void>.delayed(Duration.zero);
    walker.cancel();
    await walker.settled;
    frame.complete();
    final result = await operation;
    expect(result.completed, false);
    expect(writes, 0);
    expect(reads, 0);
  });

  test('Replacement walks serialize native writes and an old walk cannot stop the new animation', () async {
    final nativeWrite = Completer<void>();
    var now = DateTime.utc(2026, 11, 9);
    var position = Offset.zero;
    var activeWrites = 0;
    var maxWrites = 0;
    var calls = 0;
    final oldStates = <bool>[];
    final newStates = <bool>[];
    final walker = MascotWalkService(
      setPosition: (value) async {
        activeWrites++;
        maxWrites = activeWrites > maxWrites ? activeWrites : maxWrites;
        calls++;
        if (calls == 1) await nativeWrite.future;
        position = value;
        activeWrites--;
      },
      readPosition: () async => position,
      workAreas: () async => [const Rect.fromLTWH(0, 0, 1000, 800)],
      frameDelay: (duration) async => now = now.add(duration),
      clock: () => now,
    );
    final old = walker.walk(
      position,
      const Offset(300, 0),
      const Size(100, 100),
      onStep: (_, active) => oldStates.add(active),
    );
    await Future<void>.delayed(Duration.zero);
    walker.cancel();
    final next = walker.walk(
      position,
      const Offset(500, 0),
      const Size(100, 100),
      reducedMotion: true,
      onStep: (_, active) => newStates.add(active),
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    nativeWrite.complete();
    expect((await old).completed, false);
    expect((await next).position, const Offset(500, 0));
    await walker.settled;
    expect(maxWrites, 1);
    expect(oldStates, [true]);
    expect(newStates, [false]);
  });
}
