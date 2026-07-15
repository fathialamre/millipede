import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:millipede_cli/src/cli.dart';
import 'package:millipede_cli/src/device_lister.dart';
import 'package:millipede_cli/src/flutter_bin.dart';
import 'package:millipede_cli/src/mcp_server.dart';
import 'package:millipede_cli/src/tools.dart';
import 'package:millipede_cli/src/vm_bridge.dart';

String _flag(List<String> argv, String name, String fallback) {
  final index = argv.indexOf(name);
  return index >= 0 && index + 1 < argv.length ? argv[index + 1] : fallback;
}

/// Tries `which flutter` on PATH; returns the trimmed path or null.
String? _whichFlutter() {
  try {
    final result = Process.runSync('which', ['flutter']);
    if (result.exitCode == 0) {
      final path = (result.stdout as String).trim();
      if (path.isNotEmpty) return path;
    }
  } catch (_) {
    // `which` may not exist on some systems.
  }
  return null;
}

Future<void> main(List<String> argv) async {
  final (command, rest) = parseArgs(argv);

  switch (command) {
    case MilliCommand.help:
      stdout.write(helpText);
      return;

    case MilliCommand.doctor:
      stderr.writeln('millipede: `doctor` is not available yet');
      exitCode = 1;
      return;

    case MilliCommand.init:
      stderr.writeln('millipede: `init` is not available yet');
      exitCode = 1;
      return;

    case MilliCommand.register:
      stderr.writeln('millipede: `register` is not available yet');
      exitCode = 1;
      return;

    case MilliCommand.serve:
      await _serve(rest);
  }
}

Future<void> _serve(List<String> argv) async {
  final projectPath = _flag(argv, '--project', Directory.current.path);
  final flutterBinFlag = _flag(argv, '--flutter-bin', '');
  final deviceId = _flag(argv, '--device', '');

  // Build candidate list in priority order.
  final home = Platform.environment['HOME'];
  final whichResult = _whichFlutter();
  final candidates = <String>[
    ?whichResult,
    if (home != null) '$home/development/flutter/bin/flutter',
    if (home != null) '$home/flutter/bin/flutter',
    '/opt/homebrew/bin/flutter',
    '/usr/local/bin/flutter',
  ];

  final resolved = FlutterBin.resolve(
    explicit: flutterBinFlag.isEmpty ? null : flutterBinFlag,
    candidates: candidates,
    exists: (p) => File(p).existsSync(),
  );

  final String flutterBin;
  if (resolved != null) {
    stderr.writeln('millipede: using flutter at $resolved');
    flutterBin = resolved;
  } else {
    stderr.writeln(
        'millipede: could not auto-detect flutter; pass --flutter-bin');
    flutterBin = 'flutter';
  }

  final session = MilliSession(
    runner: AppRunner.flutter(flutterBin),
    bridge: VmBridge(),
    projectPath: projectPath,
    deviceId: deviceId.isEmpty ? null : deviceId,
    deviceLister: DeviceLister.flutter(flutterBin),
  );
  final server = McpServer(
      name: 'millipede', version: '0.1.0', tools: buildTools(session));

  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final response = await server.handleLine(line);
    if (response != null) stdout.writeln(response);
  }

  // Client hung up — clean shutdown.
  await session.bridge.disconnect();
  await session.runner.stop();
}
