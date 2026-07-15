# DX-1 Report: list_devices tool

## TDD Red/Green Evidence

**RED** (before `lib/src/device_lister.dart` existed):
```
Failed to load "test/device_lister_test.dart":
  Error: Error when reading 'lib/src/device_lister.dart': No such file or directory
  Error: Method not found: 'DeviceLister'.
00:00 +0 -1: Some tests failed.
```

**GREEN** (after implementation):
```
00:00 +4: All tests passed!
```

## Full Suite

- **Before**: 26 tests
- **After**: 31 tests (+5: 4 in `device_lister_test.dart`, 1 `list_devices` handler assertion in `tools_test.dart`)
- `dart test`: `00:01 +31: All tests passed!`
- `dart analyze`: `No issues found!`

## Files Changed

| File | Change |
|---|---|
| `lib/src/device_lister.dart` | NEW — `DeviceLister` class with `list()` + factory |
| `test/fixtures/fake_devices.dart` | NEW — fixture printing 2-device JSON array |
| `test/device_lister_test.dart` | NEW — 4 tests (happy path, garbage stdout, non-zero exit, factory) |
| `lib/src/tools.dart` | Added `DeviceLister deviceLister` to `MilliSession`; added `list_devices` tool first in `buildTools` |
| `test/tools_test.dart` | Added `deviceLister` to `_session()`; renamed "10 MVP" test to "11 tools in order"; added `list_devices` handler test |
| `bin/millipede_cli.dart` | Wired `DeviceLister.flutter(flutterBin)` into `MilliSession` |

## Exact Tool Order (11)

```
list_devices, boot, stop, snapshot, tap, type, scroll,
wait_for_route, get_logs, get_network, screenshot
```

## Deviations

None. All steps followed as specified. The `list_devices` tool is first as required.

## Concerns

None. `DeviceLister.list()` tolerates all failure modes (malformed JSON, non-array, wrong-typed fields, non-zero exit) without throwing, mirroring `RunEventParser` tolerance.
