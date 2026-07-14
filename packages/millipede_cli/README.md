# millipede_cli

The MCP server side of [millipede](../../README.md). It spawns `flutter run --debug`, connects to the probe over the Dart VM service WebSocket, and exposes 10 tools to Claude Code over stdio.

## Protocol

millipede_cli speaks **newline-delimited JSON-RPC on stdio** — one JSON object per line in, one JSON object per line out. This is the MCP (Model Context Protocol) stdio transport. You do not invoke the tools directly; Claude Code does.

## Flags

| Flag | Required | Description |
|---|---|---|
| `--project` | yes | Absolute path to the Flutter app to drive. |
| `--flutter-bin` | yes | Path to the `flutter` binary (e.g. `/Users/you/development/flutter/bin/flutter`). Needed because Claude Code may not inherit your shell PATH. |
| `--device` | no | Device or simulator UDID. If omitted, Flutter picks the default booted simulator. |

## Register with Claude Code

```bash
claude mcp add millipede -- dart run /Users/alamre/dev/millipede/packages/millipede_cli/bin/millipede_cli.dart \
  --project /path/to/your/app \
  --flutter-bin /Users/alamre/development/flutter/bin/flutter \
  --device 381568F1-2A0E-4EF4-A14D-968A28004B85
```

Adjust `--project`, `--flutter-bin`, and `--device` for your machine. After registration, Claude Code will start the server on demand and communicate with it over stdio MCP — no background daemon, no open ports.

## Running directly (for debugging)

You can pipe MCP messages to the CLI by hand:

```bash
dart run bin/millipede_cli.dart \
  --project /path/to/your/app \
  --flutter-bin /path/to/flutter \
  --device <udid>
```

Then write newline-terminated JSON-RPC requests on stdin and read responses on stdout. See the [MCP spec](https://spec.modelcontextprotocol.io/) for the wire format.

## Tools exposed

See the [root README tool table](../../README.md#mcp-tool-surface-10-tools) for the full list and descriptions.
