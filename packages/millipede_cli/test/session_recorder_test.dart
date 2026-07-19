import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/mcp_server.dart';
import 'package:millipede_cli/src/session_recorder.dart';
import 'package:test/test.dart';

SessionRecorder _rec(Directory tmp, {bool enabled = true}) => SessionRecorder(
      sessionsRoot: tmp.path,
      appName: 'demo_app',
      appPath: tmp.path,
      deviceLabel: 'iPhone 15 Sim',
      enabled: enabled,
      capturePng: () async => base64Encode(utf8.encode('PNGDATA')),
      gitCommit: () async => 'a3f19c2',
      clock: () => DateTime.utc(2026, 7, 19, 14, 32, 7),
    );

void main() {
  test('start writes meta.json with metadata', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp);
    await rec.start();

    expect(rec.isRecording, isTrue);
    final dir = Directory('${tmp.path}/20260719-143207');
    expect(dir.existsSync(), isTrue);
    final meta = jsonDecode(File('${dir.path}/meta.json').readAsStringSync())
        as Map<String, Object?>;
    expect(meta['app'], 'demo_app');
    expect(meta['device'], 'iPhone 15 Sim');
    expect(meta['gitCommit'], 'a3f19c2');
    expect(meta['startedAt'], isNotNull);
    await rec.finish();
  });

  test('record appends one JSON line per event', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp);
    await rec.start();
    await rec.record(
        tool: 'tap', args: {'id': 'm3'}, ok: true, elapsedMs: 42,
        payload: {'tapped': true}, shot: 'shots/000001.png', error: null);
    await rec.finish();

    final lines = File('${tmp.path}/20260719-143207/events.jsonl')
        .readAsLinesSync();
    expect(lines, hasLength(1));
    final e = jsonDecode(lines.single) as Map<String, Object?>;
    expect(e['seq'], 1);
    expect(e['tool'], 'tap');
    expect(e['args'], {'id': 'm3'});
    expect(e['shot'], 'shots/000001.png');
    expect(e['ok'], isTrue);
  });

  test('captureShot writes a png and returns its relative path', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp);
    await rec.start();
    final rel = await rec.captureShot(1);
    expect(rel, 'shots/000001.png');
    expect(File('${tmp.path}/20260719-143207/shots/000001.png').existsSync(),
        isTrue);
    await rec.finish();
  });

  test('recordVerdict and finish update meta.json', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp);
    await rec.start();
    await rec.recordVerdict('failed', '401 on POST /auth/login');
    await rec.finish();

    final meta = jsonDecode(File('${tmp.path}/20260719-143207/meta.json')
        .readAsStringSync()) as Map<String, Object?>;
    expect((meta['verdict'] as Map)['status'], 'failed');
    expect((meta['verdict'] as Map)['summary'], '401 on POST /auth/login');
    expect(meta['endedAt'], isNotNull);
  });

  test('colliding ids get a numeric suffix', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Directory('${tmp.path}/20260719-143207').createSync(recursive: true);
    final rec = _rec(tmp);
    await rec.start();
    expect(Directory('${tmp.path}/20260719-143207-2').existsSync(), isTrue);
    await rec.finish();
  });

  test('disabled recorder writes nothing', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp, enabled: false);
    await rec.start();
    await rec.record(
        tool: 'tap', args: {}, ok: true, elapsedMs: 1, payload: null,
        shot: null, error: null);
    expect(rec.isRecording, isFalse);
    expect(tmp.listSync(), isEmpty);
  });

  // ---- wrap() ----

  List<McpTool> _fakeTools() => [
        McpTool(
            name: 'boot',
            description: '',
            inputSchema: const {},
            handler: (_) async => McpToolResult.json({'booted': true})),
        McpTool(
            name: 'tap',
            description: '',
            inputSchema: const {},
            handler: (a) async => McpToolResult.json({'ok': true})),
        McpTool(
            name: 'stop',
            description: '',
            inputSchema: const {},
            handler: (_) async => McpToolResult.json({'stopped': true})),
      ];

  test('wrap records boot, gesture (with shot), and stop', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp);
    final tools = {for (final t in rec.wrap(_fakeTools())) t.name: t};

    await tools['boot']!.handler({});
    await tools['tap']!.handler({'id': 'm3'});
    await tools['stop']!.handler({});

    final dir = '${tmp.path}/20260719-143207';
    final events = File('$dir/events.jsonl')
        .readAsLinesSync()
        .map((l) => jsonDecode(l) as Map<String, Object?>)
        .toList();
    expect(events.map((e) => e['tool']), ['boot', 'tap', 'stop']);
    expect(events[1]['shot'], 'shots/000002.png'); // gesture screenshotted
    expect(events[0]['shot'], isNull); // boot is not a gesture
    expect(File('$dir/shots/000002.png').existsSync(), isTrue);
  });

  test('wrap injects note_result which records a verdict', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp);
    final tools = {for (final t in rec.wrap(_fakeTools())) t.name: t};
    expect(tools.containsKey('note_result'), isTrue);

    await tools['boot']!.handler({});
    final res =
        await tools['note_result']!.handler({'status': 'passed', 'summary': 'ok'});
    expect(res.payload, {'recorded': true});
    await tools['stop']!.handler({});

    final meta = jsonDecode(
        File('${tmp.path}/20260719-143207/meta.json').readAsStringSync()) as Map;
    expect((meta['verdict'] as Map)['status'], 'passed');
  });

  test('disabled wrap still exposes note_result as a no-op', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_rec');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final rec = _rec(tmp, enabled: false);
    final tools = {for (final t in rec.wrap(_fakeTools())) t.name: t};
    await tools['boot']!.handler({});
    final res =
        await tools['note_result']!.handler({'status': 'passed', 'summary': 'x'});
    expect(res.payload, {'recorded': false});
    expect(tmp.listSync(), isEmpty);
  });
}
