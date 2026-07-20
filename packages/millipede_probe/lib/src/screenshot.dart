import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'gesture_driver.dart' show MilliActionException;

/// Captures the root render view as a base64 PNG.
///
/// Uses the debug layer tree, which exists in debug builds (the only place
/// the probe is active) but not in profile/release.
class ScreenshotCapture {
  Future<String> capturePngBase64() async {
    final view = RendererBinding.instance.renderViews.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) {
      throw MilliActionException('screenshot_unavailable',
          'Root layer not available — screenshots require a debug build.');
    }
    // The root layer paints in PHYSICAL pixels — the RenderView applies the
    // devicePixelRatio transform inside the layer tree. Capturing `view.size`
    // (logical) would grab only the top-left logical-sized region: a zoomed
    // crop of the corner. Capture the full physical extent instead.
    final image =
        await layer.toImage(Offset.zero & view.flutterView.physicalSize);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw MilliActionException(
            'screenshot_unavailable', 'PNG encoding returned null.');
      }
      return base64Encode(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }
}
