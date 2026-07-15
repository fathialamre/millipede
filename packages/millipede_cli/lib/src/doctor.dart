import 'dart:io';

import 'package:millipede_cli/src/device_lister.dart';
import 'package:millipede_cli/src/flutter_resolver.dart';
import 'package:millipede_cli/src/version.dart';

/// A single preflight check result.
class DoctorCheck {
  const DoctorCheck({
    required this.name,
    required this.ok,
    required this.detail,
  });

  final String name;
  final bool ok;
  final String detail;
}

/// Pure: given gathered inputs, produce the check results. No I/O here.
///
/// Returns exactly 5 [DoctorCheck] entries in this order:
///   0. flutter binary
///   1. devices available
///   2. project
///   3. flutter app
///   4. probe installed
List<DoctorCheck> runDoctorChecks({
  required String? flutterPath,
  required List<Map<String, Object?>> devices,
  required String projectPath,
  required bool projectExists,
  required String? pubspecContent,
  required String? mainDartContent,
}) {
  // 0. flutter binary
  final flutterDetail = flutterPath ?? 'not found — pass --flutter-bin';

  // 1. devices available
  final devicesOk = devices.isNotEmpty;
  final String devicesDetail;
  if (devicesOk) {
    final names =
        devices.map((d) => d['name'] as String? ?? '<unknown>').join(', ');
    devicesDetail = '${devices.length} device(s): $names';
  } else {
    devicesDetail = 'none — boot a simulator';
  }

  // 2. project
  final projectOk = projectExists && pubspecContent != null;
  final projectDetail = projectOk ? projectPath : 'not found';

  // 3. flutter app
  final isFlutterApp =
      pubspecContent != null && pubspecContent.contains('flutter:');
  final flutterAppDetail = isFlutterApp
      ? 'flutter dependency detected'
      : 'pubspec.yaml does not contain flutter:';

  // 4. probe installed
  final hasProbeDep =
      pubspecContent != null && pubspecContent.contains('millipede_probe');
  final hasProbeCall =
      mainDartContent != null && mainDartContent.contains('MilliProbe.install');
  final probeOk = hasProbeDep && hasProbeCall;
  final String probeDetail;
  if (probeOk) {
    probeDetail = 'probe detected';
  } else if (hasProbeDep) {
    // dep present but call missing
    probeDetail = 'missing MilliProbe.install() in main.dart';
  } else if (hasProbeCall) {
    // call present but dep missing
    probeDetail = 'missing dev_dependency millipede_probe in pubspec.yaml';
  } else {
    // nothing — suggest init
    probeDetail = 'run: millipede init <app>';
  }

  return [
    DoctorCheck(
        name: 'flutter binary', ok: flutterPath != null, detail: flutterDetail),
    DoctorCheck(
        name: 'devices available', ok: devicesOk, detail: devicesDetail),
    DoctorCheck(name: 'project', ok: projectOk, detail: projectDetail),
    DoctorCheck(name: 'flutter app', ok: isFlutterApp, detail: flutterAppDetail),
    DoctorCheck(name: 'probe installed', ok: probeOk, detail: probeDetail),
  ];
}

// ---------------------------------------------------------------------------
// Handler
// ---------------------------------------------------------------------------

String _flag(List<String> argv, String name, String fallback) {
  final index = argv.indexOf(name);
  return index >= 0 && index + 1 < argv.length ? argv[index + 1] : fallback;
}

/// Gathers environment data and prints a preflight report to stdout.
///
/// Returns 0 if all checks pass, 1 otherwise.
Future<int> runDoctor(List<String> argv) async {
  final projectPath = _flag(argv, '--project', Directory.current.path);
  final flutterBinFlag = _flag(argv, '--flutter-bin', '');

  // Resolve flutter binary.
  final resolution = resolveFlutterBinAuto(
    explicit: flutterBinFlag.isEmpty ? null : flutterBinFlag,
  );
  final flutterPath = resolution.path;

  // List devices (tolerate failures).
  List<Map<String, Object?>> devices;
  try {
    devices = await DeviceLister.flutter(flutterPath ?? 'flutter').list();
  } catch (_) {
    devices = [];
  }

  // Read project files.
  final pubspecFile = File('$projectPath/pubspec.yaml');
  final mainDartFile = File('$projectPath/lib/main.dart');
  final projectExists = pubspecFile.existsSync();
  final pubspecContent =
      projectExists ? pubspecFile.readAsStringSync() : null;
  final mainDartContent =
      mainDartFile.existsSync() ? mainDartFile.readAsStringSync() : null;

  final checks = runDoctorChecks(
    flutterPath: flutterPath,
    devices: devices,
    projectPath: projectPath,
    projectExists: projectExists,
    pubspecContent: pubspecContent,
    mainDartContent: mainDartContent,
  );

  stdout.writeln('millipede v$millipedeVersion — setup check');
  for (final check in checks) {
    final icon = check.ok ? '✓' : '✗';
    stdout.writeln('[$icon] ${check.name} — ${check.detail}');
  }

  final allOk = checks.every((c) => c.ok);
  final passCount = checks.where((c) => c.ok).length;
  stdout.writeln('');
  if (allOk) {
    stdout.writeln(
        'All $passCount checks passed. Ready to run: millipede serve.');
  } else {
    final failCount = checks.length - passCount;
    stdout.writeln(
        '$passCount/${checks.length} checks passed — $failCount issue(s) to fix.');
  }

  return allOk ? 0 : 1;
}
