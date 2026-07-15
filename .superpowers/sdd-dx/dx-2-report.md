# DX-2 Report: flutter-bin auto-detect

## TDD Red/Green

- **RED**: `test/flutter_bin_test.dart` written first against missing `lib/src/flutter_bin.dart` → compile error (7 tests failed to load).
- **GREEN**: `lib/src/flutter_bin.dart` implemented → all 7 new tests passed immediately.

## Full Suite

- Baseline: 31 tests
- After changes: **38 tests — All tests passed!**
- `dart analyze`: **No issues found** (one `use_null_aware_elements` info caught and fixed: `if (whichResult != null) whichResult,` → `?whichResult,`).

## Candidate Order Implemented

1. `which flutter` (PATH lookup via `Process.runSync`) — skipped if `which` throws or exits non-zero
2. `$HOME/development/flutter/bin/flutter`
3. `$HOME/flutter/bin/flutter`
4. `/opt/homebrew/bin/flutter`
5. `/usr/local/bin/flutter`

HOME-based candidates are silently skipped if `HOME` is null.

## stderr-only Notices

All diagnostic output uses `stderr.writeln(...)` only. `stdout` remains the exclusive JSON-RPC channel. Two messages:
- On success: `millipede: using flutter at <resolved_path>`
- On failure: `millipede: could not auto-detect flutter; pass --flutter-bin`

Fallback when nothing found: bare `'flutter'` (same as prior default).

## Files Changed

| File | Change |
|------|--------|
| `packages/millipede_cli/lib/src/flutter_bin.dart` | NEW — pure `FlutterBin.resolve` |
| `packages/millipede_cli/test/flutter_bin_test.dart` | NEW — 7 unit tests (pure, no FS) |
| `packages/millipede_cli/bin/millipede_cli.dart` | MODIFIED — wired auto-detection, `--flutter-bin` now optional |

## Deviations

None. Implemented exactly as specified.

## Concerns

None. `_whichFlutter()` is wrapped in try/catch so it is safe on Windows or systems where `which` is absent.
