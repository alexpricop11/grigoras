import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;

import '../models/app_data.dart';
import '../repositories/local_repository.dart';
import '../services/productivity_services.dart';
import '../services/alarm_wake_service.dart';
import '../services/windows_access.dart';

class AppController extends ChangeNotifier {
  AppController(
    this.repository, {
    DateTime Function()? clock,
    this.windows,
    this.alarmWake,
  }) : clock = clock ?? DateTime.now;
  final LocalRepository repository;
  final AlarmWakeService? alarmWake;
  String? alarmScheduleError;
  final DateTime Function() clock;
  final WindowsAccess? windows;
  final alarms = AlarmService();
  final focusService = FocusService();
  AppData data = AppData();
  String? error, summary;
  bool loaded = false, blocked = false, idle = false;
  WindowsState? pointer;
  DateTime? celebration, fedUntil;
  late DateTime greetingUntil;
  Timer? timer, pointerTimer;
  int _sequence = 0;
  bool _disposed = false, _ticking = false;
  bool closing = false;
  Future<void>? _loading;
  Future<bool>? _closeOperation;
  Completer<void>? _tickDone;
  DateTime? _lastAlarmCheck;
  String id() =>
      '${clock().microsecondsSinceEpoch}-${_sequence++}-${Random.secure().nextInt(0x7fffffff)}';
  Future<void> load({bool runTimer = true}) {
    return _loading = _load(runTimer: runTimer);
  }

  Future<void> _load({required bool runTimer}) async {
    greetingUntil = clock().add(const Duration(seconds: 5));
    try {
      data = await repository.load();
      if (data.focus != null) {
        focusService.tick(data.focus, clock());
        data.focus!.paused = true;
        data.focus!.recovery = true;
      }
      error = repository.warning;
      alarms.check(data, clock());
      _lastAlarmCheck = clock();
      await save();
    } catch (e) {
      error = '$e';
      blocked = true;
    }
    loaded = true;
    if (_disposed) return;
    notifyListeners();
    if (runTimer) {
      timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
      if (windows != null) {
        pointerTimer = Timer.periodic(
          const Duration(milliseconds: 100),
          (_) => _samplePointer(),
        );
      }
    }
  }

  void feed() {
    if (_disposed || closing) return;
    idle = false;
    fedUntil = clock().add(const Duration(seconds: 30));
    notifyListeners();
  }

  Future<bool> save() async {
    if (closing) return false;
    return _saveSnapshot();
  }

  Future<bool> _saveSnapshot() async {
    if (blocked) return false;
    try {
      final snapshot = AppData.fromJson(data.toJson());
      await repository.save(snapshot);
      await _syncAlarmSnapshot(snapshot);
      if (error?.startsWith('Salvarea a eșuat') ?? false) {
        error = null;
        if (!_disposed) notifyListeners();
      }
      return true;
    } catch (e) {
      error = 'Salvarea a eșuat: $e';
      if (!_disposed) notifyListeners();
      return false;
    }
  }

  Future<void> syncScheduledAlarms() async {
    if (blocked) return;
    await _syncAlarmSnapshot(AppData.fromJson(data.toJson()));
  }

  Future<void> _syncAlarmSnapshot(AppData snapshot) async {
    if (alarmWake == null) return;
    final previous = alarmScheduleError;
    try {
      await alarmWake!.sync(snapshot);
      alarmScheduleError = null;
    } catch (e) {
      alarmScheduleError = e is MissingPluginException
          ? 'Alarmele cu aplicația închisă necesită repornirea completă a versiunii actualizate.'
          : 'Windows nu a putut programa alarmele cu aplicația închisă. Până la remediere, lasă Grigoraș deschis.';
    }
    if (!_disposed && previous != alarmScheduleError) notifyListeners();
  }

  /// Freeze changes before queuing the final snapshot behind existing writes.
  Future<bool> prepareToClose() {
    if (_closeOperation != null) return _closeOperation!;
    closing = true;
    final operation = _finishClose();
    _closeOperation = operation;
    if (!_disposed) notifyListeners();
    return operation;
  }

  Future<bool> _finishClose() async {
    await _loading;
    await _tickDone?.future;
    final saved = blocked || await _saveSnapshot();
    if (!saved) cancelClose();
    return saved;
  }

  void cancelClose() {
    closing = false;
    _closeOperation = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> changed() async {
    if (closing || blocked) return;
    alarms.check(data, clock());
    notifyListeners();
    await save();
  }

  Task? task(String id) {
    for (final t in data.tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<Task> filtered(String query, {bool? done}) =>
      data.tasks
          .where(
            (t) =>
                (done == null || t.done == done) &&
                '${t.title} ${t.description}'.toLowerCase().contains(
                  query.toLowerCase(),
                ),
          )
          .toList()
        ..sort(compareTasks);

  int compareTasks(Task a, Task b) {
    if (a.done != b.done) return a.done ? 1 : -1;
    if (a.done) {
      final completed = b.completed!.compareTo(a.completed!);
      if (completed != 0) return completed;
    }
    DateTime? attention(Task t) {
      final alarm = t.alarmHandled ? null : t.alarm;
      if (t.due == null) return alarm;
      if (alarm == null) return t.due;
      return alarm.isBefore(t.due!) ? alarm : t.due;
    }

    final first = attention(a), second = attention(b);
    if (first != null && second == null) return -1;
    if (first == null && second != null) return 1;
    if (first != null && second != null) {
      final date = first.compareTo(second);
      if (date != 0) return date;
    }
    final priority = b.priority.compareTo(a.priority);
    return priority != 0 ? priority : a.id.compareTo(b.id);
  }

  bool today(DateTime? d) {
    if (d == null) return false;
    final a = d.toLocal(), b = clock().toLocal();
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool isOverdue(Task t) =>
      !t.done && t.due != null && t.due!.isBefore(clock());
  List<Task> get overdue =>
      data.tasks.where(isOverdue).toList()..sort(compareTasks);
  List<Task> get upcomingToday =>
      data.tasks.where((t) => !t.done && today(t.due) && !isOverdue(t)).toList()
        ..sort(compareTasks);
  List<Task> get completedDaily =>
      daily.where((t) => t.done).toList()..sort(compareTasks);
  List<Task> get daily =>
      data.tasks.where((t) => today(t.due) || today(t.completed)).toList();
  int get dailyDone => daily.where((t) => t.done).length;
  Task? get nextAlarm {
    final list =
        data.tasks
            .where((t) => !t.done && !t.alarmHandled && t.alarm != null)
            .toList()
          ..sort((a, b) => a.alarm!.compareTo(b.alarm!));
    return list.isEmpty ? null : list.first;
  }

  Future<void> putTask(Task t) async {
    if (closing || blocked) return;
    t.title = t.title.trim();
    if (t.title.isEmpty) throw ArgumentError('Titlul este obligatoriu');
    final i = data.tasks.indexWhere((x) => x.id == t.id);
    if (i >= 0 && data.tasks[i].alarm != t.alarm) {
      t.alarmHandled = false;
    }
    if (i < 0) {
      data.tasks.add(t);
    } else {
      data.tasks[i] = t;
    }
    await changed();
  }

  Future<void> complete(Task requested) async {
    if (closing || blocked) return;
    final t = task(requested.id);
    if (t == null) return;
    if (t.done) {
      t.completed = null;
      await changed();
      return;
    }
    t.completed = clock().toUtc();
    t.alarmHandled = true;
    celebration = clock().add(const Duration(seconds: 4));
    if (t.repeat != Repeat.none && t.nextId == null) {
      final base = (t.due ?? t.alarm ?? clock()).toLocal();
      final days = t.repeat == Repeat.daily ? 1 : 7;
      var next = DateTime(
        base.year,
        base.month,
        base.day + days,
        base.hour,
        base.minute,
        base.second,
        base.millisecond,
        base.microsecond,
      );
      while (!next.isAfter(clock())) {
        next = DateTime(
          next.year,
          next.month,
          next.day + days,
          next.hour,
          next.minute,
          next.second,
          next.millisecond,
          next.microsecond,
        );
      }
      final shift = next.toUtc().difference(base.toUtc());
      final n = Task(
        id: id(),
        title: t.title,
        description: t.description,
        priority: t.priority,
        repeat: t.repeat,
        due: t.due?.add(shift),
        alarm: t.alarm?.add(shift),
      );
      t.nextId = n.id;
      data.tasks.add(n);
    }
    if (data.focus?.taskId == t.id) data.focus = null;
    await changed();
  }

  Future<void> deleteTask(Task t) async {
    if (closing || blocked) return;
    data.tasks.removeWhere((current) => current.id == t.id);
    if (data.focus?.taskId == t.id) data.focus = null;
    await changed();
  }

  Future<void> dismiss(Task requested) async {
    if (closing || blocked) return;
    final t = task(requested.id);
    if (t == null || t.done) return;
    t.alarmHandled = true;
    await changed();
  }

  Future<void> snooze(Task requested) async {
    if (closing || blocked) return;
    final t = task(requested.id);
    if (t == null || t.done) return;
    t.alarm = clock().add(const Duration(minutes: 10)).toUtc();
    t.alarmHandled = false;
    await changed();
  }

  Future<void> putNote(Note n) async {
    if (closing || blocked) return;
    if (n.title.trim().isEmpty) throw ArgumentError('Titlul este obligatoriu');
    final i = data.notes.indexWhere((x) => x.id == n.id);
    if (i < 0) {
      data.notes.add(n);
    } else {
      data.notes[i] = n;
    }
    await changed();
  }

  Task fromNote(Note n) =>
      Task(id: id(), title: n.title, description: n.content);
  Future<void> deleteNote(Note n) async {
    if (closing || blocked) return;
    data.notes.removeWhere((current) => current.id == n.id);
    await changed();
  }

  Future<void> startFocus(Task t, {bool isBreak = false}) async {
    if (closing || blocked) return;
    if (data.focus != null ||
        task(t.id) == null ||
        (task(t.id)!.done && !isBreak)) {
      return;
    }
    data.focus = FocusSession(
      t.id,
      remaining: isBreak ? 300 : 1500,
      isBreak: isBreak,
      end: clock().add(Duration(seconds: isBreak ? 300 : 1500)).toUtc(),
    );
    await changed();
  }

  Future<void> pauseFocus() async {
    if (closing || blocked) return;
    final s = data.focus;
    if (s == null || s.remaining <= 0) return;
    if (s.paused) {
      s.recovery = false;
      s.paused = false;
      s.end = clock().add(Duration(seconds: s.remaining)).toUtc();
    } else {
      focusService.tick(s, clock());
      s.paused = true;
    }
    await changed();
  }

  Future<void> finishFocus({
    bool completeTask = false,
    bool takeBreak = false,
  }) async {
    if (closing || blocked) return;
    final s = data.focus;
    if (s == null || s.remaining > 0 || s.isBreak) return;
    final t = task(s.taskId);
    if (completeTask && t != null && !t.done) {
      await complete(t);
      return;
    }
    data.focus = takeBreak && t != null
        ? FocusSession(
            t.id,
            remaining: 300,
            isBreak: true,
            end: clock().add(const Duration(minutes: 5)).toUtc(),
          )
        : null;
    await changed();
  }

  Future<void> stopFocus() async {
    if (closing || blocked) return;
    data.focus = null;
    await changed();
  }

  Future<void> tick() async {
    if (_disposed || _ticking || closing || blocked) return;
    _ticking = true;
    final done = Completer<void>();
    _tickDone = done;
    try {
      var persist = focusService.tick(data.focus, clock());
      if (_lastAlarmCheck == null ||
          clock().isBefore(_lastAlarmCheck!) ||
          clock().difference(_lastAlarmCheck!) >= const Duration(seconds: 30)) {
        persist = alarms.check(data, clock()) || persist;
        _lastAlarmCheck = clock();
      }
      try {
        pointer = await windows?.read();
        final nextIdle = (pointer?.idleSeconds ?? 0) >= 300;
        if (idle && !nextIdle) {
          final alarmDate = nextAlarm?.alarm?.toLocal();
          final alarmTime = alarmDate == null
              ? ''
              : ' • ${alarmDate.day.toString().padLeft(2, '0')}.${alarmDate.month.toString().padLeft(2, '0')}.${alarmDate.year} ${alarmDate.hour.toString().padLeft(2, '0')}:${alarmDate.minute.toString().padLeft(2, '0')}';
          summary =
              'Astăzi: $dailyDone/${daily.length} finalizate. Următoarea alarmă: ${nextAlarm?.title ?? 'niciuna'}$alarmTime';
        }
        idle = nextIdle;
      } catch (_) {
        /* The native channel is unavailable on other platforms. */
      }
      if (!_disposed) notifyListeners();
      if (persist && !closing) await save();
    } finally {
      _ticking = false;
      _tickDone = null;
      done.complete();
    }
  }

  Future<void> _samplePointer() async {
    if (_disposed || closing) return;
    try {
      final p = await windows?.read();
      if (p != null && (pointer?.x != p.x || pointer?.y != p.y)) {
        pointer = p;
        if (!_disposed) notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    timer?.cancel();
    pointerTimer?.cancel();
    super.dispose();
  }
}
