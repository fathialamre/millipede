# Contributing to Millipede

## Prerequisites

- **Flutter >= 3.41** on your `PATH` (`flutter --version` to confirm).
- **Dart >= 3.11** (ships with Flutter; the workspace `pubspec.yaml` enforces `sdk: ^3.11.0`).
- The repository is a **Dart pub workspace** — dependencies for all packages are resolved from the root.

## Getting Started

```sh
git clone https://github.com/<org>/millipede.git
cd millipede
flutter pub get
```

`flutter pub get` at the root resolves the workspace and fetches dependencies for all three members (`millipede_probe`, `millipede_cli`, `examples/demo_app`) in one step.

## Running Tests

### Probe (Flutter unit + widget tests)

```sh
cd packages/millipede_probe
flutter test
```

The probe test suite uses `flutter_test` and covers denoiser logic, log/network ring buffers, route settling, widget-level gesture tests (`testWidgets`), and the dispatcher's error shaping.

### CLI (Dart unit tests)

```sh
cd packages/millipede_cli
dart test
```

The CLI test suite covers the run-event parser, VM bridge retry logic, device lister, flutter binary resolver, MCP server JSON-RPC handling, tool response shaping, the `doctor` check logic, and the argument parser.

### Static analysis

Run the analyzer on both packages before opening a PR:

```sh
cd packages/millipede_probe && flutter analyze
cd packages/millipede_cli && dart analyze
```

### End-to-End Test

```sh
dart run tool/e2e.dart
```

This script boots `examples/demo_app` on a real iOS Simulator (must be booted before running), drives the full boot → login → navigation → network/log verification sequence using the MCP tools directly, and asserts on responses. It is slower than unit tests and requires a simulator; it is not run in fast local loops but should pass before a release.

## Building the CLI Binary

```sh
./tool/install.sh
```

This compiles the `millipede_cli` package into a native binary and places it on your `PATH`. Run this to test the compiled binary locally. The script also sets the probe path so `millipede doctor` and `millipede init` can locate the probe package.

## Project Layout

```
millipede/
├─ packages/
│  ├─ millipede_probe/   # Flutter library — dev_dependency in the app under test
│  └─ millipede_cli/     # Dart CLI — MCP server + app runner
├─ examples/
│  └─ demo_app/          # validation app used by e2e.dart
├─ tool/
│  ├─ e2e.dart           # end-to-end test script
│  └─ install.sh         # compile + install millipede binary
├─ docs/
│  └─ architecture.md    # system design and component walkthrough
└─ pubspec.yaml          # workspace root
```

## Conventions

### Test-Driven Development

Write a failing test first, then implement. This is not optional — all production code in this repository was written test-first. When fixing a bug, add a regression test that reproduces it before touching implementation code.

### Public API Prefix

All public-facing types and functions use the `Milli` prefix: `MilliProbe`, `MilliLog`, `MilliDispatcher`, `MilliSession`, `MilliRouteObserver`, etc. This makes the API surface grep-able and avoids collisions with Flutter internals.

### Single Responsibility per File

Each source file owns exactly one unit of behavior. `log_collector.dart` owns `LogCollector` and `MilliLog`. `route_tracker.dart` owns `RouteTracker` and `MilliRouteObserver`. Resist the urge to add a convenience function to an unrelated file; add a new file instead.

### Null-aware element insertion

Use the null-aware element syntax (`key: ?value`) rather than `if (value != null) key: value` in map literals. Avoid `// ignore: use_null_aware_elements` except in code that intentionally cannot use the feature.

### No stray stdout writes in the CLI

`millipede serve` speaks **newline-delimited JSON-RPC 2.0 over stdout**. Any stray `print()` or `stdout.writeln()` call in the serve path will corrupt the MCP framing and break Claude Code's ability to parse responses. Diagnostics, debug output, and user-facing messages in subcommands (`doctor`, `init`, `register`) write to `stdout` only when they are the entire output of that subcommand. Never use `print()` in a code path that could execute during `serve`.

### Injected dependencies for testability

All I/O-performing classes accept injectable dependencies (executable paths, `exists` predicates, `whichFlutter` callbacks). The production factories (`AppRunner.flutter()`, `DeviceLister.flutter()`, `resolveFlutterBinAuto()`) wire up real I/O; tests pass fakes. This pattern must be maintained for any new I/O-performing unit.

## Commit Style

Follow [Conventional Commits](https://www.conventionalcommits.org/):

```
feat(probe): add scroll gesture with multi-step pointer events
fix(cli): handle RPCError -32601 as ProbeMissingException
test(cli): cover hot-restart retry in VmBridge
chore: bump version to 0.4.0
```

Keep the subject line at or under 72 characters. Add a body when the "why" is not obvious from the subject. Reference related issues (`Closes #42`) in the footer.

## Opening a Pull Request

1. Fork the repository and create a feature branch from `main`.
2. Make sure `flutter test` (probe), `dart test` (CLI), and both `analyze` commands pass cleanly.
3. Open a PR against `main` with a short description of the change and why it is needed.
4. If the change affects the public API or system architecture, update `docs/architecture.md` accordingly.

## Code of Conduct

Be kind. Treat contributors and reviewers with respect. Constructive feedback on code is welcome; personal criticism is not.
