# Millipede — Design Spec

**Date:** 2026-07-14
**Status:** Approved by user (sections reviewed one by one)

## Overview

Millipede lets an AI agent (e.g. Claude Code via MCP) perceive, drive, and verify a live Flutter app during development. The agent receives free-form natural-language instructions from the developer ("test login with a wrong password and confirm an error message appears") and improvises the steps itself using Millipede's tools: it reads the screen as labeled elements, performs real gestures, and verifies outcomes through logs and network traffic.

There are no pre-recorded gestures or scripted scenarios in this version. Every run is live exploration by the agent. (A future record-then-freeze phase can generate stable replayable tests from agent sessions — the architecture supports it, but it is out of scope here.)

Reference project: [agent-wires](https://github.com/mohn93/agent-wires) — same architecture family. Millipede is a full from-scratch implementation; agent-wires is a design reference only, no code dependency.

## Goals (MVP)

- Minimal complete loop: boot → perceive → act → wait → verify, end to end on a demo app.
- One-line probe install; zero footprint in release builds.
- Compact perception: ~15–25 labeled elements per screen, never the raw tree.
- Verification tools (logs + network), not just gestures — "the button was tapped" vs "the test actually passed".
- Validated on iOS Simulator first.

## Non-Goals (deferred)

- Record-then-freeze test generation (flagship differentiator, next phase).
- Android emulator validation (architecture is platform-neutral via VM service; official support after the loop stabilizes).
- State-management introspection (Riverpod/Bloc), HTTP request/response bodies, WebView content, native iOS dialogs, release-build testing.
- Dashboard UI.

## Architecture (chosen: VM Service Extensions)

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

Why this channel: it is the sanctioned dev-time channel. No open ports, no network permissions, no adb forwarding. Hot reload does not break it (extensions live with the isolate and are re-registered on restart).

Alternatives considered and rejected:
- **Embedded HTTP/WS server in the probe** — port forwarding pain, security surface, network permissions, more code. Only theoretical benefit is release-build support, which is a non-goal.
- **flutter_driver extension** — designed for pre-scripted tests, not interactive agents; limited perception; logs/network not covered.

## Repository Structure

Monorepo with a pub workspace:

```
millipede/
├─ packages/
│  ├─ millipede_probe/   # Flutter library — dev dependency in the user's app
│  └─ millipede_cli/     # Dart CLI — MCP server + app runner (dart pub global activate)
└─ examples/
   └─ demo_app/          # validation app: fake login + tabs + list + fake HTTP
```

## Naming

Unified public API prefix: **`Milli`** — `MilliProbe`, `MilliLog`, `MilliConfig`, … Package names: `millipede_probe`, `millipede_cli`. Service extensions: `ext.millipede.*`.

## Components

### `millipede_probe` (four internal units)

Install:

```dart
void main() {
  MilliProbe.install();   // no-op when kReleaseMode
  runApp(const MyApp());
}
```

1. **TreeReader + Denoiser** (perception)
   - Walks the live Element tree.
   - Keeps only meaningful elements: texts, buttons, input fields, images, scrollables.
   - Drops intermediate containers (Padding, Center, ColoredBox, …).
   - Each kept element gets a stable-within-snapshot id `m1, m2, m3…` + type + text/label + state (enabled, visible, tappable).
   - Output: ~15–25 elements per screen as compact JSON.
   - Internal map `m3 → Element` retained for subsequent gestures.
   - Ids are regenerated on every snapshot; acting on an id after the screen changed yields a structured `stale_element` error telling the agent to re-snapshot.

2. **GestureDriver** (action)
   - Real pointer events (WidgetController-style), not direct `onPressed` calls — actions travel the same hit-test path as a real finger.
   - `tap(id)` — compute element center, pointer down/up.
   - `type(id, text)` — focus the field, then enter text.
   - `scroll(id, dy)` — drag on the scrollable element.
   - Off-screen target: probe attempts auto-scroll (`ensureVisible`); structured error if that fails.

3. **LogCollector** (ring buffer)
   - Captures `debugPrint`, Flutter errors (`FlutterError.onError`), and explicit `MilliLog.info/warn/error` calls.
   - Returns the last N lines on request.

4. **NetworkCollector**
   - `HttpOverrides` wraps all `dart:io` `HttpClient` traffic (covers `http` and Dio).
   - Records method, url, status, duration, sizes. Bodies are out of scope for MVP.

### `millipede_cli` (three internal units)

1. **AppRunner** — spawns `flutter run --debug -d <device>`, parses the VM service `ws://` URI from stdout, manages lifecycle (stop / hot-restart).
2. **VmBridge** — `vm_service` WebSocket connection; auto-reconnect on hot restart; dispatches `callServiceExtension('ext.millipede.…')`.
3. **McpServer** — stdio MCP server exposing the tool surface.

## MCP Tool Surface (MVP: 10 tools)

| Tool | Purpose |
|---|---|
| `boot` / `stop` | start / stop the app |
| `snapshot` | current screen as labeled elements |
| `tap` / `type` / `scroll` | gestures |
| `wait_for_route` | wait for navigation to settle (RouteObserver) |
| `get_logs` | recent logs |
| `get_network` | recent HTTP calls |
| `screenshot` | PNG via the VM service's built-in screenshot (cheap; diagnostics). Fallback if unavailable on the current Flutter version: probe-side `RenderRepaintBoundary` capture |

## Data Flow — canonical scenario

"Test login and confirm it succeeds":

```
Claude                millipede_cli              app (probe)
  │                        │                          │
  ├─ boot ────────────────>│ flutter run --debug      │
  │                        │ capture ws:// URI ──────>│ connected
  │<─ ready ───────────────│                          │
  ├─ snapshot ────────────>│ ext.millipede.snapshot ─>│ read tree + denoise
  │<─ [m1: email field, m2: password field, m3: login button]
  ├─ type(m1, "a@b.com") ─>│ ────────────────────────>│ real gesture
  ├─ type(m2, "1234") ────>│                          │
  ├─ tap(m3) ─────────────>│                          │
  ├─ wait_for_route ──────>│ wait for route settle ──>│ RouteObserver
  │<─ "/home" ─────────────│                          │
  ├─ get_network ─────────>│                          │
  │<─ POST /auth → 200 ────│<─────────────────────────│
  ├─ snapshot ────────────>│ (verify home screen)     │
  ▼
"Test passed: login + navigation to /home + auth returned 200"
```

All responses are compact JSON. The raw tree is never returned.

## Error Handling

Principle: every failure returns to the agent as a structured result it can act on — never a crash, never silence.

| Case | Behavior |
|---|---|
| `flutter run` fails (no device, build error) | `boot` returns truncated stderr + suggestion ("start the simulator first") |
| probe not installed in the app | CLI checks for `ext.millipede.*` after connecting; if absent, returns install instructions with the exact code line |
| tap on stale/vanished id | structured `stale_element` error + "take a new snapshot" |
| element off-screen | auto-scroll attempt (`ensureVisible`); structured error if it fails |
| developer hot-restarts | VmBridge reconnects automatically; extensions re-register with the new isolate |
| app crashes | VM service event → tools return `app_terminated` + recent logs automatically |
| `wait_for_route` timeout | returns current route + "unchanged" instead of hanging (configurable, default 10 s) |
| call during frame build | probe defers to post-frame callback — never touches the tree at an unsafe time |

**Release builds:** `MilliProbe.install()` returns immediately without registering anything — zero footprint, zero security risk.

## Testing Strategy

1. **Unit tests** (majority, fast)
   - Denoiser: known widget tree → exact expected elements (count, types, labels).
   - LogCollector: buffer cap, ordering.
   - NetworkCollector: method/status/duration capture.
   - CLI: URI parsing from recorded real stdout; MCP response shaping.
2. **Widget tests** (`flutter_test`)
   - GestureDriver: tap actually reaches `onPressed`, type fills the field, scroll moves the list — on real widgets inside `testWidgets`.
3. **E2E** (iOS Simulator)
   - Full demo_app scenario: boot → login → tab navigation → list → network/logs verification.
   - One script `tool/e2e.dart` drives the CLI with direct MCP commands (no AI) and asserts on responses — the same tools the agent uses.

Methodology: TDD — failing test first, then implementation.

## Decisions Log

- Scope: full from-scratch replacement; agent-wires is design reference only.
- MVP: minimal complete loop (boot/snapshot/act/wait/verify), not 24-tool parity.
- Platform: iOS Simulator first.
- API prefix: `Milli`.
- Validation: demo app inside the repo (repeatable, CI-able); real-app smoke test after stabilization.
- Free-form agent driving only in MVP; record-then-freeze deferred.
