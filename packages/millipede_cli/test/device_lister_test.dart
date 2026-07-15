import 'dart:io';

import 'package:millipede_cli/src/device_lister.dart';
import 'package:test/test.dart';

void main() {
  test('list() returns 2 mapped records from fake_devices fixture', () async {
    final lister = DeviceLister(
      executable: Platform.resolvedExecutable,
      baseArgs: ['run', 'test/fixtures/fake_devices.dart'],
    );
    final devices = await lister.list();
    expect(devices, hasLength(2));

    final sim = devices[0];
    expect(sim['id'], 'A1B2C3D4-1234-5678-ABCD-0123456789AB');
    expect(sim['name'], 'iPhone 15 Pro Simulator');
    expect(sim['platform'], 'ios');
    expect(sim['emulator'], isTrue);
    expect(sim['supported'], isTrue);

    final physical = devices[1];
    expect(physical['id'], 'physical-device-001');
    expect(physical['name'], 'iPhone 13');
    expect(physical['platform'], 'ios');
    expect(physical['emulator'], isFalse);
    expect(physical['supported'], isTrue);
  });

  test('list() returns [] on garbage stdout (no throw)', () async {
    // Use a dart one-liner that prints non-JSON.
    final lister = DeviceLister(
      executable: Platform.resolvedExecutable,
      baseArgs: ['-e', 'print("this is not json");'],
    );
    final devices = await lister.list();
    expect(devices, isEmpty);
  });

  test('list() returns [] on non-zero exit (no throw)', () async {
    // Exit with code 1.
    final lister = DeviceLister(
      executable: Platform.resolvedExecutable,
      baseArgs: ['-e', 'import "dart:io"; exit(1);'],
    );
    final devices = await lister.list();
    expect(devices, isEmpty);
  });

  test('DeviceLister.flutter sets correct base args', () {
    final lister = DeviceLister.flutter('/path/to/flutter');
    expect(lister.executable, '/path/to/flutter');
    expect(lister.baseArgs, ['devices', '--machine']);
  });
}
