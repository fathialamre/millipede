# Design: Gesture Suite for millipede

- **Date:** 2026-07-19
- **Status:** Approved (design), pending implementation plan
- **Scope:** Add five gesture families to the probe + CLI: `long_press`, `double_tap`, `swipe`, `drag`, `pinch`.

## 1. Motivation

The probe currently synthesizes only three gestures — `tap`, `type`, `scroll`
([gesture_driver.dart](../../../packages/millipede_probe/lib/src/gesture_driver.dart)).
Whole classes of common Flutter UI are therefore untestable by the agent:
context menus (`onLongPress`), swipe-to-delete (`Dismissible`), paged/carousel
UIs (`PageView`), reorderable lists (`ReorderableListView`), double-tap actions,
and zoomable content (`InteractiveViewer`, maps). This adds the missing
gestures using the existing pointer-synthesis pattern.

## 2. Goals / Non-goals

**Goals**
- Five new gestures, each a real `PointerEvent` sequence via
  `GestureBinding.instance.handlePointerEvent`.
- One dedicated MCP tool per gesture, consistent with `tap`/`type`/`scroll`.
- Semantic addressing (direction enum, destination element id) — no pixel math
  required of the agent.
- Full test coverage (probe unit tests + CLI tool tests) and demo-app widgets
  exercising each gesture end-to-end.

**Non-goals (out of scope, tracked separately)**
- Assertion / `wait_for_element` tool.
- Network request/response bodies.
- WebView / CustomPaint / PlatformView perception.
- Velocity-accurate flings (v1 crosses thresholds by distance, not velocity).

## 3. Decisions (resolved during brainstorming)

1. **Scope:** all five gestures in this iteration (incl. multi-touch `pinch`).
2. **API shape:** five dedicated MCP tools (not folded into `tap`/`scroll`, not
   a single `gesture` tool). Consistent with the existing one-tool-per-action
   style; focused schemas ease agent tool-selection.
3. **Addressing:** semantic. `swipe` takes a `direction` enum + `distance`;
   `drag` takes a destination `to_id`. No `dx`/`dy` vector params in v1.

## 4. Architecture

No new architecture. Each gesture follows the existing end-to-end path:

```
MCP tool (tools.dart)  ──callExt──▶  ext.millipede.<method>  ──▶  dispatcher _handlers  ──▶  GestureDriver.<method>()
```

Files touched:
- `packages/millipede_probe/lib/src/gesture_driver.dart` — five new methods +
  a shared `_pointerDrag` helper.
- `packages/millipede_probe/lib/src/dispatcher.dart` — five new `_handlers`
  entries; bump `probeVersion` to `0.4.0`.
- `packages/millipede_cli/lib/src/tools.dart` — five new `McpTool`s.
- Tests: `packages/millipede_probe/test/gesture_driver_test.dart`,
  `packages/millipede_cli/test/tools_test.dart`.
- `examples/demo_app` — widgets to exercise each gesture.

Existing helpers reused as-is: `registry.lookup(id)`, `_centerOf`,
`_ensureVisible`, the `_pointerId` counter (base 42000).

## 5. Gesture implementations

Timing constants from `package:flutter/gestures.dart`: `kLongPressTimeout`
(500ms), `kDoubleTapTimeout` (300ms), `kDoubleTapSlop` (100px).

Shared helper (extracted so `swipe`/`drag` don't duplicate the move loop;
`scroll` is left untouched to avoid regressions):

```dart
// Emits down at `from`, `steps` interpolated moves to `to`, then up.
// If holdMs > 0, waits after the down so long-press pickups trigger.
Future<void> _pointerDrag(Offset from, Offset to,
    {int steps = 8, int holdMs = 0});
```

### 5.1 `longPress(id, {int holdMs = 600})`
`lookup → ensureVisible → center`. Pointer down at center →
`await Future.delayed(Duration(milliseconds: holdMs))` (real wall-clock time
fires the `LongPressGestureRecognizer` timer armed on pointer-down) → pointer up.
Default 600ms exceeds `kLongPressTimeout` (500ms) with margin.
Returns `{longPressed: id, holdMs: holdMs}`.

### 5.2 `doubleTap(id)`
`lookup → ensureVisible → center`. down/up, `Future.delayed(100ms)`
(< `kDoubleTapTimeout`), down/up. New pointer id per touch; both taps at the
same point (within `kDoubleTapSlop`).
Returns `{doubleTapped: id}`.

### 5.3 `swipe(id, direction, {double distance = 200})`
`direction ∈ {up, down, left, right}` → unit vector
(`up = (0,-1)`, `down = (0,1)`, `left = (-1,0)`, `right = (1,0)`).
`from = center`, `to = from + unit * distance`. `_pointerDrag(from, to, steps: 6)`
(fewer/faster steps than `scroll` for a flick feel). Crosses `Dismissible`
(~40% extent) and `PageView` (~50% extent) thresholds by distance. Distinct from
`scroll`: any direction, works on non-scrollables. Invalid direction →
`MilliActionException('bad_direction', ...)`.
Returns `{swiped: id, direction: direction, distance: distance}`.

**Risk:** wide targets (full-width `PageView`) may need `distance > 200`; the
agent can pass a larger value. Velocity-based fling is a future enhancement.

### 5.4 `drag(id, toId, {int holdMs = 0})`
`from = center(id)`, `to = center(toId)` (`registry.lookup(toId)`; stale target →
`MilliStaleElementException(toId)`). `_pointerDrag(from, to, holdMs: holdMs)`.
For `ReorderableListView` (default mobile `ReorderableDelayedDragStartListener`,
~long-press to pick up) the agent passes `holdMs ≈ 600`; for immediate
`Draggable`/drag-handles, `holdMs = 0`. Dropping near `toId` reorders.
Returns `{dragged: id, to: toId, holdMs: holdMs}`.

### 5.5 `pinch(id, scale)`
Two simultaneous pointers. `center = center(id)`, `gap = 120`. Pointers start at
`center ∓ (gap/2, 0)`, end at `center ∓ (gap/2 * scale, 0)`. Sequence:
`down(p1); down(p2)` (two active pointers) → N interleaved moves (both pointers
per step, `endOfFrame` between) → `up(p1); up(p2)`. Span goes `gap → gap*scale`,
so the `ScaleGestureRecognizer` sees scale factor `≈ scale`. `scale > 1` zooms in,
`< 1` zooms out. `scale <= 0` → `MilliActionException('bad_scale', ...)`.
Both downs start near center so they hit the same scalable region.
Returns `{pinched: id, scale: scale}`.

## 6. MCP tool schemas

Tool names snake_case; probe ext methods camelCase (matching existing
`waitForRoute`). All params arrive at the probe as strings and are parsed in the
dispatcher (matching `scroll`'s `double.parse(p['dy'] ?? '300')`). The `tools.dart`
`passthrough` maps snake_case tool args to the camelCase probe params — exactly
as `wait_for_route` maps `from_route → fromRoute` today (so `to_id → toId`,
`hold_ms → holdMs`).

| Tool | Params | Required | ext method |
|---|---|---|---|
| `long_press` | `id`, `hold_ms` (default 600) | `id` | `longPress` |
| `double_tap` | `id` | `id` | `doubleTap` |
| `swipe` | `id`, `direction` (up\|down\|left\|right), `distance` (default 200) | `id`, `direction` | `swipe` |
| `drag` | `id`, `to_id`, `hold_ms` (default 0) | `id`, `to_id` | `drag` |
| `pinch` | `id`, `scale` | `id`, `scale` | `pinch` |

Tool count 11 → 16. Descriptions name the target widgets so the agent selects
correctly, e.g. `swipe`: "Swipe an element in a direction — for Dismissible
(swipe-to-delete), PageView, carousels."; `drag`: "Drag an element onto another
(to_id). For ReorderableListView pass hold_ms≈600."

Dispatcher `_handlers` additions:

```dart
'longPress': (p) async { await _outsideFrame();
    return _driver.longPress(_required(p, 'id'),
        holdMs: int.parse(p['holdMs'] ?? '600')); },
'doubleTap': (p) async { await _outsideFrame();
    return _driver.doubleTap(_required(p, 'id')); },
'swipe': (p) async { await _outsideFrame();
    return _driver.swipe(_required(p, 'id'), _required(p, 'direction'),
        distance: double.parse(p['distance'] ?? '200')); },
'drag': (p) async { await _outsideFrame();
    return _driver.drag(_required(p, 'id'), _required(p, 'toId'),
        holdMs: int.parse(p['holdMs'] ?? '0')); },
'pinch': (p) async { await _outsideFrame();
    return _driver.pinch(_required(p, 'id'), double.parse(_required(p, 'scale'))); },
```

## 7. Error handling

Reuse existing `MilliActionException(code, message)` and
`MilliStaleElementException`; the dispatcher already wraps them into
`{error: {code, message}}`. New codes: `bad_direction`, `bad_scale`; stale
`to_id` surfaces as `stale_element`. Empty required params surface as
`missing_param` via `_required` (existing).

## 8. Testing

**Probe unit tests** (`gesture_driver_test.dart`, mirroring existing patterns;
timing advanced via `tester.pump(Duration(...))`):
- `long_press` fires `onLongPress` / opens a context menu.
- `double_tap` fires `onDoubleTap`.
- `swipe` dismisses a `Dismissible` and advances a `PageView`.
- `drag` reorders a `ReorderableListView` (with `holdMs`).
- `pinch` changes `GestureDetector.onScaleUpdate` scale (in and out).
- Error cases: `bad_direction`, `bad_scale`, stale `to_id`.

**CLI tests** (`tools_test.dart`): each new tool's input schema + passthrough
method/args mapping.

**demo_app** (`examples/demo_app`): add a `Dismissible` list, a
`ReorderableListView`, an `InteractiveViewer` (pinch), a long-press-menu widget,
and a double-tap target, so the gestures validate end-to-end on the iOS
Simulator.

## 9. Versioning & docs

- Bump `millipede_probe` and `millipede_cli` `0.3.0 → 0.4.0`.
- Bump `probeVersion` in `dispatcher.dart` (`0.1.0`, currently stale) to `0.4.0`.
- `CHANGELOG.md`: `[0.4.0]` Added — five gestures.
- `README.md`: extend the tool list (11 → 16).

## 10. Out of scope / backlog (reminder)

- **Tier 1:** `wait_for_element`/assert tool; network bodies; WebView/
  CustomPaint/PlatformView perception.
- **Tier 2:** Android validation; native dialogs (permissions); app-state
  control (deep-link / hot-restart / clear-data); stable `ValueKey` selectors;
  hardware back / keyboard submit / scroll-until-visible.
- **Tier 3:** device controls (rotate/locale/permissions/clipboard); CI mode +
  scenario export; snapshot diff; Flutter web/desktop targets.
