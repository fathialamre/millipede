import 'dart:async';

import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart' as vm_io;

class ProbeMissingException implements Exception {
  @override
  String toString() =>
      'The millipede probe is not installed in this app. Add to pubspec.yaml:\n'
      '  dev_dependencies:\n'
      '    millipede_probe:\n'
      'and call MilliProbe.install() as the first line of main(), then add\n'
      'MilliProbe.routeObserver to MaterialApp.navigatorObservers.';
}

/// Connection to the running app's Dart VM service.
class VmBridge {
  VmBridge({Future<VmService> Function(String wsUri)? connector})
      : _connector = connector ?? _defaultConnector;

  static Future<VmService> _defaultConnector(String wsUri) =>
      vm_io.vmServiceConnectUri(wsUri);

  final Future<VmService> Function(String wsUri) _connector;

  VmService? _service;
  String? _isolateId;

  bool get connected => _service != null;

  Future<void> connect(String wsUri) async {
    final service = await _connector(wsUri);
    final vm = await service.getVM();
    final isolates = vm.isolates ?? [];
    if (isolates.isEmpty) {
      throw StateError('VM has no isolates — app not running?');
    }
    _isolateId = isolates.first.id;
    _service = service;
  }

  Future<Map<String, Object?>> callExt(String method,
      [Map<String, String> args = const {}]) async {
    final service = _service;
    if (service == null) {
      throw StateError('Not connected — boot the app first.');
    }
    Future<Map<String, Object?>> attempt() async {
      final response = await service.callServiceExtension(
        'ext.millipede.$method',
        isolateId: _isolateId,
        args: args,
      );
      return (response.json ?? {}).cast<String, Object?>();
    }

    try {
      return await attempt();
    } on RPCError catch (e) {
      if (e.code == -32601) throw ProbeMissingException();
      // Isolate likely replaced by a hot restart — re-resolve and retry once.
      final vm = await service.getVM();
      final isolates = vm.isolates ?? [];
      if (isolates.isEmpty) rethrow;
      _isolateId = isolates.first.id;
      return attempt();
    }
  }

  Future<void> disconnect() async {
    final service = _service;
    _service = null;
    _isolateId = null;
    await service?.dispose();
  }
}
