import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/screenshot.dart';

void main() {
  testWidgets('captures the root view as a PNG', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: Text('shot me')))));
    final b64 = await tester.runAsync(
        () => ScreenshotCapture().capturePngBase64());
    final bytes = base64Decode(b64!);
    expect(bytes.length, greaterThan(100));
    // PNG magic number.
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });

  testWidgets('captures the full physical extent, not a logical crop',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: Text('shot me')))));
    final dims = await tester.runAsync(() async {
      final b64 = await ScreenshotCapture().capturePngBase64();
      final codec = await ui.instantiateImageCodec(base64Decode(b64));
      final frame = await codec.getNextFrame();
      return (frame.image.width, frame.image.height);
    });
    final view = RendererBinding.instance.renderViews.first;
    final phys = view.flutterView.physicalSize;
    // The PNG must be the physical resolution, not the logical layout size.
    expect(dims!.$1, phys.width.round());
    expect(dims.$2, phys.height.round());
    // Regression guard: the old code captured view.size (logical), which is
    // strictly smaller than physical whenever devicePixelRatio > 1
    // (flutter_test's default DPR is 3.0). A logical-size crop would fail here.
    expect(dims.$1, greaterThan(view.size.width.round()));
  });
}
