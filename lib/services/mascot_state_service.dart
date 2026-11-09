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
    if (fed) return MascotMood.happy;
    if (greeting) return MascotMood.hello;
    if (idle) return MascotMood.bored;
    if (allDone) return MascotMood.happy;
    return cursor;
  }
}
