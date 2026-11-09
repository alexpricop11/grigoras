import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Restricts the compact native window to visible content. The mascot uses an
/// alpha silhouette with a small motion margin, rather than its transparent box.
class CompactInputRegion extends SingleChildRenderObjectWidget {
  const CompactInputRegion({
    super.key,
    required this.active,
    required super.child,
    this.mascotKey,
    this.feedKey,
    this.mascotAsset,
  });
  final bool Function() active;
  final GlobalKey? mascotKey;
  final GlobalKey? feedKey;
  final String? mascotAsset;
  static const channel = MethodChannel('grigoras/windows');
  static int generation = 0;
  static Future<void> reset() async {
    generation++;
    try {
      await channel.invokeMethod<void>('inputRegion');
    } on MissingPluginException {
      // Hot reload can leave an older Windows runner alive. Keep its controls
      // usable; native click-through becomes available after a full relaunch.
    }
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _InputRegionRender(
    active,
    mascotKey: mascotKey,
    feedKey: feedKey,
    mascotAsset: mascotAsset,
  );
  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _InputRegionRender)
      ..active = active
      ..mascotKey = mascotKey
      ..feedKey = feedKey
      ..mascotAsset = mascotAsset;
    renderObject.markNeedsPaint();
  }
}

class _AlphaMask {
  const _AlphaMask(this.width, this.height, this.rows);
  final int width, height;
  final List<Rect> rows;
  static final Map<String, Future<_AlphaMask?>> _cache = {};

  static Future<_AlphaMask?> load(String asset, Size displaySize) {
    final key =
        '$asset:${displaySize.width.round()}x${displaySize.height.round()}';
    return _cache.putIfAbsent(key, () async {
      ui.ImmutableBuffer? buffer;
      ui.ImageDescriptor? descriptor;
      ui.Codec? codec;
      ui.Image? image;
      try {
        final bytes = await rootBundle.load(asset);
        buffer = await ui.ImmutableBuffer.fromUint8List(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        final scale = math.min(
          displaySize.width / descriptor.width,
          displaySize.height / descriptor.height,
        );
        final width = math.max(1, (descriptor.width * scale).round());
        final height = math.max(1, (descriptor.height * scale).round());
        codec = await descriptor.instantiateCodec(
          targetWidth: width,
          targetHeight: height,
        );
        image = (await codec.getNextFrame()).image;
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (rgba == null) return null;
        final pixels = rgba.buffer.asUint8List(
          rgba.offsetInBytes,
          rgba.lengthInBytes,
        );
        final rows = <Rect>[];
        // A single span per scanline keeps the native region small. Internal
        // transparent holes remain interactive; the outer silhouette is tight.
        for (var y = 0; y < height; y++) {
          var left = width, right = -1;
          for (var x = 0; x < width; x++) {
            if (pixels[(y * width + x) * 4 + 3] > 8) {
              if (x < left) left = x;
              right = x;
            }
          }
          if (right >= left) {
            rows.add(
              Rect.fromLTRB(
                left.toDouble(),
                y.toDouble(),
                (right + 1).toDouble(),
                (y + 1).toDouble(),
              ),
            );
          }
        }
        return rows.isEmpty ? null : _AlphaMask(width, height, rows);
      } catch (_) {
        return null; // Keep the whole mascot clickable if decoding is unavailable.
      } finally {
        image?.dispose();
        codec?.dispose();
        descriptor?.dispose();
        buffer?.dispose();
      }
    });
  }
}

class _InputRegionRender extends RenderProxyBox {
  _InputRegionRender(
    this.active, {
    this.mascotKey,
    this.feedKey,
    this.mascotAsset,
  });
  bool Function() active;
  GlobalKey? mascotKey, feedKey;
  String? mascotAsset;
  bool scheduled = false;
  String? previous, maskKey;
  _AlphaMask? mask;

  Rect? bounds(GlobalKey? key) {
    final object = key?.currentContext?.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize) {
      return null;
    }
    return object.localToGlobal(Offset.zero) & object.size;
  }

  void loadMask(Rect? mascot) {
    final asset = mascotAsset;
    if (mascot == null || asset == null || mascot.isEmpty) return;
    final key = '$asset:${mascot.width.round()}x${mascot.height.round()}';
    if (key == maskKey) return;
    maskKey = key;
    mask = null;
    _AlphaMask.load(asset, mascot.size).then((loaded) {
      if (!attached || key != maskKey) return;
      mask = loaded;
      markNeedsPaint();
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (scheduled || !active()) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      scheduled = false;
      if (!attached || !active() || child is! RenderFlex) return;
      final flex = child! as RenderFlex;
      final rectangles = <List<double>>[];
      void add(Rect rect) =>
          rectangles.add([rect.left, rect.top, rect.right, rect.bottom]);
      final mascot = bounds(mascotKey);
      loadMask(mascot);
      final alpha = mask;
      var replacedMascotStack = false;
      RenderBox? item = flex.firstChild;
      while (item != null) {
        if (item.hasSize && item.size.width > 0 && item.size.height > 0) {
          final rect = item.localToGlobal(Offset.zero) & item.size;
          // The direct Stack child contains both the mascot and feed button.
          // Other Column children (alarm, summary, greeting) keep their own bounds.
          if (alpha != null && mascot != null && rect.contains(mascot.center)) {
            replacedMascotStack = true;
          } else {
            add(rect.inflate(6));
          }
        }
        item = (item.parentData! as FlexParentData).nextSibling;
      }
      if (replacedMascotStack && alpha != null && mascot != null) {
        // Match MascotImage's BoxFit.contain + Alignment.bottomCenter. The mask
        // has logical-pixel resolution. A 6px horizontal / 18px vertical margin
        // preserves the existing 14px celebration hop and subtle idle movement.
        final origin = Offset(
          mascot.left + (mascot.width - alpha.width) / 2,
          mascot.bottom - alpha.height,
        );
        for (final row in alpha.rows) {
          final r = row.shift(origin);
          add(
            Rect.fromLTRB(r.left - 6, r.top - 18, r.right + 6, r.bottom + 18),
          );
        }
        final feed = bounds(feedKey);
        if (feed != null) add(feed.inflate(6));
      }
      final signature =
          '${CompactInputRegion.generation}:${WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio}:$rectangles';
      if (signature == previous) return;
      try {
        await CompactInputRegion.channel.invokeMethod<void>(
          'inputRegion',
          rectangles,
        );
        previous = signature;
      } on PlatformException {
        previous = null;
      } on MissingPluginException {
        // Widget tests and non-Windows builds have no native window.
      }
    });
  }
}
