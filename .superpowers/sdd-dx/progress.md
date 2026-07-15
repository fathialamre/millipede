# millipede DX gaps — SDD Progress Ledger

Branch: millipede-dx (off main @ 5996447)
Goal: close agent-wires DX gaps — list_devices tool, flutter-bin auto-detect, global activation + simpler setup docs.

## Design (user-approved)
- DX-1: `list_devices` MCP tool (11th). CLI runs `<flutterBin> devices --machine`, returns [{id,name,platform,emulator,supported}].
- DX-2: flutter-bin auto-detect → `--flutter-bin` optional (try PATH `flutter`, then ~/development/flutter/bin, ~/flutter/bin, /opt/homebrew/bin). `dart pub global activate --source path` → short `millipede_cli` command.
- DX-3: README simpler-setup + re-register millipede without pinned --device.

## Tasks
DX-1: complete (commit 5996447..e1af402, Approved; list_devices tool, 11 tools, CLI 31/31). Minors→final: `stdout` local shadows dart:io global in device_lister.list(); handler test uses string-contains not jsonDecode; wrong-typed fields null-ified not dropped.
DX-2: complete (commit e1af402..fd4e5b5, Approved; flutter-bin auto-detect, CLI 38/38; stderr-only notices verified). Minor→final: `_whichFlutter()` runs even when --flutter-bin given (wasted subprocess); a resolver test predicate is loose.

## KEY FINDING (mechanism correction)
`dart pub global activate` is WRONG for this workspace CLI: the activated path package has `resolution: workspace`, so `pub global run` RE-RESOLVES on every invocation and prints "Resolving dependencies…/No dependencies would change…" to **STDOUT**, corrupting the MCP JSON-RPC channel. Verified.
CORRECT mechanism = `dart compile exe packages/millipede_cli/bin/millipede_cli.dart -o millipede` → standalone binary. Verified: stdout carries ONLY the JSON-RPC response (stderr carries the "using flutter at …" notice). Plain `dart run <abspath>` is also clean. So DX-3 ships a COMPILED `millipede` binary on PATH, not a global-activated package.
