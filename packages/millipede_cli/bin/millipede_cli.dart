import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:millipede_cli/src/cli.dart';
import 'package:millipede_cli/src/dashboard/server.dart';
import 'package:millipede_cli/src/device_lister.dart';
import 'package:millipede_cli/src/doctor.dart';
import 'package:millipede_cli/src/flutter_resolver.dart';
import 'package:millipede_cli/src/init.dart';
import 'package:millipede_cli/src/mcp_server.dart';
import 'package:millipede_cli/src/register.dart';
import 'package:millipede_cli/src/session_recorder.dart';
import 'package:millipede_cli/src/tools.dart';
import 'package:millipede_cli/src/version.dart';
import 'package:millipede_cli/src/vm_bridge.dart';

String _flag(List<String> argv, String name, String fallback) {
  final index = argv.indexOf(name);
  return index >= 0 && index + 1 < argv.length ? argv[index + 1] : fallback;
}

Future<void> main(List<String> argv) async {
  final (command, rest) = parseArgs(argv);

  switch (command) {
    case MilliCommand.help:
      stdout.write(helpText);
      return;

    case MilliCommand.doctor:
      exitCode = await runDoctor(rest);
      return;

    case MilliCommand.init:
      exitCode = await runInit(rest);
      return;

    case MilliCommand.register:
      exitCode = await runRegister(rest);
      return;

    case MilliCommand.dashboard:
      exitCode = await runDashboard(rest);
      return;

    case MilliCommand.serve:
      await _serve(rest);
  }
}

Future<void> _serve(List<String> argv) async {
  final projectPath = _flag(argv, '--project', Directory.current.path);
  final flutterBinFlag = _flag(argv, '--flutter-bin', '');
  final deviceId = _flag(argv, '--device', '');

  final resolution = resolveFlutterBinAuto(
    explicit: flutterBinFlag.isEmpty ? null : flutterBinFlag,
  );

  final String flutterBin;
  if (resolution.detected) {
    stderr.writeln('millipede: using flutter at ${resolution.path}');
    flutterBin = resolution.path!;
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
  final recorder = SessionRecorder(
    sessionsRoot: '$projectPath/.millipede/sessions',
    appName: projectPath.split(Platform.pathSeparator).last,
    appPath: projectPath,
    deviceLabel: deviceId.isEmpty ? 'default device' : deviceId,
    enabled: Platform.environment['MILLIPEDE_RECORD'] != '0',
    capturePng: () async {
      final r = await session.bridge.callExt('screenshot');
      return r['png'] as String?;
    },
  );
  final server = McpServer(
    name: 'millipede',
    version: millipedeVersion,
    tools: recorder.wrap(buildTools(session)),
  );

  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final response = await server.handleLine(line);
    if (response != null) stdout.writeln(response);
  }

  // Client hung up — clean shutdown.
  await recorder.finish();
  await session.bridge.disconnect();
  await session.runner.stop();
}
