# Session Recorder + Report Dashboard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Record every millipede MCP session to `.millipede/sessions/` and serve a local `millipede dashboard` web report that replays each session step-by-step (Master–Detail layout).

**Architecture:** A `SessionRecorder` decorates the existing MCP tool list at the CLI layer (`bin/millipede_cli.dart#_serve`), appending one JSON event per tool call to `events.jsonl` and a screenshot per gesture to `shots/`, with metadata in `meta.json`. A separate `millipede dashboard` command starts a loopback `HttpServer` that reads those files and serves a JSON API plus two embedded HTML pages (index + report). No probe change is required for the core; one small probe addition (`screen{w,h}` in the snapshot) upgrades the report's element overlay.

**Tech Stack:** Dart 3.11, `dart:io` `HttpServer` (no new dependency), `package:test` for CLI tests, `flutter_test` for the probe test. Dashboard front-end is hand-authored HTML/CSS/vanilla-JS embedded as Dart string constants (no npm/bundler).

## Global Constraints

- Dart SDK `^3.11.0`; the `millipede` binary is self-contained (`tool/install.sh`) — the dashboard must have **no runtime file dependency**; assets are embedded string constants.
- **No new package dependencies.** Use `dart:io` `HttpServer`/`HttpClient` only.
- Dashboard binds to **loopback `127.0.0.1`** only; default port **4700** (`--port` overrides).
- Recording is **default-on**; `MILLIPEDE_RECORD=0` disables it (read in `_serve`).
- Session data lives under `<projectPath>/.millipede/sessions/` and must be gitignored (`.millipede/`).
- Supported platforms: macOS + Linux. Do not add Windows-specific paths.
- Probe change (Task 9) bumps `probeVersion` from `0.4.0` to `0.5.0` and must degrade gracefully (report works when `screen` is absent).
- `buildTools(session)` must keep returning exactly the 16 existing tools; `note_result` is added only by `SessionRecorder.wrap`, so the existing "exposes exactly the 16 tools" test stays green.

## Deviations from spec (intentional refinements)

- **Assets inlined:** CSS/JS are inlined into the two HTML documents (index + report) instead of separate `/app.css` + `/app.js` routes — fewer moving parts, still no build step.
- **Recorder decoupled from `VmBridge`:** the recorder takes a `capturePng` callback (returns base64 PNG) instead of a `VmBridge` reference — cleaner unit tests. `_serve` wires it to `session.bridge.callExt('screenshot')`.

---

### Task 1: `McpToolResult.payload` accessor

Give the recorder a serializable view of each tool result without re-decoding JSON.

**Files:**
- Modify: `packages/millipede_cli/lib/src/mcp_server.dart:27-50`
- Test: `packages/millipede_cli/test/mcp_server_test.dart`

**Interfaces:**
- Produces: `McpToolResult.payload` → `Object?` (the JSON map for `.json`, `{'image': true}` for `.image`, `{'error': message}` for `.error`).

- [ ] **Step 1: Write the failing test**

Add to `packages/millipede_cli/test/mcp_server_test.dart` (create the file if absent, with the import):

```dart
import 'package:millipede_cli/src/mcp_server.dart';
import 'package:test/test.dart';

void main() {
  test('McpToolResult.payload exposes the underlying data', () {
    expect(McpToolResult.json({'a': 1}).payload, {'a': 1});
    expect(McpToolResult.image('aGk=').payload, {'image': true});
    expect(McpToolResult.error('boom').payload, {'error': 'boom'});
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/mcp_server_test.dart -n "payload"`
Expected: FAIL — `The getter 'payload' isn't defined for the type 'McpToolResult'`.

- [ ] **Step 3: Add the field**

In `packages/millipede_cli/lib/src/mcp_server.dart`, add a `payload` field initialised in each constructor:

```dart
class McpToolResult {
  McpToolResult.json(Map<String, Object?> data)
      : content = [
          {'type': 'text', 'text': jsonEncode(data)}
        ],
        payload = data,
        isError = false;

  McpToolResult.image(String base64Png)
      : content = [
          {'type': 'image', 'data': base64Png, 'mimeType': 'image/png'}
        ],
        payload = const {'image': true},
        isError = false;

  McpToolResult.error(String message)
      : content = [
          {'type': 'text', 'text': message}
        ],
        payload = {'error': message},
        isError = true;

  final List<Map<String, Object?>> content;
  final Object? payload;
  final bool isError;

  Map<String, Object?> toJson() => {'content': content, 'isError': isError};
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd packages/millipede_cli && dart test test/mcp_server_test.dart -n "payload"`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/millipede_cli/lib/src/mcp_server.dart packages/millipede_cli/test/mcp_server_test.dart
git commit -m "feat(cli): add McpToolResult.payload accessor"
```

---

### Task 2: `SessionRecorder` — on-disk writer

The core writer: session directory, `meta.json`, append-only `events.jsonl`, verdict. No tool wrapping yet.

**Files:**
- Create: `packages/millipede_cli/lib/src/session_recorder.dart`
- Test: `packages/millipede_cli/test/session_recorder_test.dart`

**Interfaces:**
- Produces:
  - `SessionRecorder({required String sessionsRoot, required String appName, required String appPath, required String deviceLabel, bool enabled = true, Future<String?> Function()? capturePng, Future<String?> Function()? gitCommit, DateTime Function()? clock})`
  - `Future<void> start()` — creates `<sessionsRoot>/<id>/`, writes `meta.json`, opens the events sink. `id` = `yyyyMMdd-HHmmss` from `clock()`, suffixed `-2`, `-3`… on collision.
  - `bool get isRecording`
  - `String? get sessionDir`
  - `int get lastSeq`
  - `Future<void> record({required String tool, required Map<String, Object?> args, required bool ok, required int elapsedMs, Object? payload, String? shot, String? error})` — appends one event, returns after flush; increments the seq counter.
  - `Future<String?> captureShot(int seq)` — calls `capturePng`; on non-null base64, writes `shots/<seq padded 6>.png`, returns the relative path `shots/000001.png`; returns null otherwise or on error.
  - `Future<void> recordVerdict(String status, String summary)` — sets `meta.verdict`, rewrites `meta.json`.
  - `Future<void> finish()` — sets `meta.endedAt`, rewrites `meta.json`, closes the sink.

- [ ] **Step 1: Write the failing test**

Create `packages/millipede_cli/test/session_recorder_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/session_recorder_test.dart`
Expected: FAIL — `Target of URI doesn't exist: 'session_recorder.dart'`.

- [ ] **Step 3: Write the implementation**

Create `packages/millipede_cli/lib/src/session_recorder.dart`:

```dart
import 'dart:convert';
import 'dart:io';

/// Records an MCP session to <sessionsRoot>/<id>/ as meta.json + events.jsonl
/// (+ shots/). All methods are no-ops when [enabled] is false.
class SessionRecorder {
  SessionRecorder({
    required this.sessionsRoot,
    required this.appName,
    required this.appPath,
    required this.deviceLabel,
    this.enabled = true,
    Future<String?> Function()? capturePng,
    Future<String?> Function()? gitCommit,
    DateTime Function()? clock,
  })  : _capturePng = capturePng ?? (() async => null),
        _gitCommit = gitCommit,
        _clock = clock ?? DateTime.now;

  final String sessionsRoot;
  final String appName;
  final String appPath;
  final String deviceLabel;
  final bool enabled;
  final Future<String?> Function() _capturePng;
  final Future<String?> Function()? _gitCommit;
  final DateTime Function() _clock;

  String? _dir;
  IOSink? _events;
  int _seq = 0;
  Map<String, Object?> _meta = {};

  bool get isRecording => _dir != null;
  String? get sessionDir => _dir;
  int get lastSeq => _seq;

  Future<void> start() async {
    if (!enabled) return;
    final started = _clock();
    final id = _uniqueId(_stamp(started));
    final dir = '$sessionsRoot/$id';
    Directory('$dir/shots').createSync(recursive: true);
    _dir = dir;
    _meta = {
      'id': id,
      'schemaVersion': 1,
      'app': appName,
      'appPath': appPath,
      'device': deviceLabel,
      'startedAt': started.toUtc().toIso8601String(),
      'endedAt': null,
      'gitCommit': await _resolveCommit(),
      'verdict': null,
    };
    _writeMeta();
    _events = File('$dir/events.jsonl').openWrite(mode: FileMode.write);
  }

  Future<void> record({
    required String tool,
    required Map<String, Object?> args,
    required bool ok,
    required int elapsedMs,
    Object? payload,
    String? shot,
    String? error,
  }) async {
    final sink = _events;
    if (sink == null) return;
    _seq++;
    sink.writeln(jsonEncode({
      'seq': _seq,
      'ts': _clock().toUtc().toIso8601String(),
      'tool': tool,
      'args': args,
      'ok': ok,
      'elapsedMs': elapsedMs,
      'result': payload,
      'shot': shot,
      'error': error,
    }));
    await sink.flush();
  }

  Future<String?> captureShot(int seq) async {
    if (_dir == null) return null;
    try {
      final b64 = await _capturePng();
      if (b64 == null) return null;
      final name = 'shots/${seq.toString().padLeft(6, '0')}.png';
      File('$_dir/$name').writeAsBytesSync(base64Decode(b64));
      return name;
    } catch (_) {
      return null;
    }
  }

  Future<void> recordVerdict(String status, String summary) async {
    if (_dir == null) return;
    _meta['verdict'] = {
      'status': status,
      'summary': summary,
      'at': _clock().toUtc().toIso8601String(),
    };
    _writeMeta();
  }

  Future<void> finish() async {
    if (_dir == null) return;
    _meta['endedAt'] = _clock().toUtc().toIso8601String();
    _writeMeta();
    await _events?.flush();
    await _events?.close();
    _events = null;
    _dir = null;
  }

  // --- internals ---

  void _writeMeta() {
    final tmp = File('$_dir/meta.json.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_meta));
    tmp.renameSync('$_dir/meta.json');
  }

  Future<String?> _resolveCommit() async {
    if (_gitCommit != null) return _gitCommit();
    try {
      final r = await Process.run('git', ['rev-parse', '--short', 'HEAD'],
          workingDirectory: appPath);
      if (r.exitCode == 0) return (r.stdout as String).trim();
    } catch (_) {}
    return null;
  }

  String _uniqueId(String base) {
    if (!Directory('$sessionsRoot/$base').existsSync()) return base;
    for (var n = 2;; n++) {
      if (!Directory('$sessionsRoot/$base-$n').existsSync()) return '$base-$n';
    }
  }

  String _stamp(DateTime t) {
    String p(int v, [int w = 2]) => v.toString().padLeft(w, '0');
    return '${t.year}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}${p(t.second)}';
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd packages/millipede_cli && dart test test/session_recorder_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: Commit**

```bash
git add packages/millipede_cli/lib/src/session_recorder.dart packages/millipede_cli/test/session_recorder_test.dart
git commit -m "feat(cli): SessionRecorder writes meta.json + events.jsonl"
```

---

### Task 3: `SessionRecorder.wrap` — tool decoration, lifecycle, `note_result`

Wrap the MCP tool list so each call is recorded; screenshot after gestures; inject `note_result`.

**Files:**
- Modify: `packages/millipede_cli/lib/src/session_recorder.dart`
- Test: `packages/millipede_cli/test/session_recorder_test.dart`

**Interfaces:**
- Consumes: `McpTool`, `McpToolResult` from `mcp_server.dart`; `record`, `captureShot`, `start`, `finish`, `recordVerdict` (Task 2).
- Produces: `List<McpTool> wrap(List<McpTool> tools)` — returns decorated tools + a `note_result` tool. Gestures that trigger a screenshot: `tap, type, scroll, long_press, double_tap, swipe, drag, pinch`. Lifecycle: after a successful `boot` → `start()`; after `stop` (event recorded first) → `finish()`.

- [ ] **Step 1: Write the failing test**

Append to `packages/millipede_cli/test/session_recorder_test.dart` (add the import at the top of the file: `import 'package:millipede_cli/src/mcp_server.dart';`):

```dart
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/session_recorder_test.dart -n "wrap"`
Expected: FAIL — `The method 'wrap' isn't defined`.

- [ ] **Step 3: Add `wrap` + helpers**

Add these to `SessionRecorder` (in `session_recorder.dart`; add `import 'mcp_server.dart';` at the top):

```dart
  static const _gestures = {
    'tap', 'type', 'scroll', 'long_press', 'double_tap', 'swipe', 'drag', 'pinch'
  };

  List<McpTool> wrap(List<McpTool> tools) {
    final out = <McpTool>[];
    for (final t in tools) {
      out.add(McpTool(
        name: t.name,
        description: t.description,
        inputSchema: t.inputSchema,
        handler: (args) async {
          final startMs = _clock().millisecondsSinceEpoch;
          final result = await t.handler(args);
          final ok = !result.isError;
          if (t.name == 'boot' && ok) await start();
          if (isRecording) {
            final elapsed = _clock().millisecondsSinceEpoch - startMs;
            String? shot;
            if (ok && _gestures.contains(t.name)) {
              shot = await captureShot(_seq + 1);
            }
            await record(
              tool: t.name,
              args: args,
              ok: ok,
              elapsedMs: elapsed,
              payload: result.payload,
              shot: shot,
              error: ok ? null : _errorText(result),
            );
          }
          if (t.name == 'stop') await finish();
          return result;
        },
      ));
    }
    out.add(_noteResultTool());
    return out;
  }

  McpTool _noteResultTool() => McpTool(
        name: 'note_result',
        description:
            'Record the final verdict for this test session and a one-line '
            'summary, so it appears in the millipede dashboard report. '
            'Call once at the end of a scenario. '
            'status: passed | failed | inconclusive.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'status': {
              'type': 'string',
              'enum': ['passed', 'failed', 'inconclusive'],
            },
            'summary': {'type': 'string'},
          },
          'required': ['status', 'summary'],
        },
        handler: (args) async {
          if (isRecording) {
            await recordVerdict(
                (args['status'] ?? 'inconclusive').toString(),
                (args['summary'] ?? '').toString());
          }
          return McpToolResult.json({'recorded': isRecording});
        },
      );

  String _errorText(McpToolResult r) {
    final c = r.content.isNotEmpty ? r.content.first : const {};
    return (c['text'] ?? 'error').toString();
  }
```

Note: `captureShot(_seq + 1)` uses the next seq (record increments `_seq` to match), so the shot filename and the event's `seq` align.

- [ ] **Step 4: Run test to verify it passes**

Run: `cd packages/millipede_cli && dart test test/session_recorder_test.dart`
Expected: PASS (9 tests).

- [ ] **Step 5: Commit**

```bash
git add packages/millipede_cli/lib/src/session_recorder.dart packages/millipede_cli/test/session_recorder_test.dart
git commit -m "feat(cli): SessionRecorder.wrap decorates tools + adds note_result"
```

---

### Task 4: Wire the recorder into `_serve`

Activate recording in the real MCP server; honour `MILLIPEDE_RECORD`.

**Files:**
- Modify: `packages/millipede_cli/bin/millipede_cli.dart:46-84`

**Interfaces:**
- Consumes: `SessionRecorder` (Tasks 2–3), `buildTools` (unchanged), `session.bridge.callExt`.

- [ ] **Step 1: Edit `_serve` to build and wire the recorder**

In `packages/millipede_cli/bin/millipede_cli.dart`, add the import:

```dart
import 'package:millipede_cli/src/session_recorder.dart';
```

Then replace the tool-list construction (the `final server = McpServer(...)` line) with:

```dart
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
```

- [ ] **Step 2: Verify the CLI still analyzes and the tool test is green**

Run: `cd packages/millipede_cli && dart analyze && dart test test/tools_test.dart`
Expected: no analyzer issues; the "exposes exactly the 16 tools" test still passes (recorder wraps at `_serve`, not in `buildTools`).

- [ ] **Step 3: Manual end-to-end verification**

Run (requires a booted iOS Simulator):
```bash
cd examples/demo_app
millipede boot   # via Claude Code, or drive tools/e2e.dart
```
Then perform a tap and a stop, and confirm files appear:
```bash
ls .millipede/sessions/*/            # meta.json  events.jsonl  shots/
```
Expected: a session directory with `meta.json`, at least one `events.jsonl` line, and a PNG under `shots/` for the tap.

- [ ] **Step 4: Commit**

```bash
git add packages/millipede_cli/bin/millipede_cli.dart
git commit -m "feat(cli): record every session under .millipede/sessions"
```

---

### Task 5: `dashboard` command parsing

Teach the arg parser the new command.

**Files:**
- Modify: `packages/millipede_cli/lib/src/cli.dart:1`, `:58-73`, `:75-89`
- Test: `packages/millipede_cli/test/cli_test.dart`

**Interfaces:**
- Produces: `MilliCommand.dashboard`; `parseArgs(['dashboard', ...])` → `(MilliCommand.dashboard, rest)`.

- [ ] **Step 1: Write the failing test**

Add to `packages/millipede_cli/test/cli_test.dart`:

```dart
  test('parses the dashboard command and keeps its flags', () {
    final (cmd, rest) = parseArgs(['dashboard', '--port', '5000']);
    expect(cmd, MilliCommand.dashboard);
    expect(rest, ['--port', '5000']);
  });
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/cli_test.dart -n "dashboard"`
Expected: FAIL — `MilliCommand` has no member `dashboard`.

- [ ] **Step 3: Extend the enum, switch, and help**

In `packages/millipede_cli/lib/src/cli.dart`:

```dart
enum MilliCommand { serve, doctor, init, register, dashboard, help }
```

Add a case in the `switch (word)` block (after `register`):

```dart
    case 'dashboard':
      return (MilliCommand.dashboard, rest);
```

Add a line to `helpText` (after the `register` line):

```
  millipede dashboard [--project <path>] [--port <n>] [--no-open]
      Serve the local web report of recorded sessions (default port 4700).
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd packages/millipede_cli && dart test test/cli_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/millipede_cli/lib/src/cli.dart packages/millipede_cli/test/cli_test.dart
git commit -m "feat(cli): parse the dashboard command"
```

---

### Task 6: Dashboard HTML assets (index + report)

Embed the two pages as string constants. Pure data — testable by content markers.

**Files:**
- Create: `packages/millipede_cli/lib/src/dashboard/assets.dart`
- Test: `packages/millipede_cli/test/dashboard_assets_test.dart`

**Interfaces:**
- Produces: `const String indexHtml`, `const String reportHtml`.

- [ ] **Step 1: Write the failing test**

Create `packages/millipede_cli/test/dashboard_assets_test.dart`:

```dart
import 'package:millipede_cli/src/dashboard/assets.dart';
import 'package:test/test.dart';

void main() {
  test('index page fetches the sessions API', () {
    expect(indexHtml, contains('/api/sessions'));
    expect(indexHtml, contains('<!DOCTYPE html>'));
  });

  test('report page fetches a session and renders steps', () {
    expect(reportHtml, contains('/api/sessions/'));
    expect(reportHtml, contains('class="steps"'));
    expect(reportHtml, contains('/shots/'));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/dashboard_assets_test.dart`
Expected: FAIL — URI `dashboard/assets.dart` doesn't exist.

- [ ] **Step 3: Write the assets**

Create `packages/millipede_cli/lib/src/dashboard/assets.dart`. Both constants are raw strings (`r'''…'''`) so `$` in JS is not interpolated by Dart:

```dart
const String indexHtml = r'''<!DOCTYPE html><html><head><meta charset="utf-8">
<title>millipede — sessions</title><style>
body{font-family:system-ui;margin:0;background:#f5f5f7;color:#1d1d1f}
@media(prefers-color-scheme:dark){body{background:#1d1d1f;color:#f5f5f7}}
header{padding:16px 24px;font-weight:600;border-bottom:1px solid #8884}
.grid{padding:16px 24px;display:grid;gap:12px;grid-template-columns:repeat(auto-fill,minmax(280px,1fr))}
a.card{display:block;padding:14px;border:1px solid #8884;border-radius:10px;text-decoration:none;color:inherit}
a.card:hover{border-color:#0a84ff}
.mut{color:#8a8a8e;font-size:.8rem;margin-top:4px}
.badge{float:right;font-size:.7rem;font-weight:700;padding:2px 8px;border-radius:10px}
.pass{background:#34c75922;color:#2a9d4a}.fail{background:#ff3b3022;color:#d33}.none{background:#8883;color:#888}
.empty{padding:40px 24px;color:#8a8a8e}
</style></head><body>
<header>millipede — recorded sessions</header>
<div id="root" class="grid"></div>
<script>
fetch('/api/sessions').then(r=>r.json()).then(list=>{
  const root=document.getElementById('root');
  if(!list.length){root.className='';root.innerHTML='<div class=empty>No sessions yet. Run a millipede test, then reload.</div>';return;}
  root.innerHTML=list.map(s=>{
    const v=s.verdict&&s.verdict.status;
    const cls=v==='passed'?'pass':v==='failed'?'fail':'none';
    const txt=v?v.toUpperCase():'— no verdict';
    return '<a class="card" href="/s/'+s.id+'"><span class="badge '+cls+'">'+txt+'</span>'
      +'<div><b>'+(s.app||s.id)+'</b></div>'
      +'<div class="mut">'+(s.device||'')+' · '+(s.startedAt||'')+'</div>'
      +'<div class="mut">'+s.steps+' steps</div></a>';
  }).join('');
});
</script></body></html>''';

const String reportHtml = r'''<!DOCTYPE html><html><head><meta charset="utf-8">
<title>millipede — report</title><style>
:root{--bg:#f5f5f7;--bd:#d1d1d6;--fg:#1d1d1f;--mut:#86868b;--acc:#0071e3;--ok:#34c759;--err:#ff3b30;--sel:#e8f4fd}
@media(prefers-color-scheme:dark){:root{--bg:#1d1d1f;--bd:#424245;--fg:#f5f5f7;--acc:#0a84ff;--sel:#0a84ff33}}
*{box-sizing:border-box}body{margin:0;font-family:system-ui;background:var(--bg);color:var(--fg)}
.hd{display:flex;justify-content:space-between;align-items:center;gap:12px;padding:12px 16px;border-bottom:1px solid var(--bd)}
.mut{color:var(--mut);font-size:.72rem;margin-top:3px}
.badge{font-size:.72rem;font-weight:700;padding:4px 12px;border-radius:20px;white-space:nowrap}
.pass{background:#34c75922;color:#2a9d4a}.fail{background:#ff3b3022;color:#d33}.none{background:#8883;color:#888}
.split{display:flex;height:calc(100vh - 58px)}
.steps{flex:0 0 320px;border-right:1px solid var(--bd);overflow:auto}
.step{display:flex;gap:8px;align-items:center;padding:7px 12px;font-size:.78rem;cursor:pointer;border-left:3px solid transparent}
.step:hover{background:var(--sel)}.step.sel{background:var(--sel);border-left-color:var(--acc)}
.step .seq{color:var(--mut);width:16px}.step .tool{font-family:ui-monospace,monospace;color:var(--acc)}
.step .tgt{margin-left:auto;color:var(--mut);max-width:150px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.detail{flex:1;display:flex;flex-direction:column;overflow:auto}
.cap{padding:8px 14px;font-size:.78rem;border-bottom:1px solid var(--bd)}
.shot{display:flex;justify-content:center;padding:14px}
.sw{position:relative;display:inline-block}.sw img{max-height:420px;display:block;border:1px solid var(--bd);border-radius:8px}
.box{position:absolute;border:1px solid var(--mut);border-radius:2px;pointer-events:none}
.box.act{border:2px solid var(--acc);background:#0071e322}
.toggle{font-size:.7rem;color:var(--acc);cursor:pointer;padding:0 14px 8px;user-select:none}
.tabs{display:flex;border-top:1px solid var(--bd);border-bottom:1px solid var(--bd);font-size:.74rem}
.tab{padding:6px 14px;cursor:pointer;color:var(--mut)}.tab.on{color:var(--acc);border-bottom:2px solid var(--acc);font-weight:600}
.pane{padding:8px 14px;font-family:ui-monospace,monospace;font-size:.72rem;white-space:pre-wrap}
.row{display:flex;gap:10px;padding:3px 0;border-bottom:1px solid var(--bd)}
</style></head><body><div id="app"></div>
<script>
var id=location.pathname.split('/').pop();
var S=null,sel=0,tab='Network',showAll=false;
fetch('/api/sessions/'+id).then(r=>r.json()).then(d=>{S=d;render();});
function elementsAt(i){var els=[],screen=null;for(var k=0;k<=i&&k<S.events.length;k++){var e=S.events[k];if(e.tool==='snapshot'&&e.result&&e.result.elements){els=e.result.elements;screen=e.result.screen||null;}}return{els:els,screen:screen};}
function badge(v){var s=v&&v.status;var c=s==='passed'?'pass':s==='failed'?'fail':'none';return '<span class="badge '+c+'">'+(s?s.toUpperCase():'— no verdict')+'</span>';}
function tgt(e){var a=e.args||{};if(a.id)return a.to_id?a.id+'→'+a.to_id:a.id;if(a.text!=null)return JSON.stringify(a.text);return '';}
function render(){var m=S.meta,ev=S.events;
  document.getElementById('app').innerHTML=
   '<div class="hd"><div><div><b>'+(m.app||m.id)+'</b></div>'
   +'<div class="mut">'+(m.device||'')+' · '+(m.startedAt||'')+' · '+ev.length+' steps'+(m.gitCommit?' · '+m.gitCommit:'')+'</div></div>'+badge(m.verdict)+'</div>'
   +'<div class="split"><div class="steps">'+ev.map(stepRow).join('')+'</div><div class="detail" id="detail"></div></div>';
  var rows=document.querySelectorAll('.step');
  for(var i=0;i<rows.length;i++){rows[i].onclick=function(){sel=+this.dataset.i;renderDetail();};}
  renderDetail();
}
function stepRow(e,i){return '<div class="step'+(i===sel?' sel':'')+'" data-i="'+i+'"><span class="seq">'+e.seq+'</span><span class="tool">'+e.tool+'</span><span class="tgt">'+(e.error?'⚠ '+e.error:tgt(e))+'</span></div>';}
function renderDetail(){
  var rows=document.querySelectorAll('.step');
  for(var i=0;i<rows.length;i++)rows[i].classList.toggle('sel',+rows[i].dataset.i===sel);
  var e=S.events[sel];var d=document.getElementById('detail');
  var shot=e.shot?('/shots/'+S.meta.id+'/'+e.shot.split('/').pop()):null;
  d.innerHTML='<div class="cap"><b>Step '+e.seq+'</b> · <span style="font-family:ui-monospace,monospace;color:var(--acc)">'+e.tool+'</span>'+(tgt(e)?' · '+tgt(e):'')+' · <span class="mut">'+e.elapsedMs+' ms</span></div>'
   +(shot?'<div class="shot"><div class="sw" id="sw"><img id="img" src="'+shot+'"></div></div><div class="toggle" id="tg">'+(showAll?'▾ hide element boxes':'▸ show all element boxes')+'</div>':'<div class="pane mut">no screenshot for this step</div>')
   +'<div class="tabs">'+['Network','Logs','Route','Args'].map(function(t){return '<div class="tab'+(t===tab?' on':'')+'" data-t="'+t+'">'+t+'</div>';}).join('')+'</div><div class="pane" id="pane"></div>';
  if(shot){document.getElementById('img').onload=drawBoxes;var tg=document.getElementById('tg');if(tg)tg.onclick=function(){showAll=!showAll;renderDetail();};}
  var tabs=document.querySelectorAll('.tab');
  for(var j=0;j<tabs.length;j++)tabs[j].onclick=function(){tab=this.dataset.t;renderPane();};
  renderPane();
}
function drawBoxes(){
  var img=document.getElementById('img'),sw=document.getElementById('sw');
  var old=sw.querySelectorAll('.box');for(var i=0;i<old.length;i++)old[i].remove();
  var ea=elementsAt(sel);if(!ea.screen||!ea.els.length)return;
  var k=img.clientWidth/ea.screen.w;var actId=(S.events[sel].args||{}).id;
  ea.els.forEach(function(el){var r=el.rect;if(!r)return;if(!showAll&&el.id!==actId)return;
    var b=document.createElement('div');b.className='box'+(el.id===actId?' act':'');
    b.style.left=(r.x*k)+'px';b.style.top=(r.y*k)+'px';b.style.width=(r.w*k)+'px';b.style.height=(r.h*k)+'px';
    sw.appendChild(b);});
}
function renderPane(){
  var tabs=document.querySelectorAll('.tab');
  for(var i=0;i<tabs.length;i++)tabs[i].classList.toggle('on',tabs[i].dataset.t===tab);
  var p=document.getElementById('pane');var e=S.events[sel];
  if(tab==='Args'){p.textContent=JSON.stringify({args:e.args,result:e.result,error:e.error},null,2);return;}
  var kind={Network:'get_network',Logs:'get_logs',Route:'wait_for_route'}[tab];
  var src=null;for(var k=sel;k<S.events.length;k++){if(S.events[k].tool===kind){src=S.events[k].result;break;}}
  if(tab==='Network'){var reqs=(src&&src.requests)||[];p.innerHTML=reqs.length?reqs.map(function(r){return '<div class="row"><span>'+r.method+'</span><span>'+r.url+'</span><span style="margin-left:auto;color:'+(r.status>=400?'var(--err)':'var(--ok)')+'">'+r.status+'</span><span style="width:60px;text-align:right">'+r.durationMs+' ms</span></div>';}).join(''):'<span class="mut">no network captured near this step</span>';}
  else if(tab==='Logs'){var logs=(src&&src.logs)||[];p.textContent=logs.length?logs.join('\n'):'no logs captured near this step';}
  else{p.textContent=src?JSON.stringify(src,null,2):'no route info captured near this step';}
}
</script></body></html>''';
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd packages/millipede_cli && dart test test/dashboard_assets_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/millipede_cli/lib/src/dashboard/assets.dart packages/millipede_cli/test/dashboard_assets_test.dart
git commit -m "feat(cli): embed dashboard index + report HTML assets"
```

---

### Task 7: `DashboardServer` — HTTP server + JSON API

Read the sessions directory and serve the API, assets, and screenshots over loopback.

**Files:**
- Create: `packages/millipede_cli/lib/src/dashboard/server.dart`
- Test: `packages/millipede_cli/test/dashboard_server_test.dart`

**Interfaces:**
- Consumes: `indexHtml`, `reportHtml` (Task 6).
- Produces:
  - `static Future<DashboardServer> bind({required Directory sessionsDir, int port = 4700, String host = '127.0.0.1'})`
  - `int get port`
  - `Future<void> close()`

- [ ] **Step 1: Write the failing test**

Create `packages/millipede_cli/test/dashboard_server_test.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/dashboard/server.dart';
import 'package:test/test.dart';

void _seed(Directory root) {
  final d = Directory('${root.path}/20260719-143207/shots')
    ..createSync(recursive: true);
  final s = d.parent.path;
  File('$s/meta.json').writeAsStringSync(jsonEncode({
    'id': '20260719-143207',
    'app': 'demo_app',
    'device': 'iPhone',
    'startedAt': '2026-07-19T14:32:07Z',
    'verdict': {'status': 'failed', 'summary': '401'},
  }));
  File('$s/events.jsonl').writeAsStringSync(
      jsonEncode({'seq': 1, 'tool': 'tap', 'args': {'id': 'm3'}}) + '\n');
  File('$s/shots/000001.png').writeAsBytesSync([137, 80, 78, 71]);
}

Future<Map<String, Object?>> _getJson(int port, String path) async {
  final client = HttpClient();
  final req = await client.get('127.0.0.1', port, path);
  final resp = await req.close();
  final body = await resp.transform(utf8.decoder).join();
  client.close();
  return jsonDecode(body) as Map<String, Object?>;
}

void main() {
  test('lists sessions and reads one', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_dash');
    addTearDown(() => tmp.deleteSync(recursive: true));
    _seed(tmp);
    final server = await DashboardServer.bind(sessionsDir: tmp, port: 0);
    addTearDown(server.close);

    final client = HttpClient();
    final listResp =
        await (await client.get('127.0.0.1', server.port, '/api/sessions'))
            .close();
    final list = jsonDecode(await listResp.transform(utf8.decoder).join())
        as List;
    expect(list, hasLength(1));
    expect((list.first as Map)['app'], 'demo_app');
    expect((list.first as Map)['steps'], 1);

    final one = await _getJson(server.port, '/api/sessions/20260719-143207');
    expect((one['meta'] as Map)['app'], 'demo_app');
    expect((one['events'] as List).single['tool'], 'tap');
    client.close();
  });

  test('serves a shot and 404s the unknown', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_dash');
    addTearDown(() => tmp.deleteSync(recursive: true));
    _seed(tmp);
    final server = await DashboardServer.bind(sessionsDir: tmp, port: 0);
    addTearDown(server.close);
    final client = HttpClient();

    final shot = await (await client.get('127.0.0.1', server.port,
            '/shots/20260719-143207/000001.png'))
        .close();
    expect(shot.statusCode, 200);
    expect(shot.headers.contentType.toString(), contains('image/png'));

    final missing =
        await (await client.get('127.0.0.1', server.port, '/nope')).close();
    expect(missing.statusCode, 404);

    final traversal = await (await client.get(
            '127.0.0.1', server.port, '/api/sessions/..%2f..%2fetc'))
        .close();
    expect(traversal.statusCode, 404);
    client.close();
  });

  test('serves index and report shells', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_dash');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final server = await DashboardServer.bind(sessionsDir: tmp, port: 0);
    addTearDown(server.close);
    final client = HttpClient();

    final index =
        await (await client.get('127.0.0.1', server.port, '/')).close();
    expect(index.statusCode, 200);
    expect(await index.transform(utf8.decoder).join(), contains('recorded sessions'));

    final report =
        await (await client.get('127.0.0.1', server.port, '/s/abc')).close();
    expect(report.statusCode, 200);
    expect(await report.transform(utf8.decoder).join(), contains('class="steps"'));
    client.close();
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/dashboard_server_test.dart`
Expected: FAIL — URI `dashboard/server.dart` doesn't exist.

- [ ] **Step 3: Write the server**

Create `packages/millipede_cli/lib/src/dashboard/server.dart`:

```dart
import 'dart:convert';
import 'dart:io';

import 'assets.dart';

class DashboardServer {
  DashboardServer._(this._http, this.sessionsDir) {
    _http.listen(_handle);
  }

  final HttpServer _http;
  final Directory sessionsDir;

  int get port => _http.port;
  Future<void> close() => _http.close(force: true);

  static Future<DashboardServer> bind({
    required Directory sessionsDir,
    int port = 4700,
    String host = '127.0.0.1',
  }) async {
    final http = await HttpServer.bind(host, port);
    return DashboardServer._(http, sessionsDir);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (path == '/') return _html(req, indexHtml);
      if (path.startsWith('/s/')) return _html(req, reportHtml);
      if (path == '/api/sessions') return _json(req, _listSessions());
      if (path.startsWith('/api/sessions/')) {
        final id = _safeId(path.substring('/api/sessions/'.length));
        final data = id == null ? null : _readSession(id);
        return data == null ? _notFound(req) : _json(req, data);
      }
      if (path.startsWith('/shots/')) return _serveShot(req, path);
      return _notFound(req);
    } catch (_) {
      req.response.statusCode = HttpStatus.internalServerError;
      await req.response.close();
    }
  }

  List<Map<String, Object?>> _listSessions() {
    if (!sessionsDir.existsSync()) return [];
    final out = <Map<String, Object?>>[];
    for (final entry in sessionsDir.listSync().whereType<Directory>()) {
      try {
        final meta = _meta(entry.path);
        if (meta == null) continue;
        out.add({
          'id': meta['id'] ?? entry.path.split(Platform.pathSeparator).last,
          'app': meta['app'],
          'device': meta['device'],
          'startedAt': meta['startedAt'],
          'verdict': meta['verdict'],
          'steps': _countEvents(entry.path),
        });
      } catch (_) {
        // Skip malformed session directories rather than failing the list.
      }
    }
    out.sort((a, b) =>
        (b['startedAt'] ?? '').toString().compareTo((a['startedAt'] ?? '').toString()));
    return out;
  }

  Map<String, Object?>? _readSession(String id) {
    final meta = _meta('${sessionsDir.path}/$id');
    if (meta == null) return null;
    final events = <Object?>[];
    final f = File('${sessionsDir.path}/$id/events.jsonl');
    if (f.existsSync()) {
      for (final line in f.readAsLinesSync()) {
        if (line.trim().isEmpty) continue;
        try {
          events.add(jsonDecode(line));
        } catch (_) {
          // Skip a corrupt line, keep the rest.
        }
      }
    }
    return {'meta': meta, 'events': events};
  }

  Map<String, Object?>? _meta(String dir) {
    final f = File('$dir/meta.json');
    if (!f.existsSync()) return null;
    return (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();
  }

  int _countEvents(String dir) {
    final f = File('$dir/events.jsonl');
    if (!f.existsSync()) return 0;
    return f.readAsLinesSync().where((l) => l.trim().isNotEmpty).length;
  }

  Future<void> _serveShot(HttpRequest req, String path) async {
    final parts = path.split('/'); // ['', 'shots', '<id>', '<file>']
    if (parts.length != 4) return _notFound(req);
    final id = _safeId(parts[2]);
    final file = _safeName(parts[3]);
    if (id == null || file == null) return _notFound(req);
    final f = File('${sessionsDir.path}/$id/shots/$file');
    if (!f.existsSync()) return _notFound(req);
    req.response.headers.contentType = ContentType('image', 'png');
    await req.response.addStream(f.openRead());
    await req.response.close();
  }

  Future<void> _html(HttpRequest req, String body) async {
    req.response.headers.contentType = ContentType.html;
    req.response.write(body);
    await req.response.close();
  }

  Future<void> _json(HttpRequest req, Object? data) async {
    req.response.headers.contentType = ContentType('application', 'json');
    req.response.write(jsonEncode(data));
    await req.response.close();
  }

  Future<void> _notFound(HttpRequest req) async {
    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  /// Session ids are `[A-Za-z0-9-]+` only — rejects path traversal.
  String? _safeId(String raw) {
    final id = Uri.decodeComponent(raw);
    return RegExp(r'^[A-Za-z0-9-]+$').hasMatch(id) ? id : null;
  }

  String? _safeName(String raw) {
    final name = Uri.decodeComponent(raw);
    return RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(name) && !name.contains('..')
        ? name
        : null;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd packages/millipede_cli && dart test test/dashboard_server_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add packages/millipede_cli/lib/src/dashboard/server.dart packages/millipede_cli/test/dashboard_server_test.dart
git commit -m "feat(cli): DashboardServer serves sessions API + report"
```

---

### Task 8: `runDashboard` entry + `bin` dispatch + auto-open

Connect the `dashboard` command to the server and open the browser.

**Files:**
- Modify: `packages/millipede_cli/lib/src/dashboard/server.dart` (add `runDashboard`)
- Modify: `packages/millipede_cli/bin/millipede_cli.dart:24-44` (dispatch)
- Test: `packages/millipede_cli/test/dashboard_server_test.dart` (flag parsing helper)

**Interfaces:**
- Consumes: `DashboardServer.bind` (Task 7); `MilliCommand.dashboard` (Task 5).
- Produces: `Future<int> runDashboard(List<String> argv)`; `String dashboardUrl(int port)` (exposed for test).

- [ ] **Step 1: Write the failing test**

Append to `packages/millipede_cli/test/dashboard_server_test.dart`:

```dart
  test('dashboardUrl builds a loopback url', () {
    expect(dashboardUrl(4700), 'http://localhost:4700/');
  });
```

Add the import usage — `dashboardUrl` comes from the same `server.dart`.

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_cli && dart test test/dashboard_server_test.dart -n "dashboardUrl"`
Expected: FAIL — `dashboardUrl` undefined.

- [ ] **Step 3: Add `runDashboard` + `dashboardUrl`**

Append to `packages/millipede_cli/lib/src/dashboard/server.dart`:

```dart
String dashboardUrl(int port) => 'http://localhost:$port/';

String _dashFlag(List<String> argv, String name, String fallback) {
  final i = argv.indexOf(name);
  return i >= 0 && i + 1 < argv.length ? argv[i + 1] : fallback;
}

Future<int> runDashboard(List<String> argv) async {
  final projectPath = _dashFlag(argv, '--project', Directory.current.path);
  final port = int.tryParse(_dashFlag(argv, '--port', '4700')) ?? 4700;
  final noOpen = argv.contains('--no-open');
  final sessionsDir = Directory('$projectPath/.millipede/sessions');

  final DashboardServer server;
  try {
    server = await DashboardServer.bind(sessionsDir: sessionsDir, port: port);
  } on SocketException catch (e) {
    stderr.writeln('millipede dashboard: cannot bind port $port — ${e.message}');
    return 1;
  }

  final url = dashboardUrl(server.port);
  stdout.writeln('millipede dashboard → $url  (Ctrl-C to stop)');
  if (!noOpen) _openBrowser(url);
  // Serve until the process is interrupted.
  await ProcessSignal.sigint.watch().first;
  await server.close();
  return 0;
}

void _openBrowser(String url) {
  try {
    if (Platform.isMacOS) {
      Process.run('open', [url]);
    } else if (Platform.isLinux) {
      Process.run('xdg-open', [url]);
    }
  } catch (_) {
    // Best-effort: the URL is already printed to stdout.
  }
}
```

- [ ] **Step 4: Dispatch the command in `bin`**

In `packages/millipede_cli/bin/millipede_cli.dart`, add the import:

```dart
import 'package:millipede_cli/src/dashboard/server.dart';
```

Add a case to the `switch (command)` in `main` (before `MilliCommand.serve`):

```dart
    case MilliCommand.dashboard:
      exitCode = await runDashboard(rest);
      return;
```

- [ ] **Step 5: Run test + analyze**

Run: `cd packages/millipede_cli && dart test test/dashboard_server_test.dart && dart analyze`
Expected: PASS; no analyzer issues.

- [ ] **Step 6: Manual smoke test**

```bash
cd examples/demo_app && millipede dashboard --no-open --port 4700
# In a browser: open http://localhost:4700/ — index lists recorded sessions;
# click one — the Master-Detail report renders with steps, screenshots, tabs.
```

- [ ] **Step 7: Commit**

```bash
git add packages/millipede_cli/lib/src/dashboard/server.dart packages/millipede_cli/bin/millipede_cli.dart packages/millipede_cli/test/dashboard_server_test.dart
git commit -m "feat(cli): millipede dashboard command serves the report locally"
```

---

### Task 9: Probe `screen{w,h}` — overlay alignment (enhancement)

Add the logical screen size to the snapshot so the report overlay can scale element rects. Degrades gracefully (report already handles a missing `screen`).

**Files:**
- Modify: `packages/millipede_probe/lib/src/tree_reader.dart:15-21`
- Modify: `packages/millipede_probe/lib/src/dispatcher.dart:15`
- Test: `packages/millipede_probe/test/tree_reader_test.dart` (create if absent)

**Interfaces:**
- Produces: `snapshot()` result gains `'screen': {'w': int, 'h': int}` (logical pixels).

- [ ] **Step 1: Write the failing test**

Add to `packages/millipede_probe/test/tree_reader_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/tree_reader.dart';

void main() {
  testWidgets('snapshot includes the logical screen size', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: Text('hi')))));
    final snap = TreeReader(ElementRegistry.instance).snapshot();
    final screen = snap['screen'] as Map<String, Object?>;
    expect(screen['w'], greaterThan(0));
    expect(screen['h'], greaterThan(0));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/millipede_probe && flutter test test/tree_reader_test.dart`
Expected: FAIL — `screen` key is null / cast fails.

- [ ] **Step 3: Add `screen` to the snapshot**

In `packages/millipede_probe/lib/src/tree_reader.dart`, update `snapshot()`:

```dart
  Map<String, Object?> snapshot() {
    registry.beginSnapshot();
    final elements = <Map<String, Object?>>[];
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) _visit(root, elements);
    final size = RendererBinding.instance.renderViews.first.size;
    return {
      'generation': registry.generation,
      'elements': elements,
      'screen': {'w': size.width.round(), 'h': size.height.round()},
    };
  }
```

(`RendererBinding` and `rendering.dart` are already imported and used by `_isVisible`.)

- [ ] **Step 4: Bump the probe version**

In `packages/millipede_probe/lib/src/dispatcher.dart:15`:

```dart
const String probeVersion = '0.5.0';
```

Also bump `version:` in `packages/millipede_probe/pubspec.yaml` to `0.5.0`.

- [ ] **Step 5: Run test to verify it passes**

Run: `cd packages/millipede_probe && flutter test test/tree_reader_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add packages/millipede_probe/lib/src/tree_reader.dart packages/millipede_probe/lib/src/dispatcher.dart packages/millipede_probe/pubspec.yaml packages/millipede_probe/test/tree_reader_test.dart
git commit -m "feat(probe): add logical screen size to snapshot (probe 0.5.0)"
```

---

### Task 10: Docs, `.gitignore`, CHANGELOG

Document the command, gitignore session data, tick the roadmap.

**Files:**
- Modify: `.gitignore`
- Modify: `README.md` (Commands table + Roadmap)
- Modify: `CHANGELOG.md`
- Modify: `packages/millipede_cli/README.md` (commands, if it lists them)

- [ ] **Step 1: Gitignore session data**

Add to `.gitignore`:

```
.millipede/
```

- [ ] **Step 2: Document the command in README.md**

In the Commands table in `README.md`, add a row:

```
| `millipede dashboard [--project <path>] [--port <n>] [--no-open]` | Serve the local web report of recorded sessions (default port 4700). |
```

In the Roadmap section, update the two items:

```
- **Record-then-freeze** — ✅ sessions are recorded to `.millipede/sessions/`; freeze-to-test is next.
- **Human dashboard** — ✅ `millipede dashboard` renders a per-session Master–Detail report.
```

Add a short subsection after "Commands" describing the flow:

```
### Viewing test sessions

Every run is recorded to `.millipede/sessions/`. To review one:

    millipede dashboard --project /path/to/your/app

This opens a local report (http://localhost:4700) listing every session; open
one for a step-by-step replay — screenshots with element overlays, plus the
network calls, logs, and route changes tied to each step. Disable recording
with `MILLIPEDE_RECORD=0`.
```

- [ ] **Step 3: Update CHANGELOG.md**

Add an entry under the current unreleased/next version:

```
### Added
- Session recording: every MCP session is written to `.millipede/sessions/`
  (`meta.json` + `events.jsonl` + per-gesture screenshots). Disable with
  `MILLIPEDE_RECORD=0`.
- `millipede dashboard` — a local web report (Master–Detail) that replays a
  recorded session with screenshots, element overlays, network, logs, and routes.
- `note_result` MCP tool — records a pass/fail verdict into the session.
- Probe `snapshot` now returns the logical `screen` size (probe 0.5.0) for exact
  overlay alignment.
```

- [ ] **Step 4: Verify the whole suite is green**

Run: `cd packages/millipede_cli && dart test && cd ../millipede_probe && flutter test`
Expected: all CLI and probe tests pass.

- [ ] **Step 5: Commit**

```bash
git add .gitignore README.md CHANGELOG.md packages/millipede_cli/README.md
git commit -m "docs: document millipede dashboard + session recording"
```

---

## Self-Review

**1. Spec coverage:**
- §5 Recorder (files, event schema, hook, lifecycle, `note_result`, `MILLIPEDE_RECORD`) → Tasks 2, 3, 4. ✅
- §5 append-only JSONL + atomic `meta.json` → Task 2 (`_writeMeta` temp+rename; `openWrite` append). ✅
- §6 command, routes, no-build assets, sanitisation, empty/malformed handling → Tasks 5, 6, 7, 8. ✅
- §7 Master–Detail, overlay (acted-only + toggle), tabs, nearest-verification sourcing, graceful degradation → Task 6 (report JS). ✅
- §7 overlay coordinate `screen{w,h}` + probe 0.5.0 + degradation → Task 9 + report JS `if(!screen) return`. ✅
- §8 edge cases (screenshot failure, disabled, corrupt line, port-in-use, empty) → Task 2/3 (try/catch, disabled), Task 7 (`_listSessions`/`_readSession` skips), Task 8 (`SocketException`). ✅
- §9 tests → Tasks 2, 3, 5, 6, 7, 8, 9 each ship tests. ✅
- §10 rollout order → Tasks 1–10 follow it. ✅

**2. Placeholder scan:** No TBD/TODO; every code step contains complete code. Manual verification steps (Task 4 §3, Task 8 §6) are explicit commands with expected results, not vague "test it". ✅

**3. Type consistency:**
- `SessionRecorder` constructor + `start`/`record`/`captureShot`/`recordVerdict`/`finish`/`wrap` names match across Tasks 2–4. ✅
- `record(...)` named params (`tool`, `args`, `ok`, `elapsedMs`, `payload`, `shot`, `error`) identical in Task 2 impl and Task 3 caller. ✅
- `captureShot(_seq + 1)` aligns the shot filename with the event `seq` incremented inside `record`. ✅
- `DashboardServer.bind` / `port` / `close` consistent Tasks 7–8; `runDashboard` / `dashboardUrl` consistent Task 8. ✅
- Report JS reads `result.elements` / `result.screen` / `result.requests` / `result.logs` — matching the probe payloads recorded verbatim as `event.result` (Task 3 stores `result.payload`). ✅
