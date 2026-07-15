import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:millipede_cli/src/device_lister.dart';
import 'package:millipede_cli/src/mcp_server.dart';
import 'package:millipede_cli/src/tools.dart';
import 'package:millipede_cli/src/vm_bridge.dart';

String _flag(List<String> argv, String name, String fallback) {
  final index = argv.indexOf(name);
  return index >= 0 && index + 1 < argv.length ? argv[index + 1] : fallback;
}

Future<void> main(List<String> argv) async {
  final projectPath = _flag(argv, '--project', Directory.current.path);
  final flutterBin = _flag(argv, '--flutter-bin', 'flutter');
  final deviceId = _flag(argv, '--device', '');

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
