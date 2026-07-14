import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'run_event_parser.dart';

class BootResult {
  BootResult({required this.wsUri, required this.appId});

  final String wsUri;
  final String appId;
}

class BootException implements Exception {
  BootException(this.message);

  final String message;

  @override
  String toString() => 'BootException: $message';
}

/// Spawns and owns the `flutter run --debug --machine` process.
class AppRunner {
  AppRunner({required this.executable, required this.baseArgs});

  factory AppRunner.flutter(String flutterBin) => AppRunner(
      executable: flutterBin, baseArgs: ['run', '--debug', '--machine']);

  final String executable;
  final List<String> baseArgs;

  Process? _process;
  String? _appId;
  final List<String> _stderrTail = [];
  final List<String> _stdoutTail = [];

  bool get isRunning => _process != null;

  String get diagnosticsTail =>
      ['--- stderr ---', ..._stderrTail, '--- stdout ---', ..._stdoutTail]
          .join('\n');

  Future<BootResult> boot({
    required String projectPath,
    String? deviceId,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (_process != null) {
      throw BootException('An app is already running — call stop first.');
    }
    final args = [...baseArgs, if (deviceId != null) ...['-d', deviceId]];
    final process = await Process.start(executable, args,
        workingDirectory: projectPath);
    _process = process;

    final events = FlutterRunEvents();
    final ready = Completer<BootResult>();

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      _keepTail(_stdoutTail, line);
      events.feed(line);
      if (events.ready && !ready.isCompleted) {
        _appId = events.appId;
        ready.complete(
            BootResult(wsUri: events.wsUri!, appId: events.appId ?? ''));
      }
    });
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => _keepTail(_stderrTail, line));

    unawaited(process.exitCode.then((code) {
      if (!ready.isCompleted) {
        ready.completeError(BootException(
            'flutter run exited with code $code before the app was ready.\n'
            'stderr:\n${_stderrTail.join('\n')}\n'
            'stdout:\n${_stdoutTail.join('\n')}'));
      }
      _process = null;
    }));

    try {
      return await ready.future.timeout(timeout, onTimeout: () {
        throw BootException(
            'Timed out after ${timeout.inSeconds}s waiting for the app to '
            'start. Is a simulator booted? stdout tail:\n'
            '${_stdoutTail.join('\n')}');
      });
    } on BootException {
      process.kill(ProcessSignal.sigkill);
      _process = null;
      rethrow;
    }
  }

  Future<void> stop() async {
    final process = _process;
    if (process == null) return;
    if (_appId != null) {
      process.stdin.writeln(jsonEncode([
        {
          'id': 1,
          'method': 'app.stop',
          'params': {'appId': _appId}
        }
      ]));
      await process.stdin.flush();
    }
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
    }
    _process = null;
    _appId = null;
  }

  void _keepTail(List<String> tail, String line) {
    tail.add(line);
    if (tail.length > 50) tail.removeAt(0);
  }
}
