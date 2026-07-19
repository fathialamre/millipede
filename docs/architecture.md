# Millipede Architecture

## Overview

Millipede lets an AI agent (e.g. Claude Code via MCP) perceive, drive, and verify a live Flutter app during development. There are no pre-recorded gestures or scripted scenarios: every run is live exploration. The agent receives natural-language instructions, then calls Millipede's tools to read the screen as compact labeled elements, perform real pointer-event gestures, and verify outcomes through logs and network traffic — closing the loop from "button was tapped" to "the test actually passed."

```
┌─────────────── developer machine (macOS) ───────────────┐
│                                                          │
│  Claude Code ──MCP(stdio)──> millipede_cli               │
│                                  │                       │
│                        flutter run --debug               │
│                                  │                       │
│                        WebSocket (vm_service)            │
│                                  ▼                       │
│  ┌──────── iOS Simulator ────────────────┐               │
│  │  user app + millipede_probe           │               │
│  │  (registers ext.millipede.* service   │               │
│  │   extensions on the Dart VM service)  │               │
│  └────────────────────────────────────────┘              │
└──────────────────────────────────────────────────────────┘
```

## The Two Packages

The repository is a Dart pub workspace (`pubspec.yaml` at the root) with three workspace members: two published packages and the demo app.

| Package | Role | How it ships |
|---|---|---|
| `millipede_probe` | Flutter library; registers `ext.millipede.*` VM service extensions inside the user's app | `dev_dependency` in the app under test |
| `millipede_cli` | Dart CLI; MCP stdio server + app lifecycle management | compiled binary `millipede` via `tool/install.sh` |

The split exists so the probe carries zero CLI dependencies and is never compiled into release builds. `MilliProbe.install()` is a true no-op in `kReleaseMode` — the guard is the first line of the method. The CLI carries no Flutter SDK dependency; it speaks to the probe exclusively through the VM service protocol.

## Perception: the Denoise Pipeline

The raw Flutter element tree on a typical screen can contain hundreds of nodes — `Padding`, `Center`, `ColoredBox`, `AnimatedBuilder`, layout intermediaries. Returning that tree to an agent is wasteful and error-prone. `TreeReader` applies a denoise pass that reduces the tree to ~15–25 labeled elements per screen.

**Classification.** `TreeReader._classify()` assigns each widget a kind: `tappable`, `editable`, `text`, `icon`, `image`, `toggle`, `scrollable`, or `none`. Structural widgets (`Padding`, `Container`, `Column`, etc.) map to `none` and are not emitted; the visitor recurses into their children.

**Absorption.** When a tappable element (button, `InkWell`, `GestureDetector`) is reached, its entire subtree is collapsed: `_collectText()` walks into the children to gather text, icon semantic labels, and tooltip strings, then stores that composite string as the button's `label`. The children are not emitted as separate nodes. This correctly collapses a `TextButton` wrapping an `Icon` + `Text` into a single `{type: button, label: "Save"}` entry. An exception is made for nested toggles (`Switch`, `Checkbox` inside `SwitchListTile`): `_visitToggleOnly` surfaces these without duplicating their text descendants.

**Visibility filter.** `_isVisible()` checks that the element's `RenderBox` is attached, has a non-zero size, and overlaps the screen rect. Off-screen elements in a long `ListView` are silently skipped.

**Stable IDs.** `ElementRegistry` assigns monotonically-increasing IDs (`m1`, `m2`, …) across the entire app session. `beginSnapshot()` clears the map and increments `generation` before each snapshot, so a numeric ID from a previous snapshot can never silently collide with a new element that happens to get the same number. Attempting to act on a stale ID raises `MilliStaleElementException`, which the dispatcher shapes into a structured `stale_element` error.

**Output.** Each element is a compact JSON object:
```json
{"id": "m3", "type": "button", "label": "Login", "tappable": true,
 "rect": {"x": 24, "y": 480, "w": 327, "h": 48}}
```
The raw element tree is never returned.

## Action: Real Pointer-Event Gestures

`GestureDriver` synthesizes gestures through `GestureBinding.instance.handlePointerEvent()` — the same path taken by a physical finger on the device. This matters because it exercises the full hit-testing stack: `GestureArena`, `InkResponse` splash, scroll physics. Calling `onPressed` directly would bypass all of that and would not catch layout or hit-test bugs.

**Tap.** Computes the element's global center via `RenderBox.getTransformTo(null)`, then issues a `PointerDownEvent` followed by a `PointerUpEvent` with a high base pointer ID (42000+) so synthetic events never collide with real touch input.

**Type.** Locates the `EditableTextState` in the subtree, calls `requestKeyboard()` to focus it, then sets the `TextEditingValue` directly — this covers `TextField`, `CupertinoTextField`, and `EditableText` without depending on the platform keyboard.

**Scroll.** Issues a `PointerDownEvent` then eight incremental `PointerMoveEvent`s followed by `PointerUpEvent`, delivering `dy` pixels of drag over eight frames so the physics simulation has enough steps to activate.

**Auto-scroll.** Before any gesture, `GestureDriver._ensureVisible()` calls `Scrollable.ensureVisible()` with a 100 ms animation. If the element is not inside a scrollable, the call is silently swallowed; any resulting position failure surfaces as a `stale_element` or missed tap, which the agent can handle by re-snapshotting.

**Frame safety.** `MilliDispatcher._outsideFrame()` defers all probe calls to after `SchedulerBinding.endOfFrame` if the scheduler is mid-frame, preventing any interaction with the element tree during a build or layout phase.

## Verification: Logs, Network, Route Settling

The distinction between "the button was tapped" and "the test actually passed" is why Millipede provides three verification tools in addition to gestures.

**LogCollector** hooks `debugPrint` (by replacing the global function pointer) and `FlutterError.onError` (by chaining onto the existing handler), plus the explicit `MilliLog.info/warn/error` API for app code that wants to emit structured test signals. All lines land in a 500-entry ring buffer (`ListQueue`) with UTC timestamps and level tags. `tail(n)` returns the last `n` entries.

**NetworkCollector** installs an `HttpOverrides` subclass that wraps every `HttpClient` created by `dart:io`. Because Flutter's `http` package and Dio both use `dart:io` under the hood, this captures all HTTP traffic without any per-package instrumentation. Each record contains method, URL, status code, duration in milliseconds, and an optional error string. Request and response bodies are out of scope for the MVP. The ring buffer holds 200 entries.

**RouteTracker + MilliRouteObserver.** `MilliRouteObserver` is a `NavigatorObserver` that the app adds to `MaterialApp.navigatorObservers`. It calls `RouteTracker.onRouteChanged()` on every push, pop, replace, or remove. `waitForRoute()` polls until the current route differs from the `fromRoute` baseline (or `startRoute` if no baseline is provided) AND has been stable for `quietMs` milliseconds (default 300 ms). On timeout it returns `{route, changed: false}` instead of hanging — the default timeout is 10 seconds. The `fromRoute` parameter exists specifically to handle the race where a fast in-process HTTP mock resolves before `wait_for_route` is even called.

## The Transport: VM Service Extensions

All probe calls travel over the Dart VM service WebSocket using `developer.registerExtension()` and `callServiceExtension()`.

Rationale:
- **No open ports.** The VM service is already listening on a loopback port opened by `flutter run --debug`. The probe adds no new network surface.
- **No network permissions.** The app under test does not need `NSAppTransportSecurity` or any entitlement change.
- **No adb forwarding.** On iOS Simulator, the VM service WebSocket is reachable directly from the host; no additional tunneling step is required.
- **Survives hot reload.** Extensions live with the Dart isolate. After a hot restart, the isolate is replaced and extensions re-register automatically. `VmBridge` catches the `RPCError` with code `-32601` (method not found), re-resolves the main isolate ID, and retries the call once.
- **Minimal code.** No embedded server, no port-forwarding logic, no authentication layer.

Alternatives considered and rejected:
- **Embedded HTTP/WebSocket server in the probe.** Port-forwarding complexity, security surface, network permission requirements. The only theoretical benefit (release-build support) is a declared non-goal.
- **`flutter_driver` extension.** Designed for pre-scripted tests, not interactive agents. Does not cover logs or network traffic. Limited perception model.

## Error Model

Two distinct error channels are in use, depending on where the failure occurs.

**In-band errors (probe).** Every `ext.millipede.*` extension returns a JSON object. On failure the object is `{"error": {"code": "<code>", "message": "<detail>"}}`. The agent can inspect `error.code` and decide how to proceed (re-snapshot after `stale_element`, abort after `app_terminated`, etc.). Codes:

| Code | Meaning |
|---|---|
| `unknown_method` | No handler registered for the requested method |
| `missing_param` | A required parameter was absent or empty |
| `stale_element` | ID not in the latest snapshot or widget was rebuilt |
| `not_editable` | `type` called on an element without an `EditableTextState` |
| `screenshot_unavailable` | Root layer not an `OffsetLayer` (profile/release build) |
| `probe_error` | Uncaught exception inside a handler |
| `app_terminated` | Detected by the CLI when the process has exited |

`MilliDispatcher.handle()` catches `MilliStaleElementException`, `MilliActionException`, and all other exceptions, shaping each into the in-band format. The extension callback itself never throws.

**Transport errors (CLI → MCP).** `VmBridge` failures (not connected, dead VM service, `ProbeMissingException`) and `BootException` are caught by the MCP tool handlers and returned as `McpToolResult.error(message)`, which sets `isError: true` on the JSON-RPC response. The MCP client (Claude Code) distinguishes these from successful tool calls.

`McpServer.handleLine()` is declared total: it catches every exception and returns a structured JSON-RPC error response rather than crashing or writing garbage to stdout.

## Data-Flow Walkthrough

Canonical boot-to-verify sequence ("test login and confirm it succeeds"):

```
Claude                millipede_cli              app (probe)
  │                        │                          │
  ├─ boot ────────────────>│ flutter run --debug      │
  │                        │ capture ws:// URI ──────>│ connected
  │<─ ready ───────────────│ callExt('ping')          │
  ├─ snapshot ────────────>│ ext.millipede.snapshot ─>│ read tree + denoise
  │<─ [m1: email field, m2: password field, m3: login button]
  ├─ type(m1, "a@b.com") ─>│ ext.millipede.type ─────>│ real gesture
  ├─ type(m2, "1234") ────>│                          │
  ├─ tap(m3) ─────────────>│ ext.millipede.tap ──────>│ pointer down/up
  ├─ wait_for_route ──────>│ ext.millipede.waitForRoute│ RouteObserver
  │<─ {route: "/home", changed: true}
  ├─ get_network ─────────>│ ext.millipede.network ──>│ ring buffer tail
  │<─ [{method: "POST", url: "/auth", status: 200, durationMs: 43}]
  ├─ snapshot ────────────>│ (verify home screen UI)  │
  ▼
"Test passed: login navigated to /home; POST /auth returned 200"
```

Step by step in the CLI:
1. `boot` tool → `AppRunner.boot()` spawns `flutter run --debug --machine`, feeds stdout lines to `FlutterRunEvents` until both `app.debugPort` (carries `wsUri`) and `app.started` events arrive, then calls `VmBridge.connect(wsUri)` and immediately `callExt('ping')` to verify the probe is present.
2. Subsequent tool calls → `VmBridge.callExt(method, args)` → VM service `callServiceExtension('ext.millipede.<method>', args)` → `MilliDispatcher.handle()` → appropriate probe unit → compact JSON response.
3. `stop` tool → `VmBridge.disconnect()` then `AppRunner.stop()` (sends `app.stop` machine command, then SIGKILLs on timeout).

## Repository Layout

```
millipede/
├─ packages/
│  ├─ millipede_probe/        # Flutter library (dev_dependency)
│  │  ├─ lib/src/
│  │  │  ├─ probe.dart        # MilliProbe.install() entry point
│  │  │  ├─ dispatcher.dart   # routes ext.millipede.*, shapes errors
│  │  │  ├─ tree_reader.dart  # denoise pipeline
│  │  │  ├─ element_registry.dart  # stable m<N> ids
│  │  │  ├─ gesture_driver.dart    # real pointer events
│  │  │  ├─ log_collector.dart     # ring buffer + MilliLog
│  │  │  ├─ network_collector.dart # HttpOverrides wrapper
│  │  │  ├─ route_tracker.dart     # NavigatorObserver + settle
│  │  │  └─ screenshot.dart        # root layer → PNG
│  │  └─ test/
│  └─ millipede_cli/          # Dart CLI / MCP server
│     ├─ lib/src/
│     │  ├─ mcp_server.dart   # newline JSON-RPC 2.0, total/never-crashes
│     │  ├─ tools.dart        # 11 MCP tools + MilliSession
│     │  ├─ vm_bridge.dart    # VM service client, hot-restart retry
│     │  ├─ app_runner.dart   # spawns flutter run --debug --machine
│     │  ├─ run_event_parser.dart  # parses flutter run --machine events
│     │  ├─ device_lister.dart     # flutter devices --machine
│     │  ├─ flutter_bin.dart       # pure resolver (injectable)
│     │  ├─ flutter_resolver.dart  # auto-detect with PATH/known locations
│     │  ├─ cli.dart               # parseArgs, command router, helpText
│     │  ├─ doctor.dart            # preflight setup diagnostics
│     │  ├─ init.dart              # probe installer (idempotent)
│     │  ├─ register.dart          # claude mcp add wrapper
│     │  └─ version.dart           # single-source version constant
│     └─ test/
├─ examples/
│  └─ demo_app/               # validation app: fake login, tabs, list, fake HTTP
├─ tool/
│  ├─ e2e.dart                # end-to-end test script (needs booted simulator)
│  └─ install.sh              # compile + install the millipede binary
├─ docs/
└─ pubspec.yaml               # workspace root (Dart pub workspace)
```
