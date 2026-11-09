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
    MascotMood? periodicMood,
  }) {
    if (alarm) return MascotMood.thinking;
    if (celebration) return MascotMood.taskDone;
    if (focus) return MascotMood.thinking;
    if (greeting) return MascotMood.hello;
    if (idle) return MascotMood.bored;
    if (allDone) return MascotMood.happy;
    if (periodicMood != null) return periodicMood;
    return cursor;
  }
}
