import '../models/app_data.dart';

class AlarmService {
  bool check(AppData data, DateTime now) {
    final old = data.queue.join(',');
    data.queue.removeWhere(
      (id) => !data.tasks.any(
        (t) =>
            t.id == id &&
            !t.done &&
            !t.alarmHandled &&
            t.alarm != null &&
            !t.alarm!.isAfter(now),
      ),
    );
    final due =
        data.tasks
            .where(
              (t) =>
                  !t.done &&
                  !t.alarmHandled &&
                  t.alarm != null &&
                  !t.alarm!.isAfter(now),
            )
            .toList()
          ..sort((a, b) => a.alarm!.compareTo(b.alarm!));
    for (final t in due) {
      if (!data.queue.contains(t.id)) data.queue.add(t.id);
    }
    return old != data.queue.join(',');
  }
}

class FocusService {
  bool tick(FocusSession? s, DateTime now) {
    if (s == null || s.paused || s.end == null) return false;
    final left = s.end!.difference(now).inSeconds;
    s.remaining = left < 0 ? 0 : left;
    if (s.remaining == 0) {
      s.paused = true;
      return true;
    }
    return false;
  }
}
