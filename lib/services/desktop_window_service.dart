import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

/// One native window, always constrained to the selected monitor's work area.
class DesktopWindowService {
  Offset? anchor;
  bool notice = false;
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
    final operation = _tail.then(
      (_) => _show(panel: panel, notification: notification),
    );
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
