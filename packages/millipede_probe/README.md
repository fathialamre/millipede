# millipede_probe

[![pub package](https://img.shields.io/pub/v/millipede_probe.svg)](https://pub.dev/packages/millipede_probe)

A Flutter dev-dependency that gives the [millipede](../../README.md) agent the ability to perceive, drive, and verify your app from the outside. It is a strict no-op in release builds — zero footprint, zero security risk.

## Install

Add `millipede_probe` to your app's `pubspec.yaml` dev_dependencies:

```yaml
# your app's pubspec.yaml
dev_dependencies:
  millipede_probe: ^0.3.0
```

Then run `flutter pub get` in your app directory.

### Local development (unpublished changes)

If you are working on the probe itself and want to test local changes, use a path dependency instead:

```yaml
# your app's pubspec.yaml
dev_dependencies:
  millipede_probe:
    path: <path-to-millipede>/packages/millipede_probe
```

## Three-line setup in main.dart

```dart
import 'package:millipede_probe/millipede_probe.dart';

Future<void> main() async {
  MilliProbe.install();           // 1. register VM service extensions
  runApp(const MyApp());
}

// 2. pass the route observer to MaterialApp
// MaterialApp(
//   navigatorObservers: [MilliProbe.routeObserver],
//   ...
// )
```

That is the entire install. No build configuration. No generated code.

## What gets captured

| Channel | What the agent sees |
|---|---|
| **Widget tree** | ~15–25 labeled elements per screen (id, type, text/label, bounding rect). Intermediate layout widgets (Padding, Center, ColoredBox, …) are filtered out. |
| **Gestures** | Real pointer events — tap, type, drag-scroll. Same hit-test path as a real finger. |
| **Logs** | `debugPrint` output, `FlutterError.onError`, and explicit `MilliLog` entries (ring buffer, last N lines). |
| **Network** | All `dart:io` `HttpClient` traffic (covers `http` and Dio): method, url, status, duration. Bodies are not captured. |
| **Routes** | Current route name after every navigation; `wait_for_route` settles correctly even for instant navigations. |
| **Screenshots** | PNG captured from the root repaint boundary — no VM service private API required. |

## Release build guarantee

`MilliProbe.install()` checks `kReleaseMode` at startup and returns immediately without registering any VM service extensions. Nothing is compiled out of your app binary — the library is a dev-dependency — but if you ever include it in a release build by accident, it will not expose any surface.

## MilliLog — structured app logging

Use `MilliLog` to emit log entries the agent can read via `get_logs`:

```dart
import 'package:millipede_probe/millipede_probe.dart';

MilliLog.info('user signed in');
MilliLog.warn('retry attempt');
MilliLog.error('checkout failed: $e');
```

Entries appear alongside `debugPrint` and Flutter framework errors in the agent's log view. Prefer `MilliLog` over `debugPrint` for events you want the agent to act on — the level field (`info`/`warn`/`error`) makes them easier to filter.
