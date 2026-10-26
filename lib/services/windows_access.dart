import 'package:flutter/services.dart';

class WindowsState {
  const WindowsState(
    this.x,
    this.y,
    this.idleSeconds, {
    this.localX,
    this.localY,
  });
  final double x, y;
  final double? localX, localY;
  final int idleSeconds;
}

abstract class WindowsAccess {
  Future<WindowsState> read();
}

class NativeWindowsAccess implements WindowsAccess {
  static const channel = MethodChannel('grigoras/windows');
  @override
  Future<WindowsState> read() async {
    final m = await channel.invokeMapMethod<String, dynamic>('state');
    return WindowsState(
      (m!['x'] as num).toDouble(),
      (m['y'] as num).toDouble(),
      m['idle'] as int,
      localX: (m['localX'] as num?)?.toDouble(),
      localY: (m['localY'] as num?)?.toDouble(),
    );
  }
}
