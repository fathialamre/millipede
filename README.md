# millipede

An in-app Flutter probe + MCP CLI — an AI agent perceives, drives, and verifies your live app.

[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Dart ≥ 3.11](https://img.shields.io/badge/dart-%3E%3D3.11-0175C2.svg)](https://dart.dev)
[![Flutter ≥ 3.41](https://img.shields.io/badge/flutter-%3E%3D3.41-02569B.svg)](https://flutter.dev)
[![pub package](https://img.shields.io/pub/v/millipede_probe.svg)](https://pub.dev/packages/millipede_probe)

Give Claude Code a plain-English instruction — *"test login with a wrong password and confirm an error message appears"* — and it improvises every step: reads the screen as labeled elements, performs real pointer-event gestures, waits for navigation to settle, and verifies the outcome through live HTTP traffic and app logs. No pre-recorded scripts. No brittle selectors. Every run is live exploration by the agent.

**Why millipede is different:**

- **Real verification, not just tapping.** The agent inspects HTTP calls, app logs, and route changes to confirm an action *worked* — not just that it *happened*.
- **Denoised perception.** The live widget tree has hundreds of raw nodes. Millipede distills each screen to ~15–25 labeled elements with stable `m<N>` ids, so the agent focuses on what matters.
- **No pre-recorded scripts.** Nothing to record, nothing to maintain. You describe the scenario in plain English; the agent improvises the steps.
- **Runs on your Claude Code subscription.** Millipede exposes an MCP stdio server — no separate API key, no extra cloud account beyond your existing Claude usage.

## Architecture

```
┌─────────────── developer machine ───────────────────────┐
│                                                          │
│  Claude Code ──MCP(stdio)──> millipede_cli               │
│                                  │                       │
│                        flutter run --debug               │
│                                  │                       │
│                        WebSocket (vm_service)            │
│                                  ▼                       │
│  ┌──────── device / simulator ───────────────────┐       │
│  │  user app + millipede_probe                   │       │
│  │  (registers ext.millipede.* service           │       │
│  │   extensions on the Dart VM service)          │       │
│  └───────────────────────────────────────────────┘       │
└──────────────────────────────────────────────────────────┘
```

## Requirements

| | |
|---|---|
| Dart | ≥ 3.11 (tested 3.11.5) |
| Flutter | ≥ 3.41 (tested 3.41.9); must be on `PATH` to build the binary |
| Platform | macOS or Linux; iOS Simulator validated end-to-end; Android follows the same VM-service path but is not yet officially validated |

## Install

Clone the repo and run the install script. It compiles a self-contained binary and places it at `~/.local/bin/millipede`:

```bash
git clone https://github.com/fathialamre/millipede.git
cd millipede
./tool/install.sh                             # → ~/.local/bin/millipede
./tool/install.sh /usr/local/bin/millipede    # custom destination
```

Make sure `~/.local/bin` is on your `PATH`. The binary needs no Dart toolchain at runtime — `flutter` is only required at build time, and the CLI auto-detects it at runtime (or pass `--flutter-bin` if auto-detection fails on your machine).

> **Note:** Do not use `dart pub global activate millipede_cli`. This is a pub workspace, so activation re-resolves dependencies on every invocation and prints pub output to stdout, corrupting the MCP JSON-RPC channel.

## Quick Start

The following steps wire the probe into one Flutter app. Repeat for each app you want to test.

### Step 1 — Install the probe

```bash
millipede init /path/to/your/app
```

`init` patches `pubspec.yaml` (adds `millipede_probe: ^0.3.0` as a dev-dependency) and `main.dart` (adds `MilliProbe.install()` before `runApp`). It prints a one-liner reminder to add the route observer.

After running `init`, run `flutter pub get` in your app directory to fetch `millipede_probe` from pub.dev:

```bash
cd /path/to/your/app
flutter pub get
```

> **Local probe development:** If you are testing unpublished probe changes, pass `--probe-path <path-to-millipede>/packages/millipede_probe` to `init` and it will add a local path dependency instead.

### Step 2 — Add the route observer

Open your `MaterialApp` and add `MilliProbe.routeObserver` to `navigatorObservers`:

```dart
import 'package:millipede_probe/millipede_probe.dart';

MaterialApp(
  navigatorObservers: [MilliProbe.routeObserver],
  // ...
)
```

This enables `wait_for_route` to track in-app navigation. `MilliProbe.install()` is a strict no-op in release builds — safe to leave in permanently.

### Step 3 — Register with Claude Code

```bash
cd /path/to/your/app
millipede register
# or from anywhere:
millipede register --project /path/to/your/app
```

This runs `claude mcp add millipede -- millipede --project <path>` for you.

### Step 4 — Verify the setup

```bash
millipede doctor --project "$(pwd)"
```

When all checks pass, open Claude Code in your app directory and start testing:

```
Test that logging in with an invalid password shows an error message.
Try signing up with a duplicate email and confirm the right error appears.
Navigate to the settings screen and verify dark mode toggles correctly.
```

The agent boots the simulator, explores the UI, and verifies outcomes — no Xcode, no test files written.

## Commands

| Command | Description |
|---|---|
| `millipede` | Start the MCP stdio server (the default — this is what Claude Code invokes). |
| `millipede doctor [--project <path>]` | Preflight check: flutter binary, devices, project setup, probe wiring. |
| `millipede init <app-path>` | Patch the target app's `pubspec.yaml` and `main.dart` to install the probe. |
| `millipede register [--project <path>]` | Register this server with Claude Code via `claude mcp add`. |
| `millipede dashboard [--project <path>] [--port <n>] [--no-open]` | Serve the local web report of recorded sessions (default port 4700). |
| `millipede help` / `--help` | Print help text. |

### Viewing test sessions

Every run is recorded to `.millipede/sessions/`. To review one:

    millipede dashboard --project /path/to/your/app

This opens a local report (http://localhost:4700) listing every session; open
one for a step-by-step replay — screenshots with element overlays, plus the
network calls, logs, and route changes tied to each step. Disable recording
with `MILLIPEDE_RECORD=0`.

## MCP Tools

The CLI exposes 16 tools over stdio MCP (newline-delimited JSON-RPC 2.0):

| Tool | Description |
|---|---|
| `list_devices` | List available devices and simulators. Call before `boot` to pick a device ID. |
| `boot` | Start the app (`flutter run --debug`) and connect to the millipede probe. Call this first. |
| `stop` | Stop the running app and disconnect the probe. |
| `snapshot` | Current screen as ~15–25 labeled elements (`id`, `type`, `label`, `text`, `rect`). Ids go stale after a UI change — re-snapshot. |
| `tap` | Tap an element by snapshot id (real pointer events, not `onPressed`). |
| `type` | Focus a text field by id and type text into it. |
| `scroll` | Drag-scroll a scrollable element. `dy > 0` scrolls content down. |
| `long_press` | Long-press an element by snapshot id (holds the pointer for `hold_ms`, default 600 ms). |
| `double_tap` | Double-tap an element by snapshot id. |
| `swipe` | Swipe across an element (direction: `up`/`down`/`left`/`right`; distance defaults to 200 px). Suitable for Dismissible, PageView, and carousels. |
| `drag` | Drag one element onto another by snapshot id. Use `to_id` to specify the drop target; `hold_ms` controls the press duration before dragging (default 0 ms). Suitable for ReorderableListView. |
| `pinch` | Pinch-zoom an element using two synthetic pointer tracks. `scale > 1` zooms in, `scale < 1` zooms out. |
| `wait_for_route` | Wait until navigation settles after an action. Returns `{route, changed}`. Pass `from_route` to catch fast navigations that complete before this call arrives. Never hangs (10 s default timeout). |
| `get_logs` | Recent app logs: `debugPrint`, Flutter framework errors, and `MilliLog` entries. |
| `get_network` | Recent HTTP calls: method, url, status, durationMs. Use to verify outcomes, not just gestures. |
| `screenshot` | PNG screenshot of the current screen (for diagnostics). |

### Logging from your app

```dart
import 'package:millipede_probe/millipede_probe.dart';

MilliLog.info('user signed in');
MilliLog.warn('token expiring soon');
MilliLog.error('checkout failed: $e');
```

`MilliLog` entries appear in `get_logs` and are visible to the agent during verification.

## How It Works

`millipede_probe` registers `ext.millipede.*` Dart VM service extensions on the running isolate. `millipede_cli` spawns `flutter run --debug --machine`, waits for the VM service WebSocket URI, connects via `package:vm_service`, and calls those extensions on every tool invocation. The denoiser walks the live element tree and keeps ~15–25 semantically distinct nodes per screen, each stamped with a stable `m<N>` label so the agent can refer to elements across a multi-step scenario. Errors and logs are captured in-band and surfaced through `get_logs`, so the agent can distinguish "the button was tapped" from "the request actually succeeded."

See [docs/architecture.md](docs/architecture.md) for full detail.

## Limitations

- **Debug/profile builds only.** The probe is a strict no-op in release builds — this is intentional.
- **iOS Simulator validated.** Android emulator follows the same VM-service path but is not yet officially validated.
- **No WebView content.** Elements inside a `WebView` widget are invisible to the tree reader.
- **HTTP metadata only.** `get_network` captures method, url, status, and duration — no request or response bodies.
- **No native system dialogs.** iOS permission dialogs, share sheets, and native alerts are outside Flutter's render tree.
- **No state-management introspection.** Riverpod providers, Bloc state, etc. are not directly observable; use `MilliLog` to surface what you need.

## Roadmap

- **Record-then-freeze** — ✅ sessions are recorded to `.millipede/sessions/`; freeze-to-test is next.
- **Semantic-map persistence** — reuse labeled element maps across runs.
- **Human dashboard** — ✅ `millipede dashboard` renders a per-session Master–Detail report.

## Contributing

Contributions are welcome. Please open an issue before sending a large pull request. See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

## License

MIT — see [LICENSE](LICENSE).
