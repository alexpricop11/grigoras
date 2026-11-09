import 'dart:math' as math;
import 'dart:ui';

class MascotWalkResult {
  const MascotWalkResult(this.position, {required this.completed});
  final Offset position;
  final bool completed;
}

/// Moves a native mascot window while keeping each displayed position inside a
/// monitor's work area. Native writes stay serialized across replacement walks.
class MascotWalkService {
  MascotWalkService({
    required this.setPosition,
    required this.readPosition,
    required this.workAreas,
    Future<void> Function(Duration)? frameDelay,
    DateTime Function()? clock,
  }) : frameDelay = frameDelay ?? Future<void>.delayed,
       clock = clock ?? DateTime.now;

  final Future<void> Function(Offset) setPosition;
  final Future<Offset> Function() readPosition;
  final Future<List<Rect>> Function() workAreas;
  final Future<void> Function(Duration) frameDelay;
  final DateTime Function() clock;
  int _generation = 0;
  Future<void> _positionTail = Future<void>.value();
  Offset? _lastPosition;

  /// In-flight native calls cannot be interrupted. Await this after cancel()
  /// before handing the same window to native dragging or another owner.
  Future<void> get settled => _positionTail;

  void cancel() => _generation++;

  static Offset clampPosition(Offset point, Size size, List<Rect> areas) {
    if (areas.isEmpty) return point;
    Offset? nearest;
    var distance = double.infinity;
    for (final area in areas) {
      final maxX = area.right - math.min(size.width, area.width);
      final maxY = area.bottom - math.min(size.height, area.height);
      final candidate = Offset(
        point.dx.clamp(area.left, maxX),
        point.dy.clamp(area.top, maxY),
      );
      final delta = (candidate - point).distanceSquared;
      if (delta < distance) {
        distance = delta;
        nearest = candidate;
      }
    }
    return nearest!;
  }

  Future<bool> _move(Offset position, int generation) async {
    var moved = false;
    final operation = _positionTail.then((_) async {
      if (_generation != generation) return;
      await setPosition(position);
      _lastPosition = position;
      moved = _generation == generation;
    });
    _positionTail = operation.catchError((Object _) {});
    await operation;
    return moved;
  }

  Future<MascotWalkResult> walk(
    Offset from,
    Offset to,
    Size size, {
    bool reducedMotion = false,
    void Function(Offset direction, bool walking)? onStep,
  }) async {
    final generation = ++_generation;
    MascotWalkResult interrupted() =>
        MascotWalkResult(_lastPosition ?? from, completed: false);
    final areas = await workAreas();
    if (generation != _generation) return interrupted();
    if (areas.isEmpty) {
      return MascotWalkResult(await readPosition(), completed: false);
    }
    final target = clampPosition(to, size, areas);
    final delta = target - from;
    final distance = delta.distance;
    if (reducedMotion || distance < 0.5) {
      if (!await _move(target, generation)) return interrupted();
      if (generation != _generation) return interrupted();
      final position = await readPosition();
      if (generation != _generation) return interrupted();
      onStep?.call(Offset.zero, false);
      return MascotWalkResult(position, completed: true);
    }

    final durationMicros = (distance / 240 * 1000000).round().clamp(
      200000,
      5000000,
    );
    final started = clock();
    var previous = from;
    try {
      onStep?.call(delta / distance, true);
      while (generation == _generation) {
        await frameDelay(const Duration(milliseconds: 16));
        if (generation != _generation) return interrupted();
        final progress =
            (clock().difference(started).inMicroseconds / durationMicros).clamp(
              0.0,
              1.0,
            );
        final point = clampPosition(
          Offset.lerp(from, target, progress)!,
          size,
          areas,
        );
        if ((point - previous).distanceSquared > 0 || progress == 1) {
          if (!await _move(point, generation)) return interrupted();
          if (generation != _generation) return interrupted();
          final direction = point - previous;
          if (direction.distance > 0) {
            onStep?.call(direction / direction.distance, true);
          }
          previous = point;
        }
        if (progress == 1) {
          if (generation != _generation) return interrupted();
          final position = await readPosition();
          if (generation != _generation) return interrupted();
          return MascotWalkResult(position, completed: true);
        }
      }
      return interrupted();
    } finally {
      // A replaced walk must not stop the newer walk's animation.
      if (generation == _generation) onStep?.call(Offset.zero, false);
    }
  }
}
