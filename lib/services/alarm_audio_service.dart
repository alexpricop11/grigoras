import 'dart:async';

/// Serializes playback so a slow start cannot outlive dismissal or mute.
class AlarmAudioService {
  AlarmAudioService({
    required this.startLoop,
    required this.stop,
    required this.playOnce,
    this.onError,
  });
  final Future<void> Function() startLoop, stop, playOnce;
  final void Function(Object)? onError;
  String? _desired;
  bool _disposed = false;
  Future<void> _tail = Future.value();
  Future<void> get settled => _tail;

  void _enqueue(Future<void> Function() action) {
    _tail = _tail.then((_) => action()).catchError((Object error) {
      onError?.call(error);
    });
  }

  void sync(String? taskId, {required bool enabled}) {
    if (_disposed) return;
    final next = enabled ? taskId : null;
    if (next == _desired) return;
    _desired = next;
    _enqueue(() async {
      if (next != _desired || _disposed) return;
      if (next == null) {
        await stop();
      } else {
        await startLoop();
      }
    });
  }

  void notification() {
    if (_disposed || _desired != null) return;
    _enqueue(() async {
      if (!_disposed && _desired == null) await playOnce();
    });
  }

  Future<void> dispose() {
    if (_disposed) return _tail;
    _disposed = true;
    _desired = null;
    _enqueue(stop);
    return _tail;
  }
}
