import '../models/app_data.dart';

class AlarmService {
  bool check(AppData data, DateTime now) {
    final old = data.queue.join(',');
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
          ..sort((a, b) {
            final time = a.alarm!.compareTo(b.alarm!);
            return time == 0 ? a.id.compareTo(b.id) : time;
          });
    data.queue = [];
    for (final t in due) {
      if (!data.queue.contains(t.id)) data.queue.add(t.id);
    }
    return old != data.queue.join(',');
  }
}

class FocusService {
  bool tick(FocusSession? s, DateTime now) {
    if (s == null || s.paused || s.end == null) return false;
    final left = s.end!.difference(now).inMicroseconds;
    // Keep the final fraction of a second visible until the actual deadline.
    s.remaining = left <= 0 ? 0 : (left + 999999) ~/ 1000000;
    if (s.remaining == 0) {
      s.paused = true;
      return true;
    }
    return false;
  }
}
