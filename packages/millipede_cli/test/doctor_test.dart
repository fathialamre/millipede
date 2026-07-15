import 'package:millipede_cli/src/doctor.dart';
import 'package:test/test.dart';

// ---------------------------------------------------------------------------
// Shared fixtures
// ---------------------------------------------------------------------------

const _flutterPath = '/Users/dev/flutter/bin/flutter';

const _goodPubspec = '''
name: my_flutter_app
version: 1.0.0

dependencies:
  flutter:
    sdk: flutter

dev_dependencies:
  millipede_probe:
    path: ../millipede_probe
''';

const _goodMain = '''
import 'package:millipede_probe/millipede_probe.dart';
import 'package:flutter/material.dart';

void main() {
  MilliProbe.install();
  runApp(const MyApp());
}
''';

final _oneDevice = <Map<String, Object?>>[
  {
    'id': 'device-1',
    'name': 'iPhone 15 Pro',
    'platform': 'ios',
    'emulator': true,
    'supported': true,
  },
];

List<DoctorCheck> _run({
  String? flutterPath = _flutterPath,
  List<Map<String, Object?>>? devices,
  String projectPath = '/Users/dev/my_app',
  bool projectExists = true,
  String? pubspecContent = _goodPubspec,
  String? mainDartContent = _goodMain,
  String version = '0.2.0',
}) =>
    runDoctorChecks(
      flutterPath: flutterPath,
      devices: devices ?? _oneDevice,
      projectPath: projectPath,
      projectExists: projectExists,
      pubspecContent: pubspecContent,
      mainDartContent: mainDartContent,
      version: version,
    );

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('runDoctorChecks', () {
    // ---- all-good ----------------------------------------------------------

    test('all-good: returns exactly 5 checks, all passing', () {
      final checks = _run();
      expect(checks, hasLength(5));
      for (final c in checks) {
        expect(c.ok, isTrue, reason: '${c.name} should pass');
      }
    });

    test('check names are in spec order', () {
      final names = _run().map((c) => c.name).toList();
      expect(names, [
        'flutter binary',
        'devices available',
        'project',
        'flutter app',
        'probe installed',
      ]);
    });

    // ---- flutter binary (check 0) -----------------------------------------

    test('flutter binary: ok=true includes resolved path in detail', () {
      final c = _run()[0];
      expect(c.ok, isTrue);
      expect(c.detail, contains(_flutterPath));
    });

    test('flutter binary: ok=false when flutterPath is null', () {
      final c = _run(flutterPath: null)[0];
      expect(c.ok, isFalse);
      expect(c.detail, contains('not found'));
      expect(c.detail, contains('--flutter-bin'));
    });

    // ---- devices available (check 1) ---------------------------------------

    test('devices available: ok=true includes count and name in detail', () {
      final c = _run()[1];
      expect(c.ok, isTrue);
      expect(c.detail, contains('1 device(s)'));
      expect(c.detail, contains('iPhone 15 Pro'));
    });

    test('devices available: ok=false when devices list is empty', () {
      final c = _run(devices: [])[1];
      expect(c.ok, isFalse);
      expect(c.detail, contains('none'));
      expect(c.detail, contains('simulator'));
    });

    test('devices available: multiple device names all appear in detail', () {
      final twoDevices = <Map<String, Object?>>[
        {'id': 'a', 'name': 'iPhone 15', 'platform': 'ios', 'emulator': true, 'supported': true},
        {'id': 'b', 'name': 'Pixel 7', 'platform': 'android', 'emulator': false, 'supported': true},
      ];
      final c = _run(devices: twoDevices)[1];
      expect(c.ok, isTrue);
      expect(c.detail, contains('2 device(s)'));
      expect(c.detail, contains('iPhone 15'));
      expect(c.detail, contains('Pixel 7'));
    });

    // ---- project (check 2) -------------------------------------------------

    test('project: ok=true includes project path in detail', () {
      final c = _run()[2];
      expect(c.ok, isTrue);
      expect(c.detail, contains('/Users/dev/my_app'));
    });

    test('project: ok=false when projectExists is false', () {
      final c = _run(projectExists: false, pubspecContent: null)[2];
      expect(c.ok, isFalse);
      expect(c.detail, contains('not found'));
    });

    test('project: ok=false when pubspecContent is null (unreadable)', () {
      final c = _run(projectExists: true, pubspecContent: null)[2];
      expect(c.ok, isFalse);
    });

    // ---- flutter app (check 3) ---------------------------------------------

    test('flutter app: ok=true when pubspec contains "flutter:"', () {
      final c = _run()[3];
      expect(c.ok, isTrue);
    });

    test('flutter app: ok=false when pubspec has no flutter: section', () {
      const dartOnlyPubspec = '''
name: my_dart_package
version: 1.0.0
dev_dependencies:
  millipede_probe:
    path: ../millipede_probe
''';
      final c = _run(pubspecContent: dartOnlyPubspec)[3];
      expect(c.ok, isFalse);
    });

    test('flutter app: ok=false when pubspecContent is null', () {
      final c = _run(projectExists: false, pubspecContent: null)[3];
      expect(c.ok, isFalse);
    });

    // ---- probe installed (check 4) -----------------------------------------

    test('probe installed: ok=true when both dep and install call present', () {
      final c = _run()[4];
      expect(c.ok, isTrue);
    });

    test('probe installed: ok=false, detail mentions MilliProbe.install when dep present but call missing', () {
      const mainWithoutInstall = '''
import 'package:flutter/material.dart';
void main() { runApp(const MyApp()); }
''';
      final c = _run(mainDartContent: mainWithoutInstall)[4];
      expect(c.ok, isFalse);
      expect(c.detail, contains('MilliProbe.install'));
    });

    test('probe installed: ok=false, detail suggests millipede init when neither dep nor call present', () {
      const plainPubspec = '''
name: my_flutter_app
version: 1.0.0
dependencies:
  flutter:
    sdk: flutter
''';
      const plainMain = 'void main() { runApp(MyApp()); }';
      final c = _run(pubspecContent: plainPubspec, mainDartContent: plainMain)[4];
      expect(c.ok, isFalse);
      expect(c.detail, contains('millipede init'));
    });

    test('probe installed: ok=false, detail mentions dev_dependency when dep absent but install call present', () {
      const pubspecNoDep = '''
name: my_flutter_app
version: 1.0.0
dependencies:
  flutter:
    sdk: flutter
''';
      final c = _run(pubspecContent: pubspecNoDep, mainDartContent: _goodMain)[4];
      expect(c.ok, isFalse);
      expect(c.detail, contains('dev_dependency'));
    });

    test('probe installed: ok=false when pubspecContent is null', () {
      final c = _run(projectExists: false, pubspecContent: null, mainDartContent: null)[4];
      expect(c.ok, isFalse);
    });

    // ---- combined scenario: no flutter + no devices ------------------------

    test('no flutter + no devices: checks 0 and 1 fail, rest can pass', () {
      final checks = _run(flutterPath: null, devices: []);
      expect(checks[0].ok, isFalse);
      expect(checks[1].ok, isFalse);
      expect(checks[2].ok, isTrue);
      expect(checks[3].ok, isTrue);
      expect(checks[4].ok, isTrue);
    });
  });
}
