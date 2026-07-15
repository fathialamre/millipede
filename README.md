# millipede

Millipede lets an AI agent perceive, drive, and verify a live Flutter app during development. You give it free-form natural-language instructions — "test login with a wrong password and confirm an error message appears" — and the agent improvises the steps itself: it reads the screen as labeled elements, performs real gestures (pointer events, not `onPressed` calls), and verifies outcomes through logs and network traffic. No pre-recorded scripts. No brittle selectors. Every run is live exploration.

## Architecture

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

`millipede_probe` is a Flutter dev-dependency that registers VM service extensions on the running Dart isolate. `millipede_cli` is a Dart CLI that spawns `flutter run --debug`, connects to the probe over the VM service WebSocket, and exposes the 11-tool surface to Claude Code over stdio MCP.

## Quick start

### 1. Add the probe to your app

```yaml
# your app's pubspec.yaml
dev_dependencies:
  millipede_probe:
    path: ../millipede/packages/millipede_probe   # until published to pub.dev
```

### 2. Install the probe in main.dart

```dart
import 'package:millipede_probe/millipede_probe.dart';

Future<void> main() async {
  MilliProbe.install();   // no-op in release builds
  runApp(const MyApp());
}

// In your MaterialApp:
// MaterialApp(
//   navigatorObservers: [MilliProbe.routeObserver],
//   ...
// )
```

`MilliProbe.install()` is safe to leave in your code permanently — it is a strict no-op when `kReleaseMode` is true.

### 3. Install the CLI

Run the install script from the millipede repo root. It compiles a self-contained binary and places it at `~/.local/bin/millipede` (or any path you supply):

```bash
./tool/install.sh                          # → ~/.local/bin/millipede
./tool/install.sh /usr/local/bin/millipede # custom path
```

**Manual equivalent:**

```bash
# from repo root
dart compile exe packages/millipede_cli/bin/millipede_cli.dart -o ~/.local/bin/millipede
```

The binary is self-contained — no `pub get`, no runtime Dart toolchain required.

### 4. Register with Claude Code

```bash
claude mcp add millipede -- millipede --project /abs/path/to/your/app
```

- `--flutter-bin` is **auto-detected** (checks PATH `flutter`, then `~/development/flutter/bin`, `~/flutter/bin`, `/opt/homebrew/bin`, `/usr/local/bin`). Only supply it if auto-detection fails on your machine.
- `--device` is **optional** — the agent calls `list_devices` at runtime to discover available simulators/devices and passes one to `boot`.

After registration, ask Claude anything about your app and it will boot the simulator, explore the UI, and verify outcomes — all without you touching Xcode or writing a test file.

## MCP tool surface (11 tools)

| Tool | Purpose |
|---|---|
| `list_devices` | List available devices and simulators. Call before `boot` to discover device IDs. |
| `boot` | Start the Flutter app (`flutter run --debug`) and connect to its millipede probe. Must be called before any other tool. |
| `stop` | Stop the running app and disconnect. |
| `snapshot` | Current screen as ~15–25 labeled elements (id, type, label, text, rect). Ids go stale after the UI changes — re-snapshot. |
| `tap` | Tap an element by snapshot id (real pointer events). |
| `type` | Focus a text field by id and type text into it. |
| `scroll` | Drag-scroll a scrollable element. `dy > 0` scrolls content down. |
| `wait_for_route` | Wait until navigation settles after an action. Returns `{route, changed}`. Never hangs (default timeout 10 s). Pass `from_route` (the route before the action) to correctly detect navigations that completed before this call arrived. |
| `get_logs` | Recent app logs (`debugPrint`, Flutter errors, `MilliLog`). |
| `get_network` | Recent HTTP calls: method, url, status, durationMs. Use to verify outcomes, not just gestures. |
| `screenshot` | PNG screenshot of the current screen (diagnostics). |

## Logging from your app

```dart
import 'package:millipede_probe/millipede_probe.dart';

MilliLog.info('user signed in');
MilliLog.warn('token expiring soon');
MilliLog.error('checkout failed: $e');
```

Logs are surfaced through `get_logs` so the agent can read them as part of verification.

## Limitations (MVP)

- **Debug builds only.** The probe registers nothing in release builds — this is intentional.
- **iOS Simulator validated first.** Android emulator support is architecture-neutral but not yet officially validated.
- **No WebView content.** Elements inside a `WebView` are not visible to the tree reader.
- **No HTTP request/response bodies.** `get_network` returns method, url, status, and duration only.
- **No native iOS dialogs.** System permission dialogs, alerts, and share sheets are outside Flutter's render tree.
- **No state-management introspection.** Riverpod providers, Bloc state, etc. are not directly observable (use `get_logs` + `MilliLog` instead).

**Next milestone:** record-then-freeze test generation — sessions driven by the agent become stable, replayable test files.
