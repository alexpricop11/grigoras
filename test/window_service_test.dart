import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/services/desktop_window_service.dart';

void main() {
  test(
    'Window clamp respects negative monitor origins and small work areas',
    () {
      const work = Rect.fromLTWH(-1920, 0, 1920, 1040);
      final fit = DesktopWindowService.fit(
        const Rect.fromLTWH(-100, -200, 740, 720),
        work,
      );
      expect(fit, const Rect.fromLTWH(-740, 0, 740, 720));
      final small = DesktopWindowService.fit(
        const Rect.fromLTWH(1800, 900, 740, 720),
        const Rect.fromLTWH(0, 0, 640, 480),
      );
      expect(small, const Rect.fromLTWH(0, 0, 640, 480));
    },
  );
}
