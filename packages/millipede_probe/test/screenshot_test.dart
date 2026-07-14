import 'dart:convert';

import 'package:flutter/material.dart';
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
}
