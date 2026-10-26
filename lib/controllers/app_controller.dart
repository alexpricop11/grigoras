import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/app_data.dart';
import '../repositories/local_repository.dart';
import '../services/productivity_services.dart';
import '../services/windows_access.dart';

class AppController extends ChangeNotifier {
  AppController(this.repository, {DateTime Function()? clock, this.windows})
    : clock = clock ?? DateTime.now;
  final LocalRepository repository;
  final DateTime Function() clock;
  final WindowsAccess? windows;
  final alarms = AlarmService();
  final focusService = FocusService();
  AppData data = AppData();
  String? error, summary;
  bool loaded = false, blocked = false, idle = false;
  WindowsState? pointer;
  DateTime? celebration;
  late DateTime greetingUntil;
  Timer? timer;
  int _sequence = 0, _ticks = 0;
  bool _disposed = false, _ticking = false;
  DateTime? _lastTick;
  String id() =>
      '${clock().microsecondsSinceEpoch}-${_sequence++}-${Random.secure().nextInt(0x7fffffff)}';
  Future<void> load({bool runTimer = true}) async {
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
    }
  }

  Future<bool> save() async {
    if (blocked) return false;
    try {
      await repository.save(data);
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

  Future<void> changed() async {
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

  List<Task> filtered(String query, {bool? done}) => data.tasks
      .where(
        (t) =>
            (done == null || t.done == done) &&
            '${t.title} ${t.description}'.toLowerCase().contains(
              query.toLowerCase(),
            ),
      )
      .toList();
  bool today(DateTime? d) {
    if (d == null) return false;
    final a = d.toLocal(), b = clock().toLocal();
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool isOverdue(Task t) =>
      !t.done && t.due != null && t.due!.isBefore(clock());
  List<Task> get overdue => data.tasks.where(isOverdue).toList();
  List<Task> get upcomingToday =>
      data.tasks.where((t) => today(t.due) && !isOverdue(t)).toList();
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
    t.title = t.title.trim();
    if (t.title.isEmpty) throw ArgumentError('Titlul este obligatoriu');
    final i = data.tasks.indexWhere((x) => x.id == t.id);
    if (i < 0) {
      data.tasks.add(t);
    } else {
      data.tasks[i] = t;
    }
    await changed();
  }

  Future<void> complete(Task t) async {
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
      );
      while (!next.isAfter(clock())) {
        next = DateTime(
          next.year,
          next.month,
          next.day + days,
          next.hour,
          next.minute,
          next.second,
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
    data.tasks.remove(t);
    if (data.focus?.taskId == t.id) data.focus = null;
    await changed();
  }

  Future<void> dismiss(Task t) async {
    t.alarmHandled = true;
    await changed();
  }

  Future<void> snooze(Task t) async {
    t.alarm = clock().add(const Duration(minutes: 10)).toUtc();
    t.alarmHandled = false;
    await changed();
  }

  Future<void> putNote(Note n) async {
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
    data.notes.remove(n);
    await changed();
  }

  Future<void> startFocus(Task t, {bool isBreak = false}) async {
    if (data.focus != null) return;
    data.focus = FocusSession(
      t.id,
      remaining: isBreak ? 300 : 1500,
      isBreak: isBreak,
      end: clock().add(Duration(seconds: isBreak ? 300 : 1500)).toUtc(),
    );
    await changed();
  }

  Future<void> pauseFocus() async {
    final s = data.focus;
    if (s == null) return;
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

  Future<void> stopFocus() async {
    data.focus = null;
    await changed();
  }

  Future<void> tick() async {
    if (_disposed || _ticking) return;
    _ticking = true;
    var persist = focusService.tick(data.focus, clock());
    if (_ticks++ % 30 == 0 ||
        (_lastTick != null && clock().difference(_lastTick!).inSeconds > 30)) {
      persist = alarms.check(data, clock()) || persist;
    }
    _lastTick = clock();
    try {
      pointer = await windows?.read();
      final nextIdle = (pointer?.idleSeconds ?? 0) >= 300;
      if (idle && !nextIdle) {
        summary =
            'Astăzi: $dailyDone/${daily.length} finalizate. Următoarea alarmă: ${nextAlarm?.title ?? 'niciuna'}${nextAlarm?.alarm == null ? '' : ' • ${nextAlarm!.alarm!.toLocal()}'}';
      }
      idle = nextIdle;
    } catch (_) {
      /* The native channel is unavailable on other platforms. */
    }
    if (!_disposed) notifyListeners();
    if (persist) await save();
    _ticking = false;
  }

  @override
  void dispose() {
    _disposed = true;
    timer?.cancel();
    super.dispose();
  }
}
