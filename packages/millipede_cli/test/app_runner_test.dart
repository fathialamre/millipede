import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:test/test.dart';

AppRunner _fake(String fixture) => AppRunner(
      executable: Platform.resolvedExecutable, // the dart binary
      baseArgs: ['run', 'test/fixtures/$fixture'],
    );

void main() {
  test('boot resolves wsUri and appId from machine events', () async {
    final runner = _fake('fake_flutter.dart');
    final result = await runner.boot(
        projectPath: Directory.current.path,
        timeout: const Duration(seconds: 60));
    expect(result.wsUri, 'ws://127.0.0.1:59999/abc=/ws');
    expect(result.appId, 'fake-1');
    expect(runner.isRunning, isTrue);
    await runner.stop();
    expect(runner.isRunning, isFalse);
  });

  test('boot throws BootException with stderr tail on process death',
      () async {
    final runner = _fake('fake_flutter_fail.dart');
    try {
      await runner.boot(
          projectPath: Directory.current.path,
          timeout: const Duration(seconds: 60));
      fail('expected BootException');
    } on BootException catch (e) {
      expect(e.message, contains('No supported devices connected.'));
    }
  });

  test('boot times out cleanly when events never arrive', () async {
    // fake_flutter_hang: reuse fail fixture pattern inline via `dart -e`-style
    // is not portable; instead use fake_flutter.dart but with an impossible
    // timeout to exercise the timeout path.
    final runner = _fake('fake_flutter.dart');
    try {
      await runner.boot(
          projectPath: Directory.current.path,
          timeout: const Duration(milliseconds: 1));
      fail('expected BootException');
    } on BootException catch (e) {
      expect(e.message, contains('Timed out'));
    }
    expect(runner.isRunning, isFalse);
  });
}
