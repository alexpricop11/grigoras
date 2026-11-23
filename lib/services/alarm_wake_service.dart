import 'package:flutter/services.dart';

import '../models/app_data.dart';

/// Keeps one native wake task aligned with the next unhandled future alarm.
/// Calling sync never changes the application's data or alarm queue.
class AlarmWakeService {
  AlarmWakeService({
    Future<void> Function(DateTime? alarm)? scheduleNative,
    DateTime Function()? clock,
    this.onError,
  }) : scheduleNative = scheduleNative ?? _scheduleNative,
       clock = clock ?? DateTime.now;

  static const channel = MethodChannel('grigoras/windows');
  final Future<void> Function(DateTime? alarm) scheduleNative;
  final DateTime Function() clock;
  final void Function(Object error)? onError;
  Future<void> _tail = Future<void>.value();
  int _revision = 0;
  bool _hasSuccessfulSchedule = false;
  DateTime? _lastScheduled;
  Object? _lastError;

  Object? get lastError => _lastError;

  /// Drains queued operations. Errors belong to the individual sync futures and
  /// do not prevent subsequent updates from reaching the native scheduler.
  Future<void> get settled => _tail;

  static Future<void> _scheduleNative(DateTime? alarm) =>
      channel.invokeMethod<void>(
        'scheduleAlarmWake',
        alarm?.toUtc().toIso8601String(),
      );

  Future<void> sync(AppData data) {
    final revision = ++_revision;
    final now = clock();
    // Snapshot values rather than retaining mutable Task/AppData references.
    final candidates =
        data.tasks
            .where(
              (task) => !task.done && !task.alarmHandled && task.alarm != null,
            )
            .map((task) => task.alarm!.toUtc())
            .where((alarm) => alarm.isAfter(now))
            .toList()
          ..sort();
    final operation = _tail.then((_) async {
      if (revision != _revision) return;
      // A native call may have delayed this snapshot until its first alarm
      // became overdue. Never register an immediate restart loop on close.
      final currentTime = clock();
      DateTime? next;
      for (final alarm in candidates) {
        if (alarm.isAfter(currentTime)) {
          next = alarm;
          break;
        }
      }
      if (_hasSuccessfulSchedule && next == _lastScheduled) return;
      try {
        await scheduleNative(next);
        _lastScheduled = next;
        _hasSuccessfulSchedule = true;
        _lastError = null;
      } catch (error) {
        // A failed native operation may have applied part of its work. Force a
        // retry even when the following snapshot matches an earlier success.
        _hasSuccessfulSchedule = false;
        _lastError = error;
        try {
          onError?.call(error);
        } catch (_) {
          // Reporting must not replace the scheduler's original failure.
        }
        rethrow;
      }
    });
    _tail = operation.catchError((Object _) {});
    return operation;
  }
}
