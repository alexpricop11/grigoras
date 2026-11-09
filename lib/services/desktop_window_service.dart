import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'mascot_walk_service.dart';
import 'windows_access.dart';

/// One native window, always constrained to the selected monitor's work area.
class DesktopWindowService {
  Offset? anchor;
  bool notice = false;
  int _moveGeneration = 0;
  MascotWalkService? _walker;
  Object? _dragOwner;
  Future<void> _nativePositionTail = Future.value();
  void cancelMovement() {
    _moveGeneration++;
    _walker?.cancel();
  }

  Future<void> stopMovement() async {
    cancelMovement();
    final walker = _walker;
    await walker?.settled;
    await _nativePositionTail;
    if (walker != null) {
      anchor = await windowManager.getPosition();
      if (identical(_walker, walker)) _walker = null;
    }
  }

  /// Dragging selects a physical screen destination. The translucent preview
  /// returns to its origin before the mascot walks there. Physical coordinates
  /// avoid mixing logical origins across monitors with different DPI.
  Future<void> dragToWalk({
    required bool reducedMotion,
    void Function(Offset direction, bool walking)? onStep,
    void Function(bool)? onPreviewChanged,
    void Function()? onNativeUnavailable,
  }) async {
    if (_dragOwner != null) return;
    final owner = Object();
    _dragOwner = owner;
    onPreviewChanged?.call(true);
    final generation = ++_moveGeneration;
    final channel = NativeWindowsAccess.channel;
    Future<Map<String, dynamic>> geometry() async =>
        (await channel.invokeMapMethod<String, dynamic>('walkGeometry'))!;
    Offset position(Map<String, dynamic> g) =>
        Offset((g['x'] as num).toDouble(), (g['y'] as num).toDouble());
    Future<void> move(Offset p) {
      final operation = _nativePositionTail.then((_) async {
        if (generation != _moveGeneration) return;
        await channel.invokeMethod<void>('setWalkPosition', [p.dx, p.dy]);
      });
      _nativePositionTail = operation.catchError((Object _) {});
      return operation;
    }

    try {
      _walker?.cancel();
      await _walker?.settled;
      await _nativePositionTail;
      if (generation != _moveGeneration) return;
      final start = await geometry();
      final from = position(start);
      await windowManager.setOpacity(reducedMotion ? 1 : 0.4);
      final dragged =
          await channel.invokeMethod<bool>('dragForDestination') ?? false;
      final end = await geometry();
      final target = position(end);
      if (!dragged ||
          generation != _moveGeneration ||
          notice ||
          reducedMotion ||
          (target - from).distance < 8) {
        anchor = await windowManager.getPosition();
        return;
      }
      await windowManager.setOpacity(0);
      await move(from);
      await windowManager.setOpacity(1);
      if (generation != _moveGeneration) return;
      final walker = MascotWalkService(
        setPosition: move,
        readPosition: () async => position(await geometry()),
        workAreas: () async => ((await geometry())['areas'] as List).map((raw) {
          final r = raw as List;
          return Rect.fromLTRB(
            (r[0] as num).toDouble(),
            (r[1] as num).toDouble(),
            (r[2] as num).toDouble(),
            (r[3] as num).toDouble(),
          );
        }).toList(),
      );
      _walker = walker;
      if (identical(_dragOwner, owner)) _dragOwner = null;
      onPreviewChanged?.call(false);
      await walker.walk(
        from,
        target,
        Size(
          (start['width'] as num).toDouble(),
          (start['height'] as num).toDouble(),
        ),
        onStep: onStep,
      );
      if (generation == _moveGeneration) {
        anchor = await windowManager.getPosition();
        if (identical(_walker, walker)) _walker = null;
      }
    } on MissingPluginException {
      // Hot reload can update Dart while the old Windows executable remains
      // alive. Its existing window_manager drag still works; native walking
      // becomes available only after rebuilding and relaunching the runner.
      if (generation == _moveGeneration) {
        onNativeUnavailable?.call();
        await windowManager.setOpacity(1);
        await windowManager.startDragging();
        anchor = await windowManager.getPosition();
      }
    } finally {
      if (identical(_dragOwner, owner)) _dragOwner = null;
      if (generation == _moveGeneration || _dragOwner == null) {
        await windowManager.setOpacity(1);
      }
      onPreviewChanged?.call(false);
    }
  }

  Future<void> _tail = Future.value();
  static Rect fit(Rect desired, Rect workArea) {
    final width = math.min(desired.width, workArea.width);
    final height = math.min(desired.height, workArea.height);
    return Rect.fromLTWH(
      desired.left.clamp(workArea.left, workArea.right - width),
      desired.top.clamp(workArea.top, workArea.bottom - height),
      width,
      height,
    );
  }

  Future<void> initialize() async {
    anchor = await windowManager.getPosition();
  }

  Future<void> show({required bool panel, required bool notification}) {
    cancelMovement();
    final operation = _tail.then((_) async {
      final walker = _walker;
      await walker?.settled;
      await _nativePositionTail;
      if (walker != null && !notice) {
        anchor = await windowManager.getPosition();
        if (identical(_walker, walker)) _walker = null;
      }
      await _show(panel: panel, notification: notification);
    });
    _tail = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _show({required bool panel, required bool notification}) async {
    anchor ??= await windowManager.getPosition();
    final displays = await screenRetriever.getAllDisplays();
    final areas = displays.map((d) {
      final p = d.visiblePosition ?? Offset.zero, s = d.visibleSize ?? d.size;
      return p & s;
    }).toList();
    final work = areas.firstWhere(
      (a) => a.contains(anchor! + const Offset(140, 160)),
      orElse: () => areas.first,
    );
    final size = panel
        ? const Size(420, 580)
        : notification
        ? const Size(380, 580)
        : const Size(280, 320);
    final origin = panel
        ? anchor!
        : notification
        ? anchor! - const Offset(80, 260)
        : anchor!;
    final bounds = fit(origin & size, work);
    await windowManager.setSize(bounds.size);
    await windowManager.setPosition(bounds.topLeft);
    notice = notification && !panel;
    if (!panel && !notification) anchor = bounds.topLeft;
  }

  Future<void> drag() async {
    await windowManager.startDragging();
    final p = await windowManager.getPosition();
    anchor = notice ? p + const Offset(80, 260) : p;
  }
}
