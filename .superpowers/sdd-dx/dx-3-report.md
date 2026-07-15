# DX-3 Report: Turnkey install script + simplified setup docs

## What install.sh does

`tool/install.sh` (executable) is a portable bash script that:

1. Locates `dart` by checking `command -v dart` first, then probing `~/development/flutter/bin/dart`, `~/flutter/bin/dart`, `/opt/homebrew/bin/dart`, `/usr/local/bin/dart` in order. Exits with a clear error if dart is not found.
2. Resolves `REPO` as the parent of the script's own directory (so it works regardless of cwd).
3. Accepts an optional first argument as the output path; defaults to `~/.local/bin/millipede`.
4. Creates the output directory with `mkdir -p`.
5. Runs `dart compile exe packages/millipede_cli/bin/millipede_cli.dart -o <OUT>` — produces a self-contained binary with no runtime Dart dependency.
6. Prints the exact `claude mcp add` command to run next, with notes that `--flutter-bin` and `--device` are optional.

## Doc changes

### README.md (root)
- Step 3 renamed to "Install the CLI": shows `./tool/install.sh` and the `dart compile exe` manual equivalent.
- Step 4 (new) "Register with Claude Code": minimal `claude mcp add millipede -- millipede --project /abs/path` form. Explains `--flutter-bin` auto-detection chain and that `--device` is optional via `list_devices`.
- MCP tool surface section heading updated 10 → 11 tools; `list_devices` added as first row with description.
- Architecture prose updated 10-tool → 11-tool.
- No `dart pub global activate` anywhere in the file.

### packages/millipede_cli/README.md
- Flags table: `--flutter-bin` marked optional with auto-detection chain; `--device` marked optional with `list_devices` note.
- Install section replaced: `./tool/install.sh` + `dart compile exe` manual equivalent; note that binary is self-contained.
- Registration line uses compiled `millipede` binary (not `dart run ...`).
- "Running directly" section updated to use binary form.
- Tool count and link anchor updated to 11.
- No `dart pub global activate` anywhere.

## Confirmation

- No `dart pub global activate` remains in any doc file — confirmed by inspection.
- 11 tools listed: list_devices, boot, stop, snapshot, tap, type, scroll, wait_for_route, get_logs, get_network, screenshot.
- `--flutter-bin` documented as OPTIONAL with auto-detection chain.
- `--device` documented as OPTIONAL (agent calls list_devices at runtime).

## Files changed

- `tool/install.sh` — new, chmod +x
- `README.md` — install/run + Claude Code sections replaced; tool table updated to 11
- `packages/millipede_cli/README.md` — flags table, install, registration, tool count updated

## Concerns

- The `dart compile exe` step requires the Dart SDK to be present on the developer's machine at install time (expected; runtime is standalone).
- `~/.local/bin` must be on PATH for the `millipede` command to work without a full path — the install script prints the exact output path so users can verify.
- Auto-detection of `flutter`/`dart` uses a fixed set of common paths; exotic SDK installations may still need `--flutter-bin`.
