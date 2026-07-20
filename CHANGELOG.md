# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.0] — 2026-07-19

### Added

- **Five new gestures** exposed as MCP tools — `long_press`, `double_tap`,
  `swipe` (Dismissible/PageView/carousels), `drag` (ReorderableListView, via
  `to_id` + `hold_ms`), and `pinch` (multi-touch zoom). Each synthesizes real
  pointer events through the probe, mirroring `tap`/`type`/`scroll`.
- Session recording: every MCP session is written to `.millipede/sessions/`
  (`meta.json` + `events.jsonl` + per-gesture screenshots). Disable with
  `MILLIPEDE_RECORD=0`.
- `millipede dashboard` — a local web report (Master–Detail) that replays a
  recorded session with screenshots, element overlays, network, logs, and routes.
- `note_result` MCP tool — records a pass/fail verdict into the session.
- Probe `snapshot` now returns the logical `screen` size (probe 0.5.1) for exact
  overlay alignment.

### Fixed

- Probe screenshots now capture the full screen at device resolution. The
  capture bounded the image by the logical view size while the root layer
  paints in physical pixels, yielding a zoomed top-left crop; it now uses
  `flutterView.physicalSize` (probe 0.5.1).

## [0.3.0] — 2026-07-15

### Added

- **`millipede doctor`** subcommand — preflight diagnostics that check the flutter binary, connected devices, project structure, and probe wiring before handing off to Claude Code.
- **`millipede init <app-path>`** subcommand — patches a target app's `pubspec.yaml` (adds `millipede_probe` as a dev-dependency) and `main.dart` (inserts `MilliProbe.install()`) idempotently, then prints the `navigatorObservers` reminder line.
- **`millipede register`** subcommand — runs `claude mcp add millipede -- millipede --project <path>` so manual registration is a single command.
- **`millipede help` / `--help`** — structured help text for all subcommands.
- **Single-source version** — version string defined once in `tool/install.sh` and stamped into the binary at build time; no more drift between install script and source.
- Published `millipede_probe` to pub.dev; `millipede init` now adds it as a versioned dependency (`millipede_probe: ^0.3.0`). Use `--probe-path` for a local path dependency.

## [0.2.0] — 2026-07-15

### Added

- **`list_devices` MCP tool** — enumerates connected devices and simulators at runtime; the agent calls this before `boot` to pick a device ID rather than requiring it at registration time.
- **Flutter-bin auto-detection** — the CLI probes common install locations (`PATH`, `~/development/flutter/bin`, `~/flutter/bin`, `/opt/homebrew/bin`, `/usr/local/bin`) so `--flutter-bin` is optional in most setups.
- **`tool/install.sh`** — compiles `millipede_cli` to a standalone binary (no Dart toolchain required at runtime) and installs it to `~/.local/bin/millipede` or a user-supplied path.

### Changed

- MCP server registration simplified — device selection moved to runtime (`list_devices` + `boot`), so `claude mcp add` no longer requires a `--device` flag.

## [0.1.0] — 2026-07-15

### Added

- **`millipede_probe`** Flutter library — registers `ext.millipede.*` Dart VM service extensions; strict no-op in release builds (`kReleaseMode`). Public API: `MilliProbe.install()`, `MilliProbe.routeObserver`, `MilliLog.info/warn/error`.
- **`millipede_cli`** MCP stdio server — spawns `flutter run --debug --machine`, connects to the VM service over WebSocket (`package:vm_service`), and exposes 10 tools: `boot`, `stop`, `snapshot`, `tap`, `type`, `scroll`, `wait_for_route`, `get_logs`, `get_network`, `screenshot`.
- **Denoised perception** — live widget tree distilled to ~15–25 labeled elements per screen with stable `m<N>` ids.
- **Demo app** — `examples/demo_app` with fake login, tabs, list view, and fake HTTP calls for end-to-end validation.
- **iOS Simulator e2e** — 16-check scenario validated end-to-end on iOS Simulator (probe: 30 tests; CLI: 95 tests).

[0.4.0]: https://github.com/fathialamre/millipede/releases/tag/v0.4.0
[0.3.0]: https://github.com/fathialamre/millipede/releases/tag/v0.3.0
[0.2.0]: https://github.com/fathialamre/millipede/releases/tag/v0.2.0
[0.1.0]: https://github.com/fathialamre/millipede/releases/tag/v0.1.0
