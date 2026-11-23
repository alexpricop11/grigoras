import '../widgets/grigoras_mascot.dart';

class MascotStateService {
  MascotMood resolve({
    required bool alarm,
    required bool celebration,
    required bool focus,
    required bool greeting,
    required bool idle,
    required bool allDone,
    MascotMood cursor = MascotMood.neutral,
    bool fed = false,
  }) {
    if (alarm) return MascotMood.thinking;
    if (celebration) return MascotMood.taskDone;
    if (focus) return MascotMood.thinking;
    // A stale cursor direction must not hide actual Windows inactivity.
    if (idle) return MascotMood.bored;
    // Looking toward the user remains responsive after feeding, on startup,
    // and after finishing the day. Only actionable states above lock a pose.
    if (cursor == MascotMood.left ||
        cursor == MascotMood.right ||
        cursor == MascotMood.up ||
        cursor == MascotMood.down) {
      return cursor;
    }
    if (fed) return MascotMood.happy;
    if (greeting) return MascotMood.hello;
    if (allDone) return MascotMood.happy;
    return cursor;
  }
}
