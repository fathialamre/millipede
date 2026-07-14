# Millipede MVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the millipede MVP — an in-app Flutter probe + MCP CLI that lets an AI agent boot, perceive, drive, and verify a live Flutter app on the iOS Simulator.

**Architecture:** Two packages in a pub workspace. `millipede_probe` registers `ext.millipede.*` Dart VM service extensions inside the app (perception, gestures, logs, network, routes, screenshot). `millipede_cli` runs `flutter run --debug --machine`, connects to the VM service WebSocket via `package:vm_service`, and exposes 10 MCP tools over a hand-rolled newline-delimited JSON-RPC stdio server (no external MCP dependency).

**Tech Stack:** Dart 3.11.5 / Flutter 3.41.9, `package:vm_service`, `flutter_test`, pub workspaces.

**Spec:** `docs/superpowers/specs/2026-07-14-millipede-design.md`

## Global Constraints

- Dart SDK floor: `^3.11.0`. Flutter: 3.41.9 installed at `/Users/alamre/development/flutter/bin` (NOT on PATH — every shell command below that calls `flutter` or `dart` must first run `export PATH="/Users/alamre/development/flutter/bin:$PATH"`).
- Public API prefix: `Milli` (`MilliProbe`, `MilliLog`, …). Packages: `millipede_probe`, `millipede_cli`. Service extensions: `ext.millipede.<name>`.
- `MilliProbe.install()` must be a complete no-op when `kReleaseMode` is true.
- Probe never returns the raw widget tree — only denoised elements (~15–25/screen).
- Element ids: `m<N>` with a monotonically increasing counter per app session (never reset), so a stale id can never collide with a live one. Registry is cleared on every snapshot; acting on an id not in the current registry (or whose Element is unmounted) returns a structured `stale_element` error.
- Service-extension params arrive as `Map<String, String>` (VM service constraint) — all params are flat strings; numbers sent as decimal strings.
- All MCP tool results are compact JSON text content; `screenshot` returns MCP image content (base64 PNG).
- iOS Simulator for e2e: iPhone 17 Pro, UDID `381568F1-2A0E-4EF4-A14D-968A28004B85`.
- TDD: every task writes the failing test first. Commit at the end of every task.
- Run probe tests with `flutter test`, CLI tests with `dart test` (from the package dir).

## File Structure

```
millipede/
├─ pubspec.yaml                                  # workspace root
├─ packages/millipede_probe/
│  ├─ pubspec.yaml
│  ├─ lib/millipede_probe.dart                   # public exports only
│  └─ lib/src/
│     ├─ probe.dart                              # MilliProbe.install(), routeObserver
│     ├─ log_collector.dart                      # LogCollector + MilliLog
│     ├─ network_collector.dart                  # NetworkCollector + HttpOverrides wrapper
│     ├─ element_registry.dart                   # id → Element map, stale detection
│     ├─ tree_reader.dart                        # TreeReader + Denoiser
│     ├─ gesture_driver.dart                     # tap / type / scroll
│     ├─ route_tracker.dart                      # MilliRouteObserver + waitForRoute
│     ├─ screenshot.dart                         # root-layer PNG capture
│     └─ dispatcher.dart                         # method map + registerExtension wiring
│  └─ test/ (mirrors src/)
├─ packages/millipede_cli/
│  ├─ pubspec.yaml
│  ├─ bin/millipede_cli.dart                     # entry: args + stdin/stdout wiring
│  └─ lib/src/
│     ├─ mcp_server.dart                         # newline JSON-RPC 2.0 + tools/list|call
│     ├─ run_event_parser.dart                   # flutter run --machine event parsing
│     ├─ app_runner.dart                         # process lifecycle
│     ├─ vm_bridge.dart                          # vm_service connection + callExt
│     └─ tools.dart                              # 10 MCP tool definitions + handlers
│  └─ test/ (mirrors src/, plus fixtures/fake_flutter.dart)
└─ examples/demo_app/                            # login + tabs + list + local HTTP server
   └─ tool/e2e.dart                              # scripted MCP client, no AI
```

Each `lib/src/` file has one responsibility and its own test file. Later tasks consume earlier tasks only through the interfaces listed in their **Interfaces** block.

---

### Task 1: Workspace scaffold + both package skeletons

**Files:**
- Create: `pubspec.yaml` (root)
- Create: `packages/millipede_probe/pubspec.yaml`, `packages/millipede_probe/lib/millipede_probe.dart`, `packages/millipede_probe/analysis_options.yaml`
- Create: `packages/millipede_cli/pubspec.yaml`, `packages/millipede_cli/analysis_options.yaml`, `packages/millipede_cli/bin/millipede_cli.dart` (placeholder main)
- Create: `.gitignore`

**Interfaces:**
- Produces: resolvable workspace; `package:millipede_probe/millipede_probe.dart` importable from Flutter code; `package:millipede_cli` runnable.

- [ ] **Step 1: Write root workspace pubspec**

`pubspec.yaml`:
```yaml
name: millipede_workspace
publish_to: none
environment:
  sdk: ^3.11.0
workspace:
  - packages/millipede_probe
  - packages/millipede_cli
```

- [ ] **Step 2: Write probe package skeleton**

`packages/millipede_probe/pubspec.yaml`:
```yaml
name: millipede_probe
description: In-app probe that lets AI agents perceive, drive, and verify a live Flutter app via ext.millipede.* VM service extensions.
version: 0.1.0
publish_to: none
resolution: workspace
environment:
  sdk: ^3.11.0
  flutter: ">=3.41.0"
dependencies:
  flutter:
    sdk: flutter
dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
```

`packages/millipede_probe/analysis_options.yaml`:
```yaml
include: package:flutter_lints/flutter.yaml
```

`packages/millipede_probe/lib/millipede_probe.dart`:
```dart
/// Millipede probe — install with [MilliProbe.install] before runApp().
library;

// Exports are added as src files land in later tasks.
```

- [ ] **Step 3: Write CLI package skeleton**

`packages/millipede_cli/pubspec.yaml`:
```yaml
name: millipede_cli
description: MCP server that boots a Flutter app and drives it through the millipede probe.
version: 0.1.0
publish_to: none
resolution: workspace
environment:
  sdk: ^3.11.0
executables:
  millipede_cli: millipede_cli
dependencies:
  vm_service: ^15.0.0
dev_dependencies:
  test: ^1.25.0
  lints: ^6.0.0
```

`packages/millipede_cli/analysis_options.yaml`:
```yaml
include: package:lints/recommended.yaml
```

`packages/millipede_cli/bin/millipede_cli.dart`:
```dart
void main(List<String> args) {
  // Wired up in Task 13.
}
```

`.gitignore` (root):
```
.dart_tool/
build/
.idea/
*.iml
pubspec.lock
```

- [ ] **Step 4: Resolve the workspace and verify**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede && flutter pub get
```
Expected: `Got dependencies!` with no resolution errors (workspace lists both packages). If `vm_service: ^15.0.0` fails to resolve, run `cd packages/millipede_cli && dart pub add vm_service` to take the current version and keep whatever constraint it writes.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "chore: scaffold pub workspace with probe and cli packages"
```

---

### Task 2: LogCollector + MilliLog (probe)

**Files:**
- Create: `packages/millipede_probe/lib/src/log_collector.dart`
- Modify: `packages/millipede_probe/lib/millipede_probe.dart` (add export)
- Test: `packages/millipede_probe/test/log_collector_test.dart`

**Interfaces:**
- Produces:
  - `class LogCollector` — `LogCollector(int capacity)`, `static final LogCollector instance` (capacity 500), `void install()`, `void add(String level, String message)`, `List<Map<String, Object?>> tail(int limit)` (oldest→newest, each `{ts: ISO-8601 String, level: String, message: String}`).
  - `class MilliLog` — `static void info(String)`, `warn(String)`, `error(String)` → append to `LogCollector.instance`.
- Consumed by: Task 8 dispatcher (`logs` method), demo app (`MilliLog.info`).

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/log_collector_test.dart`:
```dart
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/log_collector.dart';

void main() {
  test('add + tail returns oldest→newest with fields', () {
    final c = LogCollector(10);
    c.add('info', 'first');
    c.add('error', 'second');
    final t = c.tail(10);
    expect(t.length, 2);
    expect(t[0]['message'], 'first');
    expect(t[1]['level'], 'error');
    expect(t[1]['ts'], isA<String>());
  });

  test('capacity drops oldest', () {
    final c = LogCollector(3);
    for (var i = 0; i < 5; i++) {
      c.add('info', 'msg$i');
    }
    final t = c.tail(10);
    expect(t.length, 3);
    expect(t.first['message'], 'msg2');
    expect(t.last['message'], 'msg4');
  });

  test('tail(limit) returns only the newest limit entries', () {
    final c = LogCollector(10);
    for (var i = 0; i < 5; i++) {
      c.add('info', 'msg$i');
    }
    final t = c.tail(2);
    expect(t.map((e) => e['message']), ['msg3', 'msg4']);
  });

  test('install captures debugPrint and FlutterError', () {
    final c = LogCollector(10);
    final prevPrint = debugPrint;
    final prevOnError = FlutterError.onError;
    c.install();
    debugPrint('hello from app');
    FlutterError.onError!(FlutterErrorDetails(exception: StateError('boom')));
    debugPrint = prevPrint;
    FlutterError.onError = prevOnError;
    final messages = c.tail(10).map((e) => e['message']).toList();
    expect(messages, contains('hello from app'));
    expect(messages.any((m) => (m! as String).contains('boom')), isTrue);
    final levels = c.tail(10).map((e) => e['level']).toList();
    expect(levels, contains('error'));
  });

  test('MilliLog routes to LogCollector.instance', () {
    MilliLog.warn('careful');
    expect(
      LogCollector.instance.tail(500).any(
          (e) => e['message'] == 'careful' && e['level'] == 'warn'),
      isTrue,
    );
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/log_collector_test.dart
```
Expected: FAIL — `Error: Couldn't resolve the package 'millipede_probe'` path `src/log_collector.dart` (file does not exist).

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/log_collector.dart`:
```dart
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Ring buffer of app log lines, fed by debugPrint, FlutterError, and MilliLog.
class LogCollector {
  LogCollector(this.capacity);

  static final LogCollector instance = LogCollector(500);

  final int capacity;
  final ListQueue<Map<String, Object?>> _entries = ListQueue();
  bool _installed = false;

  void install() {
    if (_installed) return;
    _installed = true;
    final prevPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) add('info', message);
      prevPrint(message, wrapWidth: wrapWidth);
    };
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      add('error', details.exceptionAsString());
      prevOnError?.call(details);
    };
  }

  void add(String level, String message) {
    if (_entries.length >= capacity) _entries.removeFirst();
    _entries.addLast({
      'ts': DateTime.now().toIso8601String(),
      'level': level,
      'message': message,
    });
  }

  List<Map<String, Object?>> tail(int limit) {
    final list = _entries.toList();
    return list.length <= limit ? list : list.sublist(list.length - limit);
  }
}

/// Explicit log API for apps under test.
abstract final class MilliLog {
  static void info(String message) => LogCollector.instance.add('info', message);
  static void warn(String message) => LogCollector.instance.add('warn', message);
  static void error(String message) => LogCollector.instance.add('error', message);
}
```

Append to `packages/millipede_probe/lib/millipede_probe.dart`:
```dart
export 'src/log_collector.dart' show LogCollector, MilliLog;
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!`

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): LogCollector ring buffer + MilliLog API"
```

---

### Task 3: NetworkCollector (probe)

**Files:**
- Create: `packages/millipede_probe/lib/src/network_collector.dart`
- Modify: `packages/millipede_probe/lib/millipede_probe.dart` (add export)
- Test: `packages/millipede_probe/test/network_collector_test.dart`

**Interfaces:**
- Produces:
  - `class NetworkCollector` — `NetworkCollector(int capacity)`, `static final NetworkCollector instance` (capacity 200), `void install()` (wraps `HttpOverrides.global`), `void record({required String method, required String url, required int status, required int durationMs, String? error})`, `List<Map<String, Object?>> tail(int limit)` (oldest→newest, each `{ts, method, url, status, durationMs, error?}`). Failed requests record `status: -1` + `error`.
- Consumed by: Task 8 dispatcher (`network` method). Covers every `dart:io` `HttpClient` user (`http`, Dio).

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/network_collector_test.dart`:
```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/network_collector.dart';

void main() {
  late HttpServer server;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      req.response.statusCode = req.uri.path == '/ok' ? 200 : 404;
      req.response.write('done');
      req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    HttpOverrides.global = null;
  });

  test('records method, url, status, duration for a real request', () async {
    final c = NetworkCollector(10);
    HttpOverrides.global = MilliHttpOverrides(collector: c);
    final client = HttpClient();
    final req = await client
        .getUrl(Uri.parse('http://127.0.0.1:${server.port}/ok'));
    final res = await req.close();
    await res.drain<void>();
    client.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final t = c.tail(10);
    expect(t.length, 1);
    expect(t[0]['method'], 'GET');
    expect(t[0]['url'], 'http://127.0.0.1:${server.port}/ok');
    expect(t[0]['status'], 200);
    expect(t[0]['durationMs'], isA<int>());
  });

  test('records non-2xx statuses', () async {
    final c = NetworkCollector(10);
    HttpOverrides.global = MilliHttpOverrides(collector: c);
    final client = HttpClient();
    final req = await client
        .getUrl(Uri.parse('http://127.0.0.1:${server.port}/missing'));
    final res = await req.close();
    await res.drain<void>();
    client.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.tail(10).single['status'], 404);
  });

  test('records connection failures as status -1 with error', () async {
    final c = NetworkCollector(10);
    HttpOverrides.global = MilliHttpOverrides(collector: c);
    final client = HttpClient();
    final deadPort = server.port; // grab a port then free it
    await server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0); // keep tearDown happy
    try {
      final req = await client
          .getUrl(Uri.parse('http://127.0.0.1:$deadPort/ok'));
      final res = await req.close();
      await res.drain<void>();
    } catch (_) {
      // expected — connection refused
    }
    client.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final t = c.tail(10);
    expect(t.length, 1);
    expect(t[0]['status'], -1);
    expect(t[0]['error'], isNotNull);
  });

  test('capacity drops oldest', () {
    final c = NetworkCollector(2);
    for (var i = 0; i < 3; i++) {
      c.record(method: 'GET', url: 'u$i', status: 200, durationMs: 1);
    }
    expect(c.tail(10).map((e) => e['url']), ['u1', 'u2']);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/network_collector_test.dart
```
Expected: FAIL — file `src/network_collector.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/network_collector.dart`:
```dart
import 'dart:collection';
import 'dart:io';

/// Ring buffer of HTTP calls made through dart:io HttpClient.
class NetworkCollector {
  NetworkCollector(this.capacity);

  static final NetworkCollector instance = NetworkCollector(200);

  final int capacity;
  final ListQueue<Map<String, Object?>> _records = ListQueue();

  void install() {
    HttpOverrides.global =
        MilliHttpOverrides(collector: this, previous: HttpOverrides.current);
  }

  void record({
    required String method,
    required String url,
    required int status,
    required int durationMs,
    String? error,
  }) {
    if (_records.length >= capacity) _records.removeFirst();
    _records.addLast({
      'ts': DateTime.now().toIso8601String(),
      'method': method,
      'url': url,
      'status': status,
      'durationMs': durationMs,
      if (error != null) 'error': error,
    });
  }

  List<Map<String, Object?>> tail(int limit) {
    final list = _records.toList();
    return list.length <= limit ? list : list.sublist(list.length - limit);
  }
}

class MilliHttpOverrides extends HttpOverrides {
  MilliHttpOverrides({required this.collector, this.previous});

  final NetworkCollector collector;
  final HttpOverrides? previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = previous?.createHttpClient(context) ??
        super.createHttpClient(context);
    return _RecordingHttpClient(inner, collector);
  }
}

/// Forwards everything to [_inner]; observes request completion via
/// HttpClientRequest.done so no request/response wrappers are needed.
class _RecordingHttpClient implements HttpClient {
  _RecordingHttpClient(this._inner, this._collector);

  final HttpClient _inner;
  final NetworkCollector _collector;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final sw = Stopwatch()..start();
    final upper = method.toUpperCase();
    try {
      final req = await _inner.openUrl(method, url);
      req.done.then((res) {
        _collector.record(
          method: upper,
          url: url.toString(),
          status: res.statusCode,
          durationMs: sw.elapsedMilliseconds,
        );
      }, onError: (Object e) {
        _collector.record(
          method: upper,
          url: url.toString(),
          status: -1,
          durationMs: sw.elapsedMilliseconds,
          error: e.toString(),
        );
      });
      return req;
    } catch (e) {
      _collector.record(
        method: upper,
        url: url.toString(),
        status: -1,
        durationMs: sw.elapsedMilliseconds,
        error: e.toString(),
      );
      rethrow;
    }
  }

  @override
  Future<HttpClientRequest> open(
          String method, String host, int port, String path) =>
      openUrl(method, Uri(scheme: 'http', host: host, port: port, path: path));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);

  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) =>
      _inner.maxConnectionsPerHost = value;
  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;
  @override
  set authenticate(
          Future<bool> Function(Uri url, String scheme, String? realm)? f) =>
      _inner.authenticate = f;
  @override
  void addCredentials(
          Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);
  @override
  set connectionFactory(
          Future<ConnectionTask<Socket>> Function(
                  Uri url, String? proxyHost, int? proxyPort)?
              f) =>
      _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set authenticateProxy(
          Future<bool> Function(
                  String host, int port, String scheme, String? realm)?
              f) =>
      _inner.authenticateProxy = f;
  @override
  void addProxyCredentials(String host, int port, String realm,
          HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  set badCertificateCallback(
          bool Function(X509Certificate cert, String host, int port)?
              callback) =>
      _inner.badCertificateCallback = callback;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;
  @override
  void close({bool force = false}) => _inner.close(force: force);
}
```

Append to `packages/millipede_probe/lib/millipede_probe.dart`:
```dart
export 'src/network_collector.dart' show NetworkCollector, MilliHttpOverrides;
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!` If the analyzer reports missing `HttpClient` interface members (SDK drift), add the missing forwarding member using the same one-line delegation pattern.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): NetworkCollector via HttpOverrides, records method/url/status/duration"
```

---

### Task 4: ElementRegistry + TreeReader/Denoiser (probe)

**Files:**
- Create: `packages/millipede_probe/lib/src/element_registry.dart`
- Create: `packages/millipede_probe/lib/src/tree_reader.dart`
- Test: `packages/millipede_probe/test/tree_reader_test.dart`

**Interfaces:**
- Produces:
  - `class ElementRegistry` — `static final ElementRegistry instance`, `int generation`, `void beginSnapshot()` (increments generation, clears map), `String register(Element e)` (returns `m<N>`, monotonic counter, never reset), `Element lookup(String id)` (throws `MilliStaleElementException` if id unknown or Element unmounted).
  - `class MilliStaleElementException implements Exception` — `final String id;` message tells the agent to take a new snapshot.
  - `class TreeReader` — `TreeReader(ElementRegistry registry)`, `Map<String, Object?> snapshot()` returning `{generation: int, elements: List<Map>}`. Each element: `{id, type, label?, text?, tappable?, editable?, scrollable?, rect: {x,y,w,h}}` (flags only present when true, ints rounded). Types: `button`, `iconButton`, `tappable`, `textField`, `text`, `icon`, `image`, `switch`, `checkbox`, `scrollable`.
- Consumes: nothing from earlier tasks.
- Consumed by: Task 5 GestureDriver (`ElementRegistry.lookup`), Task 8 dispatcher (`TreeReader.snapshot`).

**Denoise rules (the heart of millipede):**
- Walk the live Element tree from `WidgetsBinding.instance.rootElement`.
- Emit only: text, buttons (`ButtonStyleButton`, `IconButton`, `FloatingActionButton`, `CupertinoButton`, `InkWell`/`GestureDetector` with `onTap`), text fields (`TextField`, `CupertinoTextField`, bare `EditableText`), `Icon`, `Image`, `Switch`, `Checkbox`, `Scrollable`.
- Everything else (Padding, Center, Scaffold, ColoredBox, …) is skipped but descended into.
- A tappable **absorbs** its descendants: its label is the joined text of descendant `Text`/`Icon` widgets, and nothing inside it is emitted separately.
- A text field absorbs too: label from `InputDecoration.labelText ?? hintText` (or Cupertino `placeholder`), current value from the descendant `EditableText.controller.text`.
- Skip anything not visible: render object must be an attached `RenderBox` with a non-empty size whose global rect overlaps the screen.

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/tree_reader_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/tree_reader.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('denoises a login screen to labeled elements', (tester) async {
    await tester.pumpWidget(_wrap(Column(children: [
      const Text('Welcome'),
      const TextField(
          decoration: InputDecoration(labelText: 'Email')),
      TextField(
          controller: TextEditingController(text: 'secret'),
          decoration: const InputDecoration(hintText: 'Password')),
      ElevatedButton(onPressed: () {}, child: const Text('Login')),
    ])));
    final registry = ElementRegistry();
    final snap = TreeReader(registry).snapshot();
    final elements = (snap['elements']! as List).cast<Map<String, Object?>>();

    expect(elements.length, 4, reason: 'noise containers must be dropped');
    expect(elements.map((e) => e['type']).toSet(),
        {'text', 'textField', 'button'});

    final button =
        elements.singleWhere((e) => e['type'] == 'button');
    expect(button['label'], 'Login');
    expect(button['tappable'], true);
    // Button text absorbed — no standalone 'Login' text element.
    expect(
        elements.where(
            (e) => e['type'] == 'text' && e['text'] == 'Login'),
        isEmpty);

    final email = elements.singleWhere((e) => e['label'] == 'Email');
    expect(email['editable'], true);
    final password =
        elements.singleWhere((e) => e['label'] == 'Password');
    expect(password['text'], 'secret');

    for (final e in elements) {
      expect(e['id'], matches(RegExp(r'^m\d+$')));
      expect((e['rect']! as Map)['w'], greaterThan(0));
    }
  });

  testWidgets('ids are monotonic; stale ids throw after new snapshot',
      (tester) async {
    await tester.pumpWidget(_wrap(const Text('one')));
    final registry = ElementRegistry();
    final reader = TreeReader(registry);
    final first = (reader.snapshot()['elements']! as List)
        .cast<Map<String, Object?>>();
    final firstId = first.single['id']! as String;

    await tester.pumpWidget(_wrap(const Text('two')));
    final second = (reader.snapshot()['elements']! as List)
        .cast<Map<String, Object?>>();
    final secondId = second.single['id']! as String;

    expect(secondId, isNot(firstId), reason: 'counter never resets');
    expect(() => registry.lookup(firstId),
        throwsA(isA<MilliStaleElementException>()));
    expect(registry.lookup(secondId), isA<Object>());
  });

  testWidgets('offscreen elements are filtered out', (tester) async {
    await tester.pumpWidget(_wrap(SingleChildScrollView(
      child: Column(children: [
        const Text('above fold'),
        const SizedBox(height: 5000),
        const Text('below fold'),
      ]),
    )));
    final snap = TreeReader(ElementRegistry()).snapshot();
    final texts = (snap['elements']! as List)
        .cast<Map<String, Object?>>()
        .where((e) => e['type'] == 'text')
        .map((e) => e['text'])
        .toList();
    expect(texts, contains('above fold'));
    expect(texts, isNot(contains('below fold')));
  });

  testWidgets('long ListView stays compact and is marked scrollable',
      (tester) async {
    await tester.pumpWidget(_wrap(ListView.builder(
      itemCount: 100,
      itemBuilder: (_, i) => ListTile(title: Text('Item $i')),
    )));
    final elements = (TreeReader(ElementRegistry()).snapshot()['elements']!
            as List)
        .cast<Map<String, Object?>>();
    expect(elements.length, lessThan(30));
    expect(elements.any((e) => e['scrollable'] == true), isTrue);
    expect(
        elements.any((e) => e['text'] == 'Item 0'), isTrue);
  });

  testWidgets('switch is emitted as a tappable switch', (tester) async {
    await tester.pumpWidget(
        _wrap(Switch(value: true, onChanged: (_) {})));
    final elements = (TreeReader(ElementRegistry()).snapshot()['elements']!
            as List)
        .cast<Map<String, Object?>>();
    final sw = elements.singleWhere((e) => e['type'] == 'switch');
    expect(sw['tappable'], true);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/tree_reader_test.dart
```
Expected: FAIL — `element_registry.dart` / `tree_reader.dart` do not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/element_registry.dart`:
```dart
import 'package:flutter/widgets.dart';

/// Maps snapshot ids (m1, m2, …) to live Elements.
///
/// The counter is monotonic for the whole app session so a stale id can
/// never silently collide with a fresh element. beginSnapshot() clears the
/// map: only ids from the latest snapshot are actionable.
class ElementRegistry {
  static final ElementRegistry instance = ElementRegistry();

  int _counter = 0;
  int generation = 0;
  final Map<String, Element> _byId = {};

  void beginSnapshot() {
    generation++;
    _byId.clear();
  }

  String register(Element element) {
    final id = 'm${++_counter}';
    _byId[id] = element;
    return id;
  }

  Element lookup(String id) {
    final element = _byId[id];
    if (element == null || !element.mounted) {
      throw MilliStaleElementException(id);
    }
    return element;
  }
}

class MilliStaleElementException implements Exception {
  MilliStaleElementException(this.id);

  final String id;

  @override
  String toString() =>
      'stale_element: $id is not in the latest snapshot or its widget was '
      'rebuilt. Take a new snapshot and use a fresh id.';
}
```

`packages/millipede_probe/lib/src/tree_reader.dart`:
```dart
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'element_registry.dart';

enum _Kind { tappable, editable, text, icon, image, toggle, scrollable, none }

/// Walks the live element tree and produces a denoised, labeled element list.
class TreeReader {
  TreeReader(this.registry);

  final ElementRegistry registry;

  Map<String, Object?> snapshot() {
    registry.beginSnapshot();
    final elements = <Map<String, Object?>>[];
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) _visit(root, elements);
    return {'generation': registry.generation, 'elements': elements};
  }

  void _visit(Element element, List<Map<String, Object?>> out) {
    switch (_classify(element.widget)) {
      case _Kind.none:
        element.visitChildren((c) => _visit(c, out));
      case _Kind.scrollable:
        if (_isVisible(element)) {
          out.add(_info(element, 'scrollable', scrollable: true));
        }
        element.visitChildren((c) => _visit(c, out));
      case _Kind.tappable:
        if (_isVisible(element)) {
          out.add(_info(element, _tappableType(element.widget),
              tappable: true, label: _collectText(element)));
        }
      case _Kind.toggle:
        if (_isVisible(element)) {
          out.add(_info(element,
              element.widget is Checkbox ? 'checkbox' : 'switch',
              tappable: true));
        }
      case _Kind.editable:
        if (_isVisible(element)) {
          out.add(_info(element, 'textField',
              editable: true,
              label: _fieldLabel(element.widget),
              text: _fieldValue(element)));
        }
      case _Kind.text:
        if (_isVisible(element)) {
          final w = element.widget;
          final content = w is Text
              ? (w.data ?? w.textSpan?.toPlainText())
              : (w as RichText).text.toPlainText();
          out.add(_info(element, 'text', text: content));
        }
      case _Kind.icon:
        if (_isVisible(element)) {
          final icon = element.widget as Icon;
          out.add(_info(element, 'icon',
              label: icon.semanticLabel ?? icon.icon?.toString()));
        }
      case _Kind.image:
        if (_isVisible(element)) {
          final image = element.widget as Image;
          out.add(_info(element, 'image', label: image.semanticLabel));
        }
    }
  }

  _Kind _classify(Widget w) {
    if (w is TextField || w is CupertinoTextField || w is EditableText) {
      return _Kind.editable;
    }
    if (w is ButtonStyleButton ||
        w is IconButton ||
        w is FloatingActionButton ||
        w is CupertinoButton) {
      return _Kind.tappable;
    }
    // InkResponse covers InkWell AND material internals like
    // BottomNavigationBar tab targets.
    if (w is InkResponse && w.onTap != null) return _Kind.tappable;
    if (w is GestureDetector && w.onTap != null) return _Kind.tappable;
    if (w is Switch || w is Checkbox) return _Kind.toggle;
    if (w is Text || w is RichText) return _Kind.text;
    if (w is Icon) return _Kind.icon;
    if (w is Image) return _Kind.image;
    if (w is Scrollable) return _Kind.scrollable;
    return _Kind.none;
  }

  String _tappableType(Widget w) {
    if (w is IconButton) return 'iconButton';
    if (w is InkWell || w is GestureDetector) return 'tappable';
    return 'button';
  }

  bool _isVisible(Element element) {
    final ro = element.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
      return false;
    }
    final rect =
        MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
    final screen = Offset.zero &
        RendererBinding.instance.renderViews.first.size;
    return rect.overlaps(screen);
  }

  Map<String, Object?> _info(
    Element element,
    String type, {
    String? label,
    String? text,
    bool tappable = false,
    bool editable = false,
    bool scrollable = false,
  }) {
    final id = registry.register(element);
    final box = element.renderObject! as RenderBox;
    final rect =
        MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    return {
      'id': id,
      'type': type,
      if (label != null && label.isNotEmpty) 'label': label,
      if (text != null) 'text': text,
      if (tappable) 'tappable': true,
      if (editable) 'editable': true,
      if (scrollable) 'scrollable': true,
      'rect': {
        'x': rect.left.round(),
        'y': rect.top.round(),
        'w': rect.width.round(),
        'h': rect.height.round(),
      },
    };
  }

  String? _collectText(Element element) {
    final parts = <String>[];
    void walk(Element e) {
      final w = e.widget;
      if (w is Text && w.data != null) {
        parts.add(w.data!);
      } else if (w is Icon && w.semanticLabel != null) {
        parts.add(w.semanticLabel!);
      } else if (w is Tooltip) {
        parts.add(w.message ?? '');
      }
      e.visitChildren(walk);
    }

    element.visitChildren(walk);
    if (parts.isEmpty && element.widget is IconButton) {
      final tooltip = (element.widget as IconButton).tooltip;
      if (tooltip != null) parts.add(tooltip);
    }
    final joined = parts.where((p) => p.isNotEmpty).join(' ');
    return joined.isEmpty ? null : joined;
  }

  String? _fieldLabel(Widget w) {
    if (w is TextField) {
      return w.decoration?.labelText ?? w.decoration?.hintText;
    }
    if (w is CupertinoTextField) return w.placeholder;
    return null;
  }

  String? _fieldValue(Element element) {
    if (element.widget case final EditableText w) return w.controller.text;
    String? value;
    void walk(Element e) {
      if (value != null) return;
      final w = e.widget;
      if (w is EditableText) {
        value = w.controller.text;
      } else {
        e.visitChildren(walk);
      }
    }

    element.visitChildren(walk);
    return value;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!`
Notes if a test fails:
- Element count off by one usually means a widget wasn't absorbed (e.g. `ListTile` wraps `InkWell` — a tile emits as `tappable` and absorbs its `Text`, which is correct and the ListView test accounts for it).
- `renderViews.first` throws on empty → guard exists via `rootElement == null` check only; inside `testWidgets` a view always exists.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): ElementRegistry + TreeReader with denoise, absorption, visibility filter"
```

---

### Task 5: GestureDriver (probe)

**Files:**
- Create: `packages/millipede_probe/lib/src/gesture_driver.dart`
- Test: `packages/millipede_probe/test/gesture_driver_test.dart`

**Interfaces:**
- Consumes: `ElementRegistry.lookup(String) → Element`, `MilliStaleElementException` (Task 4).
- Produces:
  - `class GestureDriver` — `GestureDriver(ElementRegistry registry)`;
    `Future<Map<String, Object?>> tap(String id)` → `{tapped: id, at: {x,y}}`;
    `Future<Map<String, Object?>> type(String id, String text)` → `{typed: text, into: id}`;
    `Future<Map<String, Object?>> scroll(String id, double dy)` → `{scrolled: id, dy}` (dy > 0 scrolls content down, i.e. finger drags up).
  - `class MilliActionException implements Exception` — `MilliActionException(String code, String message)`, e.g. code `not_editable`.
  - All actions auto-`Scrollable.ensureVisible` the target first; real pointer events through `GestureBinding.instance.handlePointerEvent` (same hit-test path as a finger). Typing focuses via `EditableTextState.requestKeyboard()` then `updateEditingValue` (same path as the platform keyboard).
- Consumed by: Task 8 dispatcher.

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/gesture_driver_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/gesture_driver.dart';
import 'package:millipede_probe/src/tree_reader.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

/// Snapshot and return the id of the first element matching [type].
String _idOf(ElementRegistry registry, String type) {
  final elements = (TreeReader(registry).snapshot()['elements']! as List)
      .cast<Map<String, Object?>>();
  return elements.firstWhere((e) => e['type'] == type)['id']! as String;
}

/// Await [action] while pumping frames so endOfFrame/animations complete.
Future<T> _pumped<T>(WidgetTester tester, Future<T> action) async {
  T? result;
  var done = false;
  action.then((r) {
    result = r;
    done = true;
  });
  for (var i = 0; i < 60 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'action did not complete within 60 frames');
  return result as T;
}

void main() {
  testWidgets('tap fires onPressed via real pointer events', (tester) async {
    var tapped = false;
    await tester.pumpWidget(_wrap(Center(
      child: ElevatedButton(
          onPressed: () => tapped = true, child: const Text('Go')),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'button');
    await _pumped(tester, GestureDriver(registry).tap(id));
    expect(tapped, isTrue);
  });

  testWidgets('type focuses the field and fills it', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_wrap(TextField(
        controller: controller,
        decoration: const InputDecoration(labelText: 'Email'))));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'textField');
    await _pumped(
        tester, GestureDriver(registry).type(id, 'user@demo.com'));
    expect(controller.text, 'user@demo.com');
  });

  testWidgets('scroll moves a ListView', (tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(_wrap(ListView.builder(
      controller: controller,
      itemCount: 100,
      itemBuilder: (_, i) => SizedBox(height: 48, child: Text('Item $i')),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'scrollable');
    await _pumped(tester, GestureDriver(registry).scroll(id, 300));
    expect(controller.offset, greaterThan(100));
  });

  testWidgets('tap auto-scrolls an off-viewport (but mounted) target',
      (tester) async {
    var tapped = false;
    final scrollController = ScrollController();
    await tester.pumpWidget(_wrap(SingleChildScrollView(
      controller: scrollController,
      child: Column(children: [
        ElevatedButton(
            onPressed: () => tapped = true, child: const Text('Buy')),
        const SizedBox(height: 3000),
      ]),
    )));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'button');
    scrollController.jumpTo(2000); // button scrolled out of view, still mounted
    await tester.pump();
    await _pumped(tester, GestureDriver(registry).tap(id));
    expect(tapped, isTrue);
  });

  testWidgets('unknown id throws MilliStaleElementException', (tester) async {
    await tester.pumpWidget(_wrap(const Text('x')));
    final driver = GestureDriver(ElementRegistry());
    expect(() => driver.tap('m999'),
        throwsA(isA<MilliStaleElementException>()));
  });

  testWidgets('type on a non-editable throws MilliActionException',
      (tester) async {
    await tester.pumpWidget(_wrap(const Text('just text')));
    final registry = ElementRegistry();
    final id = _idOf(registry, 'text');
    await expectLater(GestureDriver(registry).type(id, 'nope'),
        throwsA(isA<MilliActionException>()));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/gesture_driver_test.dart
```
Expected: FAIL — `gesture_driver.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/gesture_driver.dart`:
```dart
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'element_registry.dart';

class MilliActionException implements Exception {
  MilliActionException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// Synthesizes real gestures against registry elements.
class GestureDriver {
  GestureDriver(this.registry);

  final ElementRegistry registry;

  // High base so synthetic pointers never collide with real ones.
  static int _pointerId = 42000;

  Future<Map<String, Object?>> tap(String id) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final center = _centerOf(element, id);
    final pointer = ++_pointerId;
    GestureBinding.instance
        .handlePointerEvent(PointerDownEvent(pointer: pointer, position: center));
    GestureBinding.instance
        .handlePointerEvent(PointerUpEvent(pointer: pointer, position: center));
    await SchedulerBinding.instance.endOfFrame;
    return {
      'tapped': id,
      'at': {'x': center.dx.round(), 'y': center.dy.round()},
    };
  }

  Future<Map<String, Object?>> type(String id, String text) async {
    final element = registry.lookup(id);
    await _ensureVisible(element);
    final state = _editableStateOf(element);
    if (state == null) {
      throw MilliActionException(
          'not_editable', '$id is not a text field. Take a new snapshot.');
    }
    state.requestKeyboard();
    state.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await SchedulerBinding.instance.endOfFrame;
    return {'typed': text, 'into': id};
  }

  Future<Map<String, Object?>> scroll(String id, double dy) async {
    final element = registry.lookup(id);
    final start = _centerOf(element, id);
    final pointer = ++_pointerId;
    final binding = GestureBinding.instance;
    binding.handlePointerEvent(
        PointerDownEvent(pointer: pointer, position: start));
    const steps = 8;
    final delta = Offset(0, -dy / steps);
    var position = start;
    for (var i = 0; i < steps; i++) {
      position += delta;
      binding.handlePointerEvent(PointerMoveEvent(
          pointer: pointer, position: position, delta: delta));
      await SchedulerBinding.instance.endOfFrame;
    }
    binding.handlePointerEvent(
        PointerUpEvent(pointer: pointer, position: position));
    await SchedulerBinding.instance.endOfFrame;
    return {'scrolled': id, 'dy': dy};
  }

  Offset _centerOf(Element element, String id) {
    final ro = element.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) {
      throw MilliStaleElementException(id);
    }
    return MatrixUtils.transformPoint(
        ro.getTransformTo(null), ro.size.center(Offset.zero));
  }

  Future<void> _ensureVisible(Element element) async {
    try {
      await Scrollable.ensureVisible(element,
          alignment: 0.5, duration: const Duration(milliseconds: 100));
    } on Object {
      // No enclosing scrollable, or it is not scrollable right now — the
      // subsequent hit test will surface a real failure if there is one.
    }
  }

  EditableTextState? _editableStateOf(Element element) {
    if (element is StatefulElement && element.state is EditableTextState) {
      return element.state as EditableTextState;
    }
    EditableTextState? found;
    void walk(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is EditableTextState) {
        found = e.state as EditableTextState;
      } else {
        e.visitChildren(walk);
      }
    }

    element.visitChildren(walk);
    return found;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!`
Notes if a test fails:
- Scroll asserting `offset == 0`: drag recognizer needs the first move to exceed touch slop (18 px) — with `dy=300` and 8 steps each move is 37.5 px, fine. If a fling overshoots, the assertion is `greaterThan(100)`, direction-only, so it still passes.
- `endOfFrame` never completing means the test forgot `_pumped` — every driver call in tests goes through `_pumped`.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): GestureDriver with real pointer taps, keyboard-path typing, drag scrolling"
```

---

### Task 6: RouteTracker + MilliRouteObserver (probe)

**Files:**
- Create: `packages/millipede_probe/lib/src/route_tracker.dart`
- Test: `packages/millipede_probe/test/route_tracker_test.dart`

**Interfaces:**
- Produces:
  - `class RouteTracker` — `static final RouteTracker instance`; `String get current` (starts `'<unknown>'`); `void onRouteChanged(String name)`; `Future<Map<String, Object?>> waitForRoute({int timeoutMs = 10000, int quietMs = 300})` → waits until the route *changes from its value at call time* and then stays quiet for `quietMs`; returns `{route, changed: true}`. On timeout: `{route, changed: <whether it differs from call time>}` — never hangs.
  - `class MilliRouteObserver extends NavigatorObserver` — `MilliRouteObserver(RouteTracker tracker)`; reports the new top route on push/pop/replace/remove. Route name: `route.settings.name ?? '<${route.runtimeType}>'`.
- Consumed by: Task 8 dispatcher (`route`, `waitForRoute` methods + route field in snapshots); app developers register `MilliProbe.routeObserver` in `navigatorObservers`.

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/route_tracker_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/route_tracker.dart';

void main() {
  test('waitForRoute resolves after a change settles', () async {
    final tracker = RouteTracker();
    tracker.onRouteChanged('/login');
    final future = tracker.waitForRoute(timeoutMs: 3000, quietMs: 100);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    tracker.onRouteChanged('/home');
    final result = await future;
    expect(result['route'], '/home');
    expect(result['changed'], true);
  });

  test('waitForRoute times out as unchanged when nothing navigates',
      () async {
    final tracker = RouteTracker();
    tracker.onRouteChanged('/login');
    final result =
        await tracker.waitForRoute(timeoutMs: 300, quietMs: 100);
    expect(result['route'], '/login');
    expect(result['changed'], false);
  });

  test('rapid changes only settle after quiet period', () async {
    final tracker = RouteTracker();
    tracker.onRouteChanged('/a');
    final future = tracker.waitForRoute(timeoutMs: 3000, quietMs: 200);
    tracker.onRouteChanged('/b');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    tracker.onRouteChanged('/c'); // resets the quiet window
    final result = await future;
    expect(result['route'], '/c');
    expect(result['changed'], true);
  });

  testWidgets('MilliRouteObserver tracks push and pop', (tester) async {
    final tracker = RouteTracker();
    final observer = MilliRouteObserver(tracker);
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [observer],
      routes: {
        '/': (_) => Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.pushNamed(context, '/second'),
                child: const Text('go'),
              ),
            ),
        '/second': (_) => const Text('second'),
      },
    ));
    expect(tracker.current, '/');
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(tracker.current, '/second');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(tracker.current, '/');
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/route_tracker_test.dart
```
Expected: FAIL — `route_tracker.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/route_tracker.dart`:
```dart
import 'package:flutter/widgets.dart';

/// Tracks the current top route and lets callers await navigation settling.
class RouteTracker {
  static final RouteTracker instance = RouteTracker();

  String _current = '<unknown>';
  DateTime _lastChangeAt = DateTime.now();

  String get current => _current;

  void onRouteChanged(String name) {
    _current = name;
    _lastChangeAt = DateTime.now();
  }

  Future<Map<String, Object?>> waitForRoute({
    int timeoutMs = 10000,
    int quietMs = 300,
  }) async {
    final startRoute = _current;
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsedMilliseconds < timeoutMs) {
      final changed = _current != startRoute;
      final quietFor =
          DateTime.now().difference(_lastChangeAt).inMilliseconds;
      if (changed && quietFor >= quietMs) {
        return {'route': _current, 'changed': true};
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return {'route': _current, 'changed': _current != startRoute};
  }
}

/// Register in MaterialApp.navigatorObservers (via MilliProbe.routeObserver).
class MilliRouteObserver extends NavigatorObserver {
  MilliRouteObserver(this.tracker);

  final RouteTracker tracker;

  String _name(Route<dynamic>? route) =>
      route?.settings.name ?? '<${route?.runtimeType ?? 'none'}>';

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      tracker.onRouteChanged(_name(route));

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      tracker.onRouteChanged(_name(previousRoute));

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      tracker.onRouteChanged(_name(newRoute));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      tracker.onRouteChanged(_name(previousRoute));
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!` (The three plain `test()` bodies use real async and need no pumping; the `testWidgets` one uses tap/pumpAndSettle only.)

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): RouteTracker with settle-aware waitForRoute + MilliRouteObserver"
```

---

### Task 7: Screenshot capture (probe)

**Files:**
- Create: `packages/millipede_probe/lib/src/screenshot.dart`
- Test: `packages/millipede_probe/test/screenshot_test.dart`

**Interfaces:**
- Consumes: `MilliActionException` (Task 5).
- Produces: `class ScreenshotCapture` — `Future<String> capturePngBase64()` capturing the root render view's layer tree. Throws `MilliActionException('screenshot_unavailable', …)` when the root layer is missing (profile mode).
- Consumed by: Task 8 dispatcher (`screenshot` method).

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/screenshot_test.dart`:
```dart
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/screenshot.dart';

void main() {
  testWidgets('captures the root view as a PNG', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: Text('shot me')))));
    final b64 = await tester.runAsync(
        () => ScreenshotCapture().capturePngBase64());
    final bytes = base64Decode(b64!);
    expect(bytes.length, greaterThan(100));
    // PNG magic number.
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/screenshot_test.dart
```
Expected: FAIL — `screenshot.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/screenshot.dart`:
```dart
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'gesture_driver.dart' show MilliActionException;

/// Captures the root render view as a base64 PNG.
///
/// Uses the debug layer tree, which exists in debug builds (the only place
/// the probe is active) but not in profile/release.
class ScreenshotCapture {
  Future<String> capturePngBase64() async {
    final view = RendererBinding.instance.renderViews.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) {
      throw MilliActionException('screenshot_unavailable',
          'Root layer not available — screenshots require a debug build.');
    }
    final image = await layer.toImage(Offset.zero & view.size);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw MilliActionException(
            'screenshot_unavailable', 'PNG encoding returned null.');
      }
      return base64Encode(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!` (`tester.runAsync` is required — PNG encoding is real async I/O.)

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): root-layer PNG screenshot capture"
```

---

### Task 8: MilliDispatcher + MilliProbe.install() (probe assembly)

**Files:**
- Create: `packages/millipede_probe/lib/src/dispatcher.dart`
- Create: `packages/millipede_probe/lib/src/probe.dart`
- Modify: `packages/millipede_probe/lib/millipede_probe.dart` (final export list)
- Test: `packages/millipede_probe/test/dispatcher_test.dart`

**Interfaces:**
- Consumes: everything from Tasks 2–7.
- Produces:
  - `class MilliDispatcher` — constructor with optional named overrides `{ElementRegistry? registry, TreeReader? reader, GestureDriver? driver, LogCollector? logs, NetworkCollector? network, RouteTracker? routes, ScreenshotCapture? screenshots}` (defaults = the singletons; reader/driver built on the same registry); `Future<Map<String, Object?>> handle(String method, Map<String, String> params)`; `void registerExtensions()` (registers every method as `ext.millipede.<method>`).
  - Methods: `ping`, `snapshot`, `tap`, `type`, `scroll`, `route`, `waitForRoute`, `logs`, `network`, `screenshot`.
  - Errors are returned **in-band** as `{error: {code, message}}` (codes: `unknown_method`, `missing_param`, `stale_element`, `not_editable`, `screenshot_unavailable`, `probe_error`) so the CLI always receives one uniform JSON shape.
  - `abstract final class MilliProbe` — `static void install()` (no-op on `kReleaseMode` or double call), `static final MilliRouteObserver routeObserver`.
- Consumed by: Task 12 VmBridge (calls `ext.millipede.*`), demo app.

- [ ] **Step 1: Write the failing test**

`packages/millipede_probe/test/dispatcher_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/dispatcher.dart';
import 'package:millipede_probe/src/element_registry.dart';
import 'package:millipede_probe/src/route_tracker.dart';

MilliDispatcher _fresh() {
  final registry = ElementRegistry();
  return MilliDispatcher(registry: registry, routes: RouteTracker());
}

void main() {
  testWidgets('snapshot returns elements plus current route', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('hello'))));
    final d = _fresh();
    final result = await d.handle('snapshot', {});
    expect(result['route'], isA<String>());
    expect((result['elements']! as List), isNotEmpty);
  });

  testWidgets('tap through the dispatcher fires the button', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ElevatedButton(
                onPressed: () => tapped = true,
                child: const Text('Go')))));
    final d = _fresh();
    final snap = await d.handle('snapshot', {});
    final id = ((snap['elements']! as List).cast<Map<String, Object?>>())
        .firstWhere((e) => e['type'] == 'button')['id']! as String;
    final tapFuture = d.handle('tap', {'id': id});
    await tester.pump(const Duration(milliseconds: 100));
    final result = await tapFuture;
    expect(result.containsKey('error'), isFalse, reason: '$result');
    expect(tapped, isTrue);
  });

  testWidgets('stale id returns structured stale_element error',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('x')));
    final d = _fresh();
    final result = await d.handle('tap', {'id': 'm999'});
    expect((result['error']! as Map)['code'], 'stale_element');
  });

  testWidgets('unknown method and missing param are structured errors',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('x')));
    final d = _fresh();
    expect(((await d.handle('teleport', {}))['error']! as Map)['code'],
        'unknown_method');
    expect(((await d.handle('tap', {}))['error']! as Map)['code'],
        'missing_param');
  });

  testWidgets('logs and network methods return tails', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('x')));
    final d = _fresh();
    final logs = await d.handle('logs', {'limit': '5'});
    expect(logs['logs'], isA<List<Object?>>());
    final net = await d.handle('network', {});
    expect(net['requests'], isA<List<Object?>>());
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test test/dispatcher_test.dart
```
Expected: FAIL — `dispatcher.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_probe/lib/src/dispatcher.dart`:
```dart
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/scheduler.dart';

import 'element_registry.dart';
import 'gesture_driver.dart';
import 'log_collector.dart';
import 'network_collector.dart';
import 'route_tracker.dart';
import 'screenshot.dart';
import 'tree_reader.dart';

const String probeVersion = '0.1.0';

typedef _Handler = Future<Map<String, Object?>> Function(
    Map<String, String> params);

/// Routes ext.millipede.* calls to the probe units and shapes all errors
/// into one in-band JSON form: {error: {code, message}}.
class MilliDispatcher {
  MilliDispatcher({
    ElementRegistry? registry,
    TreeReader? reader,
    GestureDriver? driver,
    LogCollector? logs,
    NetworkCollector? network,
    RouteTracker? routes,
    ScreenshotCapture? screenshots,
  })  : _registry = registry ?? ElementRegistry.instance,
        _logs = logs ?? LogCollector.instance,
        _network = network ?? NetworkCollector.instance,
        _routes = routes ?? RouteTracker.instance,
        _screenshots = screenshots ?? ScreenshotCapture() {
    _reader = reader ?? TreeReader(_registry);
    _driver = driver ?? GestureDriver(_registry);
  }

  final ElementRegistry _registry;
  late final TreeReader _reader;
  late final GestureDriver _driver;
  final LogCollector _logs;
  final NetworkCollector _network;
  final RouteTracker _routes;
  final ScreenshotCapture _screenshots;

  Map<String, _Handler> get _handlers => {
        'ping': (_) async => {'ok': true, 'version': probeVersion},
        'snapshot': (_) async {
          await _outsideFrame();
          final snap = _reader.snapshot();
          snap['route'] = _routes.current;
          return snap;
        },
        'tap': (p) async {
          await _outsideFrame();
          return _driver.tap(_required(p, 'id'));
        },
        'type': (p) async {
          await _outsideFrame();
          return _driver.type(_required(p, 'id'), p['text'] ?? '');
        },
        'scroll': (p) async {
          await _outsideFrame();
          return _driver.scroll(
              _required(p, 'id'), double.parse(p['dy'] ?? '300'));
        },
        'route': (_) async => {'route': _routes.current},
        'waitForRoute': (p) => _routes.waitForRoute(
              timeoutMs: int.parse(p['timeoutMs'] ?? '10000'),
              quietMs: int.parse(p['quietMs'] ?? '300'),
            ),
        'logs': (p) async =>
            {'logs': _logs.tail(int.parse(p['limit'] ?? '50'))},
        'network': (p) async =>
            {'requests': _network.tail(int.parse(p['limit'] ?? '30'))},
        'screenshot': (_) async =>
            {'png': await _screenshots.capturePngBase64()},
      };

  Future<Map<String, Object?>> handle(
      String method, Map<String, String> params) async {
    final handler = _handlers[method];
    if (handler == null) {
      return _error('unknown_method', 'No such probe method: $method');
    }
    try {
      return await handler(params);
    } on MilliStaleElementException catch (e) {
      return _error('stale_element', e.toString());
    } on MilliActionException catch (e) {
      return _error(e.code, e.message);
    } catch (e) {
      return _error('probe_error', e.toString());
    }
  }

  /// Never touch the tree mid-frame: wait for the frame to finish first.
  Future<void> _outsideFrame() async {
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      await SchedulerBinding.instance.endOfFrame;
    }
  }

  String _required(Map<String, String> params, String key) {
    final value = params[key];
    if (value == null || value.isEmpty) {
      throw MilliActionException(
          'missing_param', 'Required param "$key" was not provided.');
    }
    return value;
  }

  Map<String, Object?> _error(String code, String message) =>
      {'error': {'code': code, 'message': message}};

  void registerExtensions() {
    for (final name in _handlers.keys) {
      developer.registerExtension('ext.millipede.$name',
          (String method, Map<String, String> params) async {
        final result =
            await handle(method.substring('ext.millipede.'.length), params);
        return developer.ServiceExtensionResponse.result(jsonEncode(result));
      });
    }
  }
}
```

`packages/millipede_probe/lib/src/probe.dart`:
```dart
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'dispatcher.dart';
import 'log_collector.dart';
import 'network_collector.dart';
import 'route_tracker.dart';

/// Entry point: call [install] before runApp(), and add [routeObserver]
/// to MaterialApp.navigatorObservers.
abstract final class MilliProbe {
  static bool _installed = false;

  static final MilliRouteObserver routeObserver =
      MilliRouteObserver(RouteTracker.instance);

  static void install() {
    if (kReleaseMode || _installed) return;
    _installed = true;
    WidgetsFlutterBinding.ensureInitialized();
    LogCollector.instance.install();
    NetworkCollector.instance.install();
    MilliDispatcher().registerExtensions();
  }
}
```

Replace the full contents of `packages/millipede_probe/lib/millipede_probe.dart`:
```dart
/// Millipede probe — install with [MilliProbe.install] before runApp(),
/// and register [MilliProbe.routeObserver] in navigatorObservers.
library;

export 'src/log_collector.dart' show MilliLog;
export 'src/probe.dart' show MilliProbe;
export 'src/route_tracker.dart' show MilliRouteObserver;
```
(`LogCollector`/`NetworkCollector` and the other units stay internal — apps only need `MilliProbe` and `MilliLog`.)

- [ ] **Step 4: Run tests to verify they pass — full probe suite**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_probe && flutter test
```
Expected: `All tests passed!` across ALL probe test files (this task also proves Tasks 2–7 still hold; the network test that imported `NetworkCollector` via `package:millipede_probe/src/...` is unaffected by the export cleanup).

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(probe): MilliDispatcher service extensions + MilliProbe.install with release no-op"
```

---

### Task 9: MCP stdio server (cli)

**Files:**
- Create: `packages/millipede_cli/lib/src/mcp_server.dart`
- Test: `packages/millipede_cli/test/mcp_server_test.dart`

**Interfaces:**
- Produces:
  - `class McpTool` — `McpTool({required String name, required String description, required Map<String, Object?> inputSchema, required Future<McpToolResult> Function(Map<String, Object?> args) handler})`.
  - `class McpToolResult` — `McpToolResult.json(Map<String, Object?> data)` (compact JSON text content), `McpToolResult.image(String base64Png)`, `McpToolResult.error(String message)`; `Map<String, Object?> toJson()`.
  - `class McpServer` — `McpServer({required String name, required String version, required List<McpTool> tools})`; `Future<String?> handleLine(String line)` → JSON-RPC response string, or `null` for notifications. Implements `initialize`, `notifications/initialized`, `ping`, `tools/list`, `tools/call`. Tool handler exceptions become in-band `isError: true` results (per MCP spec), protocol problems become JSON-RPC errors (-32700 parse, -32601 method, -32602 params).
- Consumed by: Task 13 (bin wiring + tool definitions). MCP transport: newline-delimited JSON-RPC 2.0 over stdio — no external dependency.

- [ ] **Step 1: Write the failing test**

`packages/millipede_cli/test/mcp_server_test.dart`:
```dart
import 'dart:convert';

import 'package:millipede_cli/src/mcp_server.dart';
import 'package:test/test.dart';

McpServer _server() => McpServer(
      name: 'millipede',
      version: '0.1.0',
      tools: [
        McpTool(
          name: 'echo',
          description: 'echoes its input',
          inputSchema: {
            'type': 'object',
            'properties': {
              'msg': {'type': 'string'}
            },
          },
          handler: (args) async => McpToolResult.json({'echo': args['msg']}),
        ),
        McpTool(
          name: 'boom',
          description: 'always fails',
          inputSchema: {'type': 'object'},
          handler: (_) async => throw StateError('kaboom'),
        ),
      ],
    );

Future<Map<String, Object?>> _call(
    McpServer s, Map<String, Object?> request) async {
  final line = await s.handleLine(jsonEncode(request));
  return (jsonDecode(line!) as Map).cast<String, Object?>();
}

void main() {
  test('initialize echoes protocol version and server info', () async {
    final res = await _call(_server(), {
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {
        'protocolVersion': '2025-06-18',
        'capabilities': {},
        'clientInfo': {'name': 'test', 'version': '0'},
      },
    });
    final result = res['result']! as Map;
    expect(result['protocolVersion'], '2025-06-18');
    expect((result['serverInfo']! as Map)['name'], 'millipede');
    expect((result['capabilities']! as Map).containsKey('tools'), isTrue);
  });

  test('notifications return null (no response)', () async {
    final line = await _server()
        .handleLine(jsonEncode({
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    }));
    expect(line, isNull);
  });

  test('tools/list returns descriptors', () async {
    final res = await _call(_server(),
        {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'});
    final tools = ((res['result']! as Map)['tools']! as List)
        .cast<Map<String, Object?>>();
    expect(tools.map((t) => t['name']), containsAll(['echo', 'boom']));
    expect(tools.first['inputSchema'], isA<Map<String, Object?>>());
  });

  test('tools/call runs the handler and wraps JSON text content', () async {
    final res = await _call(_server(), {
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'tools/call',
      'params': {
        'name': 'echo',
        'arguments': {'msg': 'hi'}
      },
    });
    final result = res['result']! as Map;
    expect(result['isError'], false);
    final content = (result['content']! as List).first as Map;
    expect(content['type'], 'text');
    expect(jsonDecode(content['text']! as String), {'echo': 'hi'});
  });

  test('handler exception becomes in-band isError result', () async {
    final res = await _call(_server(), {
      'jsonrpc': '2.0',
      'id': 4,
      'method': 'tools/call',
      'params': {'name': 'boom', 'arguments': <String, Object?>{}},
    });
    final result = res['result']! as Map;
    expect(result['isError'], true);
    expect(((result['content']! as List).first as Map)['text'],
        contains('kaboom'));
  });

  test('unknown tool is -32602, unknown method is -32601, bad json is -32700',
      () async {
    final s = _server();
    final badTool = await _call(s, {
      'jsonrpc': '2.0',
      'id': 5,
      'method': 'tools/call',
      'params': {'name': 'nope', 'arguments': <String, Object?>{}},
    });
    expect((badTool['error']! as Map)['code'], -32602);

    final badMethod = await _call(
        s, {'jsonrpc': '2.0', 'id': 6, 'method': 'resources/list'});
    expect((badMethod['error']! as Map)['code'], -32601);

    final badJson = await s.handleLine('{not json');
    expect(((jsonDecode(badJson!) as Map)['error'] as Map)['code'], -32700);
  });

  test('image results carry base64 data and mime type', () async {
    final s = McpServer(name: 'm', version: '0', tools: [
      McpTool(
        name: 'shot',
        description: 'img',
        inputSchema: {'type': 'object'},
        handler: (_) async => McpToolResult.image('aGVsbG8='),
      ),
    ]);
    final res = await _call(s, {
      'jsonrpc': '2.0',
      'id': 7,
      'method': 'tools/call',
      'params': {'name': 'shot', 'arguments': <String, Object?>{}},
    });
    final content =
        ((res['result']! as Map)['content']! as List).first as Map;
    expect(content['type'], 'image');
    expect(content['data'], 'aGVsbG8=');
    expect(content['mimeType'], 'image/png');
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test test/mcp_server_test.dart
```
Expected: FAIL — `mcp_server.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_cli/lib/src/mcp_server.dart`:
```dart
import 'dart:async';
import 'dart:convert';

typedef McpToolHandler = Future<McpToolResult> Function(
    Map<String, Object?> args);

class McpTool {
  McpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.handler,
  });

  final String name;
  final String description;
  final Map<String, Object?> inputSchema;
  final McpToolHandler handler;

  Map<String, Object?> get descriptor => {
        'name': name,
        'description': description,
        'inputSchema': inputSchema,
      };
}

class McpToolResult {
  McpToolResult.json(Map<String, Object?> data)
      : content = [
          {'type': 'text', 'text': jsonEncode(data)}
        ],
        isError = false;

  McpToolResult.image(String base64Png)
      : content = [
          {'type': 'image', 'data': base64Png, 'mimeType': 'image/png'}
        ],
        isError = false;

  McpToolResult.error(String message)
      : content = [
          {'type': 'text', 'text': message}
        ],
        isError = true;

  final List<Map<String, Object?>> content;
  final bool isError;

  Map<String, Object?> toJson() => {'content': content, 'isError': isError};
}

/// Minimal MCP server over newline-delimited JSON-RPC 2.0 (stdio framing).
class McpServer {
  McpServer({
    required this.name,
    required this.version,
    required List<McpTool> tools,
  }) : _tools = {for (final t in tools) t.name: t};

  final String name;
  final String version;
  final Map<String, McpTool> _tools;

  /// Returns the response line, or null when [line] is a notification.
  Future<String?> handleLine(String line) async {
    Object? id;
    try {
      final message = (jsonDecode(line) as Map).cast<String, Object?>();
      id = message['id'];
      final method = message['method'] as String?;
      final params =
          (message['params'] as Map?)?.cast<String, Object?>() ?? {};
      final isNotification = id == null;

      switch (method) {
        case 'initialize':
          return _result(id, {
            'protocolVersion':
                params['protocolVersion'] ?? '2025-06-18',
            'capabilities': {'tools': <String, Object?>{}},
            'serverInfo': {'name': name, 'version': version},
          });
        case 'notifications/initialized':
        case 'notifications/cancelled':
          return null;
        case 'ping':
          return _result(id, <String, Object?>{});
        case 'tools/list':
          return _result(id, {
            'tools': [for (final t in _tools.values) t.descriptor]
          });
        case 'tools/call':
          final toolName = params['name'] as String?;
          final tool = _tools[toolName];
          if (tool == null) {
            return _error(id, -32602, 'Unknown tool: $toolName');
          }
          final args =
              (params['arguments'] as Map?)?.cast<String, Object?>() ?? {};
          McpToolResult result;
          try {
            result = await tool.handler(args);
          } catch (e) {
            result = McpToolResult.error(e.toString());
          }
          return _result(id, result.toJson());
        default:
          return isNotification
              ? null
              : _error(id, -32601, 'Method not found: $method');
      }
    } on FormatException catch (e) {
      return _error(id, -32700, 'Parse error: ${e.message}');
    }
  }

  String _result(Object? id, Map<String, Object?> result) =>
      jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result});

  String _error(Object? id, int code, String message) => jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message}
      });
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!`

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(cli): minimal MCP stdio server (newline JSON-RPC), tools list/call, image content"
```

---

### Task 10: flutter run --machine event parser (cli)

**Files:**
- Create: `packages/millipede_cli/lib/src/run_event_parser.dart`
- Test: `packages/millipede_cli/test/run_event_parser_test.dart`

**Interfaces:**
- Produces: `class FlutterRunEvents` — `String? appId`, `String? wsUri`, `bool started`, `bool get ready` (wsUri != null && started), `void feed(String line)`. Tolerates non-JSON noise lines and unknown events.
- Consumed by: Task 11 AppRunner.

`flutter run --machine` prints one JSON array per event line, e.g.
`[{"event":"app.start","params":{"appId":"e5…","deviceId":"…"}}]`,
`[{"event":"app.debugPort","params":{"appId":"e5…","port":58001,"wsUri":"ws://127.0.0.1:58001/Sx0…=/ws"}}]`,
`[{"event":"app.started","params":{"appId":"e5…"}}]`, interleaved with plain progress text.

- [ ] **Step 1: Write the failing test**

`packages/millipede_cli/test/run_event_parser_test.dart`:
```dart
import 'package:millipede_cli/src/run_event_parser.dart';
import 'package:test/test.dart';

void main() {
  test('collects appId, wsUri, started from machine events', () {
    final events = FlutterRunEvents();
    events
      ..feed('Launching lib/main.dart on iPhone 17 Pro in debug mode...')
      ..feed('[{"event":"daemon.connected","params":{"version":"0.6.1"}}]')
      ..feed('[{"event":"app.start","params":{"appId":"abc-123","deviceId":"381568F1"}}]');
    expect(events.ready, isFalse);
    events.feed(
        '[{"event":"app.debugPort","params":{"appId":"abc-123","port":58001,"wsUri":"ws://127.0.0.1:58001/Tok3n=/ws"}}]');
    expect(events.ready, isFalse, reason: 'not started yet');
    events.feed('[{"event":"app.started","params":{"appId":"abc-123"}}]');
    expect(events.appId, 'abc-123');
    expect(events.wsUri, 'ws://127.0.0.1:58001/Tok3n=/ws');
    expect(events.started, isTrue);
    expect(events.ready, isTrue);
  });

  test('ignores garbage, non-array json, and unknown events', () {
    final events = FlutterRunEvents();
    events
      ..feed('')
      ..feed('{not json at all')
      ..feed('{"event":"app.start"}') // object, not array — flutter noise
      ..feed('[{"event":"app.progress","params":{"message":"Compiling..."}}]')
      ..feed('[42]');
    expect(events.ready, isFalse);
    expect(events.appId, isNull);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test test/run_event_parser_test.dart
```
Expected: FAIL — `run_event_parser.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_cli/lib/src/run_event_parser.dart`:
```dart
import 'dart:convert';

/// Accumulates state from `flutter run --machine` stdout lines.
class FlutterRunEvents {
  String? appId;
  String? wsUri;
  bool started = false;

  bool get ready => wsUri != null && started;

  void feed(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('[')) return;
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return;
    }
    if (decoded is! List) return;
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final event = entry['event'];
      final params = entry['params'];
      if (event is! String || params is! Map) continue;
      switch (event) {
        case 'app.start':
          appId = params['appId'] as String? ?? appId;
        case 'app.debugPort':
          wsUri = params['wsUri'] as String? ?? wsUri;
        case 'app.started':
          started = true;
      }
    }
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!`

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(cli): parser for flutter run --machine lifecycle events"
```

---

### Task 11: AppRunner (cli)

**Files:**
- Create: `packages/millipede_cli/lib/src/app_runner.dart`
- Create: `packages/millipede_cli/test/fixtures/fake_flutter.dart`
- Create: `packages/millipede_cli/test/fixtures/fake_flutter_fail.dart`
- Test: `packages/millipede_cli/test/app_runner_test.dart`

**Interfaces:**
- Consumes: `FlutterRunEvents` (Task 10).
- Produces:
  - `class BootResult` — `final String wsUri; final String appId;`
  - `class BootException implements Exception` — `final String message;` includes stderr/stdout tails.
  - `class AppRunner` — `AppRunner({required String executable, required List<String> baseArgs})`; `factory AppRunner.flutter(String flutterBin)` → executable=flutterBin, baseArgs=`['run','--debug','--machine']`; `Future<BootResult> boot({required String projectPath, String? deviceId, Duration timeout = const Duration(minutes: 3)})`; `Future<void> stop()` (graceful `app.stop` over stdin, kill fallback after 5 s); `bool get isRunning`.
- Consumed by: Task 13 tools.

- [ ] **Step 1: Write the fixtures and the failing test**

`packages/millipede_cli/test/fixtures/fake_flutter.dart`:
```dart
import 'dart:convert';
import 'dart:io';

/// Mimics `flutter run --machine`: lifecycle events, then waits for app.stop.
void main() {
  print('Launching lib/main.dart on Fake Phone in debug mode...');
  print(jsonEncode([
    {'event': 'app.start', 'params': {'appId': 'fake-1'}}
  ]));
  print(jsonEncode([
    {
      'event': 'app.debugPort',
      'params': {'appId': 'fake-1', 'wsUri': 'ws://127.0.0.1:59999/abc=/ws'}
    }
  ]));
  print(jsonEncode([
    {'event': 'app.started', 'params': {'appId': 'fake-1'}}
  ]));
  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    if (line.contains('app.stop')) {
      print(jsonEncode([
        {'id': 1, 'result': true}
      ]));
      exit(0);
    }
  });
}
```

`packages/millipede_cli/test/fixtures/fake_flutter_fail.dart`:
```dart
import 'dart:io';

void main() {
  stderr.writeln('No supported devices connected.');
  exit(1);
}
```

`packages/millipede_cli/test/app_runner_test.dart`:
```dart
import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:test/test.dart';

AppRunner _fake(String fixture) => AppRunner(
      executable: Platform.resolvedExecutable, // the dart binary
      baseArgs: ['run', 'test/fixtures/$fixture'],
    );

void main() {
  test('boot resolves wsUri and appId from machine events', () async {
    final runner = _fake('fake_flutter.dart');
    final result = await runner.boot(
        projectPath: Directory.current.path,
        timeout: const Duration(seconds: 60));
    expect(result.wsUri, 'ws://127.0.0.1:59999/abc=/ws');
    expect(result.appId, 'fake-1');
    expect(runner.isRunning, isTrue);
    await runner.stop();
    expect(runner.isRunning, isFalse);
  });

  test('boot throws BootException with stderr tail on process death',
      () async {
    final runner = _fake('fake_flutter_fail.dart');
    try {
      await runner.boot(
          projectPath: Directory.current.path,
          timeout: const Duration(seconds: 60));
      fail('expected BootException');
    } on BootException catch (e) {
      expect(e.message, contains('No supported devices connected.'));
    }
  });

  test('boot times out cleanly when events never arrive', () async {
    // fake_flutter_hang: reuse fail fixture pattern inline via `dart -e`-style
    // is not portable; instead use fake_flutter.dart but with an impossible
    // timeout to exercise the timeout path.
    final runner = _fake('fake_flutter.dart');
    try {
      await runner.boot(
          projectPath: Directory.current.path,
          timeout: const Duration(milliseconds: 1));
      fail('expected BootException');
    } on BootException catch (e) {
      expect(e.message, contains('Timed out'));
    }
    expect(runner.isRunning, isFalse);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test test/app_runner_test.dart
```
Expected: FAIL — `app_runner.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_cli/lib/src/app_runner.dart`:
```dart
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!`

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(cli): AppRunner process lifecycle with machine events, graceful stop, rich boot errors"
```

---

### Task 12: VmBridge (cli)

**Files:**
- Create: `packages/millipede_cli/lib/src/vm_bridge.dart`
- Test: `packages/millipede_cli/test/vm_bridge_test.dart`

**Interfaces:**
- Produces:
  - `class ProbeMissingException implements Exception` — message contains the exact install snippet (`MilliProbe.install()` + dev_dependency).
  - `class VmBridge` — `VmBridge({Future<VmServiceInterface> Function(String wsUri)? connector})` (default: `vmServiceConnectUri`); `Future<void> connect(String wsUri)` (resolves main isolate id); `Future<Map<String, Object?>> callExt(String method, [Map<String, String> args])` → calls `ext.millipede.<method>`, returns the response JSON map; translates JSON-RPC −32601 (method not found) into `ProbeMissingException`; `Future<void> disconnect()`; `bool get connected`.
- Consumes: `package:vm_service` (`VmServiceInterface`, `RPCError`).
- Consumed by: Task 13 tools.

- [ ] **Step 1: Write the failing test**

`packages/millipede_cli/test/vm_bridge_test.dart`:
```dart
import 'package:millipede_cli/src/vm_bridge.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

/// Fake VM service: implements only what VmBridge touches.
class _FakeVmService implements VmServiceInterface {
  _FakeVmService({this.extensionError});

  final RPCError? extensionError;
  String? lastMethod;
  Map<String, dynamic>? lastArgs;
  String? lastIsolateId;

  @override
  Future<VM> getVM() async => VM(
        isolates: [IsolateRef(id: 'isolates/main', name: 'main')],
      );

  @override
  Future<Response> callServiceExtension(String method,
      {String? isolateId, Map<String, dynamic>? args}) async {
    if (extensionError != null) throw extensionError!;
    lastMethod = method;
    lastArgs = args;
    lastIsolateId = isolateId;
    return Response()..json = {'ok': true, 'method': method};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  test('callExt prefixes ext.millipede. and returns response json', () async {
    final fake = _FakeVmService();
    final bridge = VmBridge(connector: (_) async => fake);
    await bridge.connect('ws://ignored');
    final result = await bridge.callExt('snapshot', {'limit': '5'});
    expect(result['ok'], true);
    expect(fake.lastMethod, 'ext.millipede.snapshot');
    expect(fake.lastArgs, {'limit': '5'});
    expect(fake.lastIsolateId, 'isolates/main');
  });

  test('method-not-found becomes ProbeMissingException with install help',
      () async {
    final fake = _FakeVmService(
        extensionError: RPCError('callServiceExtension', -32601,
            'Method not found'));
    final bridge = VmBridge(connector: (_) async => fake);
    await bridge.connect('ws://ignored');
    try {
      await bridge.callExt('snapshot');
      fail('expected ProbeMissingException');
    } on ProbeMissingException catch (e) {
      expect(e.toString(), contains('MilliProbe.install()'));
      expect(e.toString(), contains('millipede_probe'));
    }
  });

  test('callExt before connect throws a clear StateError', () {
    final bridge = VmBridge(connector: (_) async => _FakeVmService());
    expect(() => bridge.callExt('ping'), throwsStateError);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test test/vm_bridge_test.dart
```
Expected: FAIL — `vm_bridge.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_cli/lib/src/vm_bridge.dart`:
```dart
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
  VmBridge({Future<VmServiceInterface> Function(String wsUri)? connector})
      : _connector = connector ?? _defaultConnector;

  static Future<VmServiceInterface> _defaultConnector(String wsUri) =>
      vm_io.vmServiceConnectUri(wsUri);

  final Future<VmServiceInterface> Function(String wsUri) _connector;

  VmServiceInterface? _service;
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
    try {
      final response = await service.callServiceExtension(
        'ext.millipede.$method',
        isolateId: _isolateId,
        args: args,
      );
      return (response.json ?? {}).cast<String, Object?>();
    } on RPCError catch (e) {
      if (e.code == -32601) throw ProbeMissingException();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final service = _service;
    _service = null;
    _isolateId = null;
    if (service is VmService) await service.dispose();
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2.
Expected: `All tests passed!` If `Response()..json = …` doesn't compile against the installed `vm_service` version, construct via `Response.parse({'ok': true, 'method': method})` instead — check with `dart doc` or the package source under `~/.pub-cache`.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(cli): VmBridge with ext.millipede dispatch and probe-missing translation"
```

---

### Task 13: MCP tool definitions + bin entry (cli assembly)

**Files:**
- Create: `packages/millipede_cli/lib/src/tools.dart`
- Modify: `packages/millipede_cli/bin/millipede_cli.dart` (real main)
- Test: `packages/millipede_cli/test/tools_test.dart`

**Interfaces:**
- Consumes: `McpServer`/`McpTool`/`McpToolResult` (Task 9), `AppRunner`/`BootResult` (Task 11), `VmBridge`/`ProbeMissingException` (Task 12).
- Produces:
  - `class MilliSession` — `MilliSession({required AppRunner runner, required VmBridge bridge, required String projectPath, String? deviceId})`; owns the one app under control.
  - `List<McpTool> buildTools(MilliSession session)` — the 10 tools: `boot`, `stop`, `snapshot`, `tap`, `type`, `scroll`, `wait_for_route`, `get_logs`, `get_network`, `screenshot`.
  - CLI flags: `--project <path>` (default: cwd), `--flutter-bin <path>` (default: `flutter`), `--device <id>` (default: none → flutter picks).
- Probe in-band errors (`{error:{code,message}}`) pass through as tool JSON so the agent can react; thrown exceptions (BootException, ProbeMissingException) become `isError: true` via McpServer.

- [ ] **Step 1: Write the failing test**

`packages/millipede_cli/test/tools_test.dart`:
```dart
import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
import 'package:millipede_cli/src/mcp_server.dart';
import 'package:millipede_cli/src/tools.dart';
import 'package:millipede_cli/src/vm_bridge.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

class _FakeVmService implements VmServiceInterface {
  final calls = <(String, Map<String, dynamic>?)>[];
  Map<String, Object?> nextJson = {'ok': true};

  @override
  Future<VM> getVM() async =>
      VM(isolates: [IsolateRef(id: 'isolates/main', name: 'main')]);

  @override
  Future<Response> callServiceExtension(String method,
      {String? isolateId, Map<String, dynamic>? args}) async {
    calls.add((method, args));
    return Response()..json = Map.of(nextJson);
  }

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
    ),
    fake,
  );
}

McpTool _tool(MilliSession s, String name) =>
    buildTools(s).firstWhere((t) => t.name == name);

void main() {
  test('exposes exactly the 10 MVP tools', () {
    final (session, _) = _session();
    expect(buildTools(session).map((t) => t.name).toList(), [
      'boot',
      'stop',
      'snapshot',
      'tap',
      'type',
      'scroll',
      'wait_for_route',
      'get_logs',
      'get_network',
      'screenshot',
    ]);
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

    expect(fake.calls, [
      ('ext.millipede.tap', {'id': 'm3'}),
      ('ext.millipede.type', {'id': 'm2', 'text': 'hi'}),
      ('ext.millipede.scroll', {'id': 'm8', 'dy': '250'}),
      ('ext.millipede.waitForRoute', {'timeoutMs': '5000'}),
      ('ext.millipede.logs', {'limit': '10'}),
      ('ext.millipede.network', {'limit': '30'}),
      ('ext.millipede.snapshot', <String, String>{}),
    ]);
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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test test/tools_test.dart
```
Expected: FAIL — `tools.dart` does not exist.

- [ ] **Step 3: Write the implementation**

`packages/millipede_cli/lib/src/tools.dart`:
```dart
import 'app_runner.dart';
import 'mcp_server.dart';
import 'vm_bridge.dart';

class MilliSession {
  MilliSession({
    required this.runner,
    required this.bridge,
    required this.projectPath,
    this.deviceId,
  });

  final AppRunner runner;
  final VmBridge bridge;
  final String projectPath;
  final String? deviceId;
}

Map<String, Object?> _schema(Map<String, Object?> properties,
        [List<String> required = const []]) =>
    {
      'type': 'object',
      'properties': properties,
      if (required.isNotEmpty) 'required': required,
    };

String _str(Object? value, [String fallback = '']) =>
    value?.toString() ?? fallback;

List<McpTool> buildTools(MilliSession session) {
  Future<McpToolResult> passthrough(String method,
      [Map<String, String> args = const {}]) async {
    return McpToolResult.json(await session.bridge.callExt(method, args));
  }

  return [
    McpTool(
      name: 'boot',
      description:
          'Start the Flutter app (flutter run --debug) and connect to its '
          'millipede probe. Must be called before any other tool.',
      inputSchema: _schema({
        'device': {
          'type': 'string',
          'description': 'Device id override (defaults to CLI --device).'
        },
      }),
      handler: (args) async {
        final result = await session.runner.boot(
          projectPath: session.projectPath,
          deviceId: (args['device'] as String?) ?? session.deviceId,
        );
        await session.bridge.connect(result.wsUri);
        final ping = await session.bridge.callExt('ping');
        return McpToolResult.json({
          'booted': true,
          'appId': result.appId,
          'probe': ping,
        });
      },
    ),
    McpTool(
      name: 'stop',
      description: 'Stop the running app and disconnect.',
      inputSchema: _schema({}),
      handler: (_) async {
        await session.bridge.disconnect();
        await session.runner.stop();
        return McpToolResult.json({'stopped': true});
      },
    ),
    McpTool(
      name: 'snapshot',
      description:
          'Current screen as ~15-25 labeled elements (id, type, label, '
          'text, rect). Ids go stale after the UI changes — re-snapshot.',
      inputSchema: _schema({}),
      handler: (_) => passthrough('snapshot'),
    ),
    McpTool(
      name: 'tap',
      description: 'Tap an element by snapshot id (real pointer events).',
      inputSchema: _schema({
        'id': {'type': 'string', 'description': 'Element id, e.g. m3'},
      }, [
        'id'
      ]),
      handler: (args) => passthrough('tap', {'id': _str(args['id'])}),
    ),
    McpTool(
      name: 'type',
      description: 'Focus a text field by id and type text into it.',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'text': {'type': 'string'},
      }, [
        'id',
        'text'
      ]),
      handler: (args) => passthrough(
          'type', {'id': _str(args['id']), 'text': _str(args['text'])}),
    ),
    McpTool(
      name: 'scroll',
      description:
          'Drag-scroll a scrollable element. dy > 0 scrolls content down.',
      inputSchema: _schema({
        'id': {'type': 'string'},
        'dy': {'type': 'number', 'description': 'Pixels, default 300'},
      }, [
        'id'
      ]),
      handler: (args) => passthrough('scroll',
          {'id': _str(args['id']), 'dy': _str(args['dy'], '300')}),
    ),
    McpTool(
      name: 'wait_for_route',
      description:
          'Wait until navigation settles after an action. Returns '
          '{route, changed}. Never hangs (default timeout 10s).',
      inputSchema: _schema({
        'timeout_ms': {'type': 'number'},
      }),
      handler: (args) => passthrough('waitForRoute',
          {'timeoutMs': _str(args['timeout_ms'], '10000')}),
    ),
    McpTool(
      name: 'get_logs',
      description:
          'Recent app logs (debugPrint, Flutter errors, MilliLog).',
      inputSchema: _schema({
        'limit': {'type': 'number', 'description': 'Default 50'},
      }),
      handler: (args) =>
          passthrough('logs', {'limit': _str(args['limit'], '50')}),
    ),
    McpTool(
      name: 'get_network',
      description:
          'Recent HTTP calls: method, url, status, durationMs. Use to '
          'verify outcomes, not just gestures.',
      inputSchema: _schema({
        'limit': {'type': 'number', 'description': 'Default 30'},
      }),
      handler: (args) =>
          passthrough('network', {'limit': _str(args['limit'], '30')}),
    ),
    McpTool(
      name: 'screenshot',
      description: 'PNG screenshot of the current screen (diagnostics).',
      inputSchema: _schema({}),
      handler: (_) async {
        final result = await session.bridge.callExt('screenshot');
        final png = result['png'] as String?;
        if (png == null) {
          return McpToolResult.error(
              'screenshot failed: ${result['error'] ?? result}');
        }
        return McpToolResult.image(png);
      },
    ),
  ];
}
```

Replace `packages/millipede_cli/bin/millipede_cli.dart`:
```dart
import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/app_runner.dart';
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
```

- [ ] **Step 4: Run tests to verify they pass — full CLI suite**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test && dart analyze
```
Expected: all tests pass, analyzer clean.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(cli): 10 MCP tools wired to AppRunner+VmBridge, stdio entrypoint"
```

---

### Task 14: Demo app (validation fixture)

**Files:**
- Create: `examples/demo_app/` (via `flutter create`)
- Modify: root `pubspec.yaml` (add to workspace), `examples/demo_app/pubspec.yaml`
- Create: `examples/demo_app/lib/main.dart` (replace generated)
- Test: `examples/demo_app/test/widget_test.dart` (replace generated)

**Interfaces:**
- Produces: a runnable app exercising every probe capability. Login: `user@demo.com` / `secret123` → route `/home`; wrong password → 401 + SnackBar `Invalid credentials` + `MilliLog.warn`. Home: bottom tabs `Invoices` (12 items fetched over real HTTP from an in-app local server) and `Settings` (dark-mode switch, version text, Logout). All traffic hits `http://127.0.0.1:<ephemeral>/auth` and `/invoices` so NetworkCollector always has something to record — no internet needed.
- Consumed by: Task 15 e2e.

- [ ] **Step 1: Scaffold and wire into the workspace**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/examples 2>/dev/null || mkdir -p /Users/alamre/dev/millipede/examples && cd /Users/alamre/dev/millipede/examples
flutter create --org dev.millipede --platforms ios demo_app
```

Add to root `pubspec.yaml` workspace list:
```yaml
workspace:
  - packages/millipede_probe
  - packages/millipede_cli
  - examples/demo_app
```

Edit `examples/demo_app/pubspec.yaml` — add `resolution: workspace` under `version:`, and the probe under dev_dependencies:
```yaml
resolution: workspace
```
```yaml
dev_dependencies:
  flutter_test:
    sdk: flutter
  millipede_probe: any
```
(Workspace resolution links `millipede_probe` from `packages/`; `any` keeps pub happy.)

**Note (spec deviation, intentional):** the demo app imports the probe from `lib/main.dart`, so under strict pub rules it belongs in `dependencies`. It stays in `dev_dependencies` to model exactly how end users will install it; `flutter analyze` reports this as a lint (`depend_on_referenced_packages`) — suppress it in the demo's `analysis_options.yaml`:
```yaml
include: package:flutter_lints/flutter.yaml
linter:
  rules:
    depend_on_referenced_packages: false
```

Then: `flutter pub get` → expected `Got dependencies!`.

- [ ] **Step 2: Write the app**

Replace `examples/demo_app/lib/main.dart`:
```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:millipede_probe/millipede_probe.dart';

/// In-app fake API so the demo needs no internet and network capture
/// always has real dart:io traffic to record.
Future<int> startFakeApi() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    final res = req.response;
    if (req.method == 'POST' && req.uri.path == '/auth') {
      final ok =
          body.contains('user@demo.com') && body.contains('secret123');
      res.statusCode = ok ? 200 : 401;
      res.write(jsonEncode({'ok': ok}));
    } else if (req.uri.path == '/invoices') {
      res.write(jsonEncode([
        for (var i = 1; i <= 12; i++)
          {'id': i, 'title': 'Invoice #$i', 'amount': i * 10}
      ]));
    } else {
      res.statusCode = 404;
    }
    await res.close();
  });
  return server.port;
}

Future<void> main() async {
  MilliProbe.install();
  WidgetsFlutterBinding.ensureInitialized();
  final port = await startFakeApi();
  runApp(DemoApp(apiPort: port));
}

class DemoApp extends StatelessWidget {
  const DemoApp({super.key, required this.apiPort});

  final int apiPort;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Millipede Demo',
      navigatorObservers: [MilliProbe.routeObserver],
      routes: {
        '/': (_) => LoginScreen(apiPort: apiPort),
        '/home': (_) => HomeShell(apiPort: apiPort),
      },
    );
  }
}

Future<(int, String)> _post(int port, String path, Object body) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:$port$path'));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
    final res = await req.close();
    return (res.statusCode, await utf8.decoder.bind(res).join());
  } finally {
    client.close();
  }
}

Future<(int, String)> _get(int port, String path) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port$path'));
    final res = await req.close();
    return (res.statusCode, await utf8.decoder.bind(res).join());
  } finally {
    client.close();
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.apiPort});

  final int apiPort;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    setState(() => _busy = true);
    final (status, _) = await _post(widget.apiPort, '/auth',
        {'email': _email.text, 'password': _password.text});
    setState(() => _busy = false);
    if (!mounted) return;
    if (status == 200) {
      MilliLog.info('auth: login ok for ${_email.text}');
      Navigator.pushReplacementNamed(context, '/home');
    } else {
      MilliLog.warn('auth: rejected (${_email.text})');
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid credentials')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Millipede Demo')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _busy ? null : _login,
              child: const Text('Login'),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.apiPort});

  final int apiPort;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(_tab == 0 ? 'Invoices' : 'Settings')),
      body: _tab == 0
          ? InvoicesTab(apiPort: widget.apiPort)
          : const SettingsTab(),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tab,
        onTap: (i) => setState(() => _tab = i),
        items: const [
          BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long), label: 'Invoices'),
          BottomNavigationBarItem(
              icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}

class InvoicesTab extends StatefulWidget {
  const InvoicesTab({super.key, required this.apiPort});

  final int apiPort;

  @override
  State<InvoicesTab> createState() => _InvoicesTabState();
}

class _InvoicesTabState extends State<InvoicesTab> {
  List<Map<String, Object?>>? _invoices;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (status, body) = await _get(widget.apiPort, '/invoices');
    if (status == 200 && mounted) {
      setState(() => _invoices = (jsonDecode(body) as List)
          .cast<Map<String, Object?>>());
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoices = _invoices;
    if (invoices == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView.builder(
      itemCount: invoices.length,
      itemBuilder: (_, i) => ListTile(
        title: Text(invoices[i]['title']! as String),
        trailing: Text('\$${invoices[i]['amount']}'),
      ),
    );
  }
}

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool _dark = false;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SwitchListTile(
        title: const Text('Dark mode'),
        value: _dark,
        onChanged: (v) => setState(() => _dark = v),
      ),
      const Text('Version 1.0.0'),
      TextButton(
        onPressed: () =>
            Navigator.pushReplacementNamed(context, '/'),
        child: const Text('Logout'),
      ),
    ]);
  }
}
```

Replace `examples/demo_app/test/widget_test.dart`:
```dart
import 'package:demo_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('login screen renders fields and button', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: LoginScreen(apiPort: 1)));
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Login'), findsOneWidget);
  });
}
```

- [ ] **Step 3: Verify analyze + test**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/examples/demo_app && flutter analyze && flutter test
```
Expected: analyzer clean, `All tests passed!`

- [ ] **Step 4: Manual smoke on the simulator (first real run)**

Run:
```bash
xcrun simctl bootstatus 381568F1-2A0E-4EF4-A14D-968A28004B85 -b
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/examples/demo_app && flutter run -d 381568F1-2A0E-4EF4-A14D-968A28004B85
```
Expected: app opens on the simulator showing the login screen. Quit with `q`. (This validates the fixture before the e2e task depends on it.)

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(examples): demo app with fake auth API, tabs, invoices list, probe installed"
```

---

### Task 15: E2E script on the iOS Simulator

**Files:**
- Create: `tool/e2e.dart` (repo root)

**Interfaces:**
- Consumes: the built CLI (Task 13) + demo app (Task 14). Drives the CLI exactly like an MCP client (Claude) would — over stdio, no AI involved.
- Produces: a repeatable pass/fail script proving the whole loop: boot → perceive → act → wait → verify network/logs → screenshot → stop.

- [ ] **Step 1: Write the script**

`tool/e2e.dart`:
```dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const String simUdid = '381568F1-2A0E-4EF4-A14D-968A28004B85';

late Process cli;
int _nextId = 0;
final Map<int, Completer<Map<String, Object?>>> _pending = {};

Future<Map<String, Object?>> rpc(String method,
    [Map<String, Object?> params = const {}]) {
  final id = ++_nextId;
  final completer = Completer<Map<String, Object?>>();
  _pending[id] = completer;
  cli.stdin.writeln(jsonEncode(
      {'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
  return completer.future.timeout(const Duration(minutes: 4));
}

/// tools/call wrapper: unwraps text content back to a JSON map.
Future<Map<String, Object?>> call(String tool,
    [Map<String, Object?> args = const {}]) async {
  final res = await rpc('tools/call', {'name': tool, 'arguments': args});
  final error = res['error'];
  if (error != null) throw StateError('$tool rpc error: $error');
  final result = (res['result']! as Map).cast<String, Object?>();
  final content =
      ((result['content']! as List).first as Map).cast<String, Object?>();
  if (result['isError'] == true) {
    throw StateError('$tool failed: ${content['text']}');
  }
  if (content['type'] == 'text') {
    return (jsonDecode(content['text']! as String) as Map)
        .cast<String, Object?>();
  }
  return content; // image content
}

List<Map<String, Object?>> elementsOf(Map<String, Object?> snap) =>
    (snap['elements']! as List).cast<Map<String, Object?>>();

String idWhere(Map<String, Object?> snap, String what,
    bool Function(Map<String, Object?>) predicate) {
  final match = elementsOf(snap).where(predicate).toList();
  if (match.isEmpty) {
    throw StateError('no element found for: $what — snapshot: $snap');
  }
  return match.first['id']! as String;
}

int _passed = 0;
void check(bool condition, String what) {
  if (!condition) throw StateError('CHECK FAILED: $what');
  _passed++;
  stdout.writeln('  ok: $what');
}

Future<void> main() async {
  // 1. Simulator up.
  stdout.writeln('booting simulator...');
  await Process.run('xcrun', ['simctl', 'bootstatus', simUdid, '-b']);

  // 2. CLI up (from repo root).
  final flutterBin = Platform.environment['FLUTTER_BIN'] ??
      '/Users/alamre/development/flutter/bin/flutter';
  cli = await Process.start('dart', [
    'run',
    'packages/millipede_cli/bin/millipede_cli.dart',
    '--project', 'examples/demo_app',
    '--flutter-bin', flutterBin,
    '--device', simUdid,
  ]);
  cli.stderr.transform(utf8.decoder).listen(stderr.write);
  cli.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    final message = (jsonDecode(line) as Map).cast<String, Object?>();
    final id = message['id'];
    if (id is int) _pending.remove(id)?.complete(message);
  });

  try {
    // 3. MCP handshake.
    final init = await rpc('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'e2e', 'version': '0'},
    });
    check(init['result'] != null, 'initialize');
    cli.stdin.writeln(jsonEncode(
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}));

    // 4. Boot app + probe handshake.
    stdout.writeln('booting demo app (first build can take minutes)...');
    final boot = await call('boot');
    check(boot['booted'] == true, 'boot + probe ping');

    // 5. Perceive login screen.
    var snap = await call('snapshot');
    check(snap['route'] == '/', 'starts on /');
    check(elementsOf(snap).length < 30, 'denoised snapshot is compact');
    String email() => idWhere(snap, 'email field',
        (e) => e['type'] == 'textField' && e['label'] == 'Email');
    String password() => idWhere(snap, 'password field',
        (e) => e['type'] == 'textField' && e['label'] == 'Password');
    String login() => idWhere(snap, 'login button',
        (e) => e['type'] == 'button' && e['label'] == 'Login');

    // 6. Wrong password → 401 + warn log, no navigation.
    await call('type', {'id': email(), 'text': 'user@demo.com'});
    await call('type', {'id': password(), 'text': 'wrongpass'});
    await call('tap', {'id': login()});
    final noNav =
        await call('wait_for_route', {'timeout_ms': 3000});
    check(noNav['changed'] == false, 'wrong password does not navigate');
    var network = await call('get_network');
    var requests =
        (network['requests']! as List).cast<Map<String, Object?>>();
    check(
        requests.any((r) =>
            (r['url']! as String).endsWith('/auth') && r['status'] == 401),
        'POST /auth recorded with 401');
    final logs = await call('get_logs');
    check(
        (logs['logs']! as List).any((l) =>
            ((l! as Map)['message']! as String).contains('rejected')),
        'MilliLog.warn captured');

    // 7. Correct password → /home.
    snap = await call('snapshot'); // fresh ids after UI changed
    await call('type', {'id': password(), 'text': 'secret123'});
    await call('tap', {'id': login()});
    final nav = await call('wait_for_route');
    check(nav['route'] == '/home' && nav['changed'] == true,
        'navigated to /home');

    // 8. Verify auth 200 + invoices fetched + list visible.
    network = await call('get_network');
    requests =
        (network['requests']! as List).cast<Map<String, Object?>>();
    check(
        requests.any((r) =>
            (r['url']! as String).endsWith('/auth') && r['status'] == 200),
        'POST /auth recorded with 200');
    check(
        requests.any((r) =>
            (r['url']! as String).endsWith('/invoices') &&
            r['status'] == 200),
        'GET /invoices recorded with 200');
    snap = await call('snapshot');
    check(
        elementsOf(snap)
            .any((e) => (e['text'] ?? e['label']) == 'Invoice #1'),
        'invoice list rendered');

    // 9. Scroll the list (drag path works on-device).
    final listId = idWhere(
        snap, 'invoices list', (e) => e['scrollable'] == true);
    final scrolled = await call('scroll', {'id': listId, 'dy': 300});
    check(scrolled['scrolled'] == listId, 'scroll executed');

    // 10. Switch to Settings tab, verify content.
    snap = await call('snapshot');
    final settingsTab = idWhere(snap, 'settings tab',
        (e) =>
            e['tappable'] == true &&
            (e['label'] as String? ?? '').contains('Settings'));
    await call('tap', {'id': settingsTab});
    snap = await call('snapshot');
    check(elementsOf(snap).any((e) => e['type'] == 'switch'),
        'settings switch visible');
    check(
        elementsOf(snap).any((e) => e['text'] == 'Version 1.0.0'),
        'settings text visible');

    // 11. Screenshot sanity.
    final shot = await call('screenshot');
    check(
        shot['type'] == 'image' &&
            (shot['data']! as String).length > 1000,
        'screenshot returns a real PNG');

    // 12. Shut down.
    final stopped = await call('stop');
    check(stopped['stopped'] == true, 'clean stop');

    stdout.writeln('\nE2E PASS — $_passed checks green.');
    cli.kill();
    exit(0);
  } catch (e) {
    stderr.writeln('\nE2E FAIL: $e');
    cli.kill();
    exit(1);
  }
}
```

- [ ] **Step 2: Run it**

Run (repo root; simulator will boot; first build takes minutes):
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
dart run tool/e2e.dart
```
Expected: `E2E PASS — 16 checks green.` and exit code 0.

Debugging guide when a check fails:
- `boot` timeout → run Task 14 Step 4's manual `flutter run` to see raw build errors.
- `no element found` → the printed snapshot shows exactly what the probe perceives; adjust denoise rules (Task 4), not the test predicate, if a real element is missing.
- `POST /auth ... 401` missing → NetworkCollector install order: `MilliProbe.install()` must run before any HttpClient is created.
- Settings tab not found → bottom-nav items surface as `tappable` with label from their `Text` — confirm Task 4's `InkResponse` classification (see its Step 3 note).

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "test: scripted MCP e2e driving the demo app on the iOS simulator"
```

---

### Task 16: README + Claude Code wiring docs + final gate

**Files:**
- Create: `README.md` (root)
- Create: `packages/millipede_probe/README.md`
- Create: `packages/millipede_cli/README.md`

**Interfaces:** none — documentation + final verification.

- [ ] **Step 1: Write the root README**

`README.md` — must contain (write naturally around these blocks):
- One-paragraph pitch: millipede lets an AI agent perceive, drive, and verify a live Flutter app. Free-form instructions in, real gestures + real verification out. No pre-recorded scripts.
- Architecture diagram (copy the ASCII diagram from the spec).
- Quick start:
```yaml
# your app's pubspec.yaml
dev_dependencies:
  millipede_probe:
    path: ../millipede/packages/millipede_probe   # until published to pub.dev
```
```dart
// main.dart
import 'package:millipede_probe/millipede_probe.dart';

Future<void> main() async {
  MilliProbe.install();
  runApp(const MyApp());
}

// MaterialApp(
//   navigatorObservers: [MilliProbe.routeObserver],
//   ...
```
- Claude Code hookup:
```bash
claude mcp add millipede -- dart run /Users/alamre/dev/millipede/packages/millipede_cli/bin/millipede_cli.dart \
  --project /path/to/your/app \
  --flutter-bin /Users/alamre/development/flutter/bin/flutter \
  --device 381568F1-2A0E-4EF4-A14D-968A28004B85
```
- Tool table (the 10 tools, one line each — copy descriptions from `tools.dart`).
- Limitations (from spec non-goals): debug builds only, no WebView content, no request bodies, no native iOS dialogs, no state-management introspection yet. Record-then-freeze is the next milestone.

- [ ] **Step 2: Write the package READMEs**

`packages/millipede_probe/README.md`: install snippet (three lines: dev_dependency, `MilliProbe.install()`, `routeObserver`), what gets captured (tree/gestures/logs/network/routes/screenshots), release no-op guarantee, `MilliLog` usage.
`packages/millipede_cli/README.md`: flags (`--project`, `--flutter-bin`, `--device`), MCP registration line, note that it speaks newline-delimited JSON-RPC on stdio.

- [ ] **Step 3: Final gate — everything green from a cold checkout state**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede && flutter pub get \
  && (cd packages/millipede_probe && flutter analyze && flutter test) \
  && (cd packages/millipede_cli && dart analyze && dart test) \
  && (cd examples/demo_app && flutter analyze && flutter test) \
  && dart run tool/e2e.dart
```
Expected: every stage green, ending `E2E PASS`.

- [ ] **Step 4: Commit + tag**

```bash
git add -A && git commit -m "docs: root and package READMEs with Claude Code setup" && git tag v0.1.0
```

---

## Deviations Requiring Spec Awareness

- Element ids are **monotonic per session** (m1, m2, … never reused) rather than restarting at m1 per snapshot — strictly safer than the spec's phrasing; the spec's stale-id contract is preserved.
- `screenshot` is implemented probe-side from day one (root debug layer → PNG) instead of trying the VM service's private screenshot RPC first — one code path, works on every Flutter 3.4x version; this matches the spec's fallback clause.
- Scroll uses a real pointer drag (8 stepped moves awaiting frames), satisfying the "real gestures" requirement; `dy > 0` = content scrolls down.

---

### Task 17: Resilience — hot restart + app death (spec error-table completion)

**Files:**
- Modify: `packages/millipede_cli/lib/src/vm_bridge.dart` (isolate refresh + retry)
- Modify: `packages/millipede_cli/lib/src/app_runner.dart` (add `diagnosticsTail`)
- Modify: `packages/millipede_cli/lib/src/tools.dart` (app_terminated guard)
- Test: extend `packages/millipede_cli/test/vm_bridge_test.dart` and `packages/millipede_cli/test/tools_test.dart`

**Interfaces:**
- Consumes: Tasks 11–13 as shipped.
- Produces:
  - `VmBridge.callExt` — on a non-`-32601` `RPCError` (e.g. the isolate died in a hot restart), re-resolves the main isolate id via `getVM()` and retries **once**; only then rethrows. `-32601` still maps to `ProbeMissingException` immediately.
  - `AppRunner` — `String get diagnosticsTail` (last stderr + stdout lines joined).
  - `buildTools` passthroughs — when `session.runner.isRunning == false` after a successful boot, return `{error: {code: 'app_terminated', message: <diagnosticsTail>}}` instead of a dead VM call.

- [ ] **Step 1: Write the failing tests**

Append to `packages/millipede_cli/test/vm_bridge_test.dart`:
```dart
class _RestartingVmService implements VmServiceInterface {
  int getVmCalls = 0;
  int extCalls = 0;
  String? lastIsolateId;

  @override
  Future<VM> getVM() async {
    getVmCalls++;
    return VM(isolates: [
      IsolateRef(id: 'isolates/main$getVmCalls', name: 'main')
    ]);
  }

  @override
  Future<Response> callServiceExtension(String method,
      {String? isolateId, Map<String, dynamic>? args}) async {
    extCalls++;
    lastIsolateId = isolateId;
    if (extCalls == 1) {
      // Simulates the isolate that died in a hot restart.
      throw RPCError('callServiceExtension', 105, 'Isolate not runnable');
    }
    return Response()..json = {'ok': true};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

// inside main():
  test('hot restart: refreshes the isolate and retries once', () async {
    final fake = _RestartingVmService();
    final bridge = VmBridge(connector: (_) async => fake);
    await bridge.connect('ws://ignored'); // resolves isolates/main1
    final result = await bridge.callExt('ping');
    expect(result['ok'], true);
    expect(fake.extCalls, 2);
    expect(fake.lastIsolateId, 'isolates/main2');
  });
```

Append to `packages/millipede_cli/test/tools_test.dart`:
```dart
  test('tools report app_terminated after the process dies', () async {
    final (session, _) = _session();
    await _tool(session, 'boot').handler({});
    // Kill only the process; leave the bridge "connected".
    await session.runner.stop();
    final result = await _tool(session, 'snapshot').handler({});
    final text = result.content.single['text']! as String;
    expect(text, contains('app_terminated'));
  });
```

- [ ] **Step 2: Run tests to verify the new ones fail**

Run:
```bash
export PATH="/Users/alamre/development/flutter/bin:$PATH"
cd /Users/alamre/dev/millipede/packages/millipede_cli && dart test
```
Expected: exactly the two new tests fail.

- [ ] **Step 3: Implement**

In `vm_bridge.dart`, replace the body of `callExt` with:
```dart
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
```

In `app_runner.dart`, add inside `AppRunner`:
```dart
  String get diagnosticsTail =>
      ['--- stderr ---', ..._stderrTail, '--- stdout ---', ..._stdoutTail]
          .join('\n');
```

In `tools.dart`, replace the `passthrough` helper with:
```dart
  var everBooted = false;

  Future<McpToolResult> passthrough(String method,
      [Map<String, String> args = const {}]) async {
    if (everBooted && !session.runner.isRunning) {
      return McpToolResult.json({
        'error': {
          'code': 'app_terminated',
          'message': 'The app process has exited. Recent output:\n'
              '${session.runner.diagnosticsTail}\nCall boot to relaunch.',
        }
      });
    }
    return McpToolResult.json(await session.bridge.callExt(method, args));
  }
```
and set `everBooted = true;` as the first line of the `boot` handler, `everBooted = false;` at the end of the `stop` handler (a deliberate stop is not a crash).

- [ ] **Step 4: Run tests to verify everything passes**

Run: same command as Step 2.
Expected: full CLI suite green.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat(cli): survive hot restarts (isolate refresh) and surface app_terminated with output tail"
```
