import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:millipede_cli/src/device_lister.dart';
import 'package:millipede_cli/src/mcp_server.dart';
import 'package:millipede_cli/src/tools.dart';
import 'package:millipede_cli/src/vm_bridge.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

class _FakeVmService implements VmService {
  final calls = <(String, Map<String, String>)>[];
  Map<String, Object?> nextJson = {'ok': true};

  @override
  Future<VM> getVM() async =>
      VM(isolates: [IsolateRef(id: 'isolates/main', name: 'main')]);

  @override
  Future<Response> callServiceExtension(String method,
      {String? isolateId, Map<String, dynamic>? args}) async {
    calls.add((method, Map<String, String>.from(args ?? {})));
    return Response()..json = Map.of(nextJson);
  }

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

(MilliSession, _FakeVmService) _session() {
  final fake = _FakeVmService();
  return (
    MilliSession(
      runner: AppRunner(
          executable: Platform.resolvedExecutable,
          baseArgs: ['run', 'test/fixtures/fake_flutter.dart']),
      bridge: VmBridge(connector: (_) async => fake),
      projectPath: Directory.current.path,
      deviceLister: DeviceLister(
          executable: Platform.resolvedExecutable,
          baseArgs: ['run', 'test/fixtures/fake_devices.dart']),
    ),
    fake,
  );
}

McpTool _tool(MilliSession s, String name) =>
    buildTools(s).firstWhere((t) => t.name == name);

void main() {
  test('exposes exactly the 16 tools in order', () {
    final (session, _) = _session();
    expect(buildTools(session).map((t) => t.name).toList(), [
      'list_devices',
      'boot',
      'stop',
      'snapshot',
      'tap',
      'type',
      'scroll',
      'long_press',
      'double_tap',
      'swipe',
      'drag',
      'pinch',
      'wait_for_route',
      'get_logs',
      'get_network',
      'screenshot',
    ]);
  });

  test('list_devices returns a devices list', () async {
    final (session, _) = _session();
    final result = await _tool(session, 'list_devices').handler({});
    expect(result.isError, isFalse);
    final text = result.content.single['text']! as String;
    // The result is JSON-encoded in content[0]['text']; verify it has 'devices'.
    expect(text, contains('"devices"'));
    expect(text, contains('"emulator"'));
  });

  test('boot runs the app, connects the bridge, and pings the probe',
      () async {
    final (session, fake) = _session();
    final result = await _tool(session, 'boot').handler({});
    expect(result.isError, isFalse);
    expect(fake.calls.single.$1, 'ext.millipede.ping');
    expect(session.bridge.connected, isTrue);
    await _tool(session, 'stop').handler({});
    expect(session.bridge.connected, isFalse);
  });

  test('action tools forward string params to callExt', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.calls.clear();

    await _tool(session, 'tap').handler({'id': 'm3'});
    await _tool(session, 'type').handler({'id': 'm2', 'text': 'hi'});
    await _tool(session, 'scroll').handler({'id': 'm8', 'dy': 250});
    await _tool(session, 'wait_for_route').handler({'timeout_ms': 5000});
    await _tool(session, 'get_logs').handler({'limit': 10});
    await _tool(session, 'get_network').handler({});
    await _tool(session, 'snapshot').handler({});

    // Dart Map.== is reference-equality, so we compare methods and args
    // separately: expect on individual maps uses deep-equality.
    expect(fake.calls.map((c) => c.$1).toList(), [
      'ext.millipede.tap',
      'ext.millipede.type',
      'ext.millipede.scroll',
      'ext.millipede.waitForRoute',
      'ext.millipede.logs',
      'ext.millipede.network',
      'ext.millipede.snapshot',
    ]);
    expect(fake.calls[0].$2, {'id': 'm3'});
    expect(fake.calls[1].$2, {'id': 'm2', 'text': 'hi'});
    expect(fake.calls[2].$2, {'id': 'm8', 'dy': '250'});
    expect(fake.calls[3].$2, {'timeoutMs': '5000'});
    expect(fake.calls[4].$2, {'limit': '10'});
    expect(fake.calls[5].$2, {'limit': '30'});
    expect(fake.calls[6].$2, <String, String>{});
    await _tool(session, 'stop').handler({});
  });

  test('long_press forwards id + holdMs to callExt', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.calls.clear();
    await _tool(session, 'long_press').handler({'id': 'm3'});
    expect(fake.calls.single.$1, 'ext.millipede.longPress');
    expect(fake.calls.single.$2, {'id': 'm3', 'holdMs': '600'});
    await _tool(session, 'stop').handler({});
  });

  test('double_tap forwards id to callExt', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.calls.clear();
    await _tool(session, 'double_tap').handler({'id': 'm4'});
    expect(fake.calls.single.$1, 'ext.millipede.doubleTap');
    expect(fake.calls.single.$2, {'id': 'm4'});
    await _tool(session, 'stop').handler({});
  });

  test('swipe forwards id + direction + distance to callExt', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.calls.clear();
    await _tool(session, 'swipe').handler({'id': 'm5', 'direction': 'left'});
    expect(fake.calls.single.$1, 'ext.millipede.swipe');
    expect(fake.calls.single.$2,
        {'id': 'm5', 'direction': 'left', 'distance': '200'});
    await _tool(session, 'stop').handler({});
  });

  test('drag forwards id + toId + holdMs to callExt', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.calls.clear();
    await _tool(session, 'drag').handler({'id': 'm1', 'to_id': 'm7', 'hold_ms': 600});
    expect(fake.calls.single.$1, 'ext.millipede.drag');
    expect(fake.calls.single.$2, {'id': 'm1', 'toId': 'm7', 'holdMs': '600'});
    await _tool(session, 'stop').handler({});
  });

  test('pinch forwards id + scale to callExt', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.calls.clear();
    await _tool(session, 'pinch').handler({'id': 'm2', 'scale': 0.5});
    expect(fake.calls.single.$1, 'ext.millipede.pinch');
    expect(fake.calls.single.$2, {'id': 'm2', 'scale': '0.5'});
    await _tool(session, 'stop').handler({});
  });

  test('screenshot returns MCP image content', () async {
    final (session, fake) = _session();
    await _tool(session, 'boot').handler({});
    fake.nextJson = {'png': 'aGVsbG8='};
    final result = await _tool(session, 'screenshot').handler({});
    expect(result.content.single['type'], 'image');
    expect(result.content.single['data'], 'aGVsbG8=');
    await _tool(session, 'stop').handler({});
  });

  test('snapshot before boot is a friendly isError through McpServer',
      () async {
    final (session, _) = _session();
    final server =
        McpServer(name: 'm', version: '0', tools: buildTools(session));
    final line = await server.handleLine(
        '{"jsonrpc":"2.0","id":1,"method":"tools/call",'
        '"params":{"name":"snapshot","arguments":{}}}');
    expect(line, contains('"isError":true'));
    expect(line, contains('boot'));
  });

  test('tools report app_terminated after the process dies', () async {
    final (session, _) = _session();
    await _tool(session, 'boot').handler({});
    // Kill only the process; leave the bridge "connected".
    await session.runner.stop();
    final result = await _tool(session, 'snapshot').handler({});
    final text = result.content.single['text']! as String;
    expect(text, contains('app_terminated'));
  });
}
