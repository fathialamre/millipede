# millipede_cli

The MCP server side of [millipede](../../README.md). It spawns `flutter run --debug`, connects to the probe over the Dart VM service WebSocket, and exposes 11 tools to Claude Code over stdio.

## Protocol

millipede_cli speaks **newline-delimited JSON-RPC on stdio** — one JSON object per line in, one JSON object per line out. This is the MCP (Model Context Protocol) stdio transport. You do not invoke the tools directly; Claude Code does.

## Flags

| Flag | Required | Description |
|---|---|---|
| `--project` | **yes** | Absolute path to the Flutter app to drive. |
| `--flutter-bin` | no | Path to the `flutter` binary. Auto-detected from PATH `flutter`, then `~/development/flutter/bin`, `~/flutter/bin`, `/opt/homebrew/bin`, `/usr/local/bin`. Supply only if auto-detection fails. |
| `--device` | no | Device or simulator UDID. If omitted, the agent calls `list_devices` at runtime to discover available devices and passes one to `boot`. |

## Install (compiled binary)

Compile a self-contained binary with the install script from the repo root:

```bash
./tool/install.sh                          # → ~/.local/bin/millipede
./tool/install.sh /usr/local/bin/millipede # custom path
```

**Manual equivalent:**

```bash
# from repo root
dart compile exe packages/millipede_cli/bin/millipede_cli.dart -o ~/.local/bin/millipede
```

The binary is self-contained — no Dart toolchain required at runtime.

## Register with Claude Code

```bash
claude mcp add millipede -- millipede --project /abs/path/to/your/app
```

`--flutter-bin` and `--device` are optional (see Flags above). After registration, Claude Code starts the server on demand over stdio MCP — no background daemon, no open ports.

## Running directly (for debugging)

You can pipe MCP messages to the binary by hand:

```bash
millipede --project /path/to/your/app
```

Then write newline-terminated JSON-RPC requests on stdin and read responses on stdout. See the [MCP spec](https://spec.modelcontextprotocol.io/) for the wire format.

## Tools exposed

See the [root README tool table](../../README.md#mcp-tool-surface-11-tools) for the full list and descriptions. The 11 tools are: `list_devices`, `boot`, `stop`, `snapshot`, `tap`, `type`, `scroll`, `wait_for_route`, `get_logs`, `get_network`, `screenshot`.
