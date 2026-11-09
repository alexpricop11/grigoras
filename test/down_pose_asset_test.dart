import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/widgets/grigoras_mascot.dart';

void main() {
  testWidgets(
    'Downward pose keeps both pale hands opaque and its exterior transparent',
    (tester) async {
      await tester.runAsync(() async {
        final asset = await rootBundle.load(MascotMood.down.asset);
        final codec = await ui.instantiateImageCodec(
          asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
        );
        final image = (await codec.getNextFrame()).image;
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int alpha(double x, double y) => data.getUint8(
            ((image.height * y).round() * image.width +
                        (image.width * x).round()) *
                    4 +
                3,
          );
          expect(
            alpha(365 / 455, 310 / 472),
            greaterThanOrEqualTo(240),
            reason: 'Right-side hand was accidentally erased during background removal.',
          );
          expect(alpha(115 / 455, 310 / 472), greaterThanOrEqualTo(240));
          expect(alpha(0, 0), 0);
        } finally {
          image.dispose();
          codec.dispose();
        }
      });
    },
  );
}
