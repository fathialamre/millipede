# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.3.0] - 2026-07-15

### Added

- `doctor` subcommand: preflight checks (flutter binary, devices, project, probe wiring)
- `init <app>` subcommand: patch target app's `pubspec.yaml` and `main.dart` to install the probe
- `register` subcommand: register this server with Claude Code via `claude mcp add`
- `help` and `--help` flags

### Changed

- Single-source version constant

## [0.2.0] - 2026-07-15

### Added

- `list_devices` MCP tool
- Flutter binary auto-detection (`--flutter-bin` optional)

### Changed

- Distribute as a compiled binary via `tool/install.sh`

## [0.1.0] - 2026-07-15

### Added

- Initial release: MCP stdio server (newline-delimited JSON-RPC 2.0)
- 10 tools: `boot`, `stop`, `snapshot`, `tap`, `type`, `scroll`, `wait_for_route`, `get_logs`, `get_network`, `screenshot`
- Flutter `run --machine` app runner
- VM service WebSocket bridge
- Hot-restart resilience
