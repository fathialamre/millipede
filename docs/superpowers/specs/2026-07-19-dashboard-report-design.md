# Design: Session Recorder + Report Dashboard for millipede

- **Date:** 2026-07-19
- **Status:** Approved (design), pending implementation plan
- **Scope:** Record every agent test session to disk, and serve a local web
  dashboard that replays each session as a step-by-step report (Master–Detail
  layout). This is v1 of the roadmap's **Human dashboard** + **Record-then-freeze**
  items — the *recording* + *report* slice only.

## 1. Motivation

Today a millipede run is ephemeral. The agent boots the app, taps around, checks
logs/network, and reports a verdict in chat — but nothing is captured. A
developer who wants to see *what the agent actually did* (which element it
tapped, what the screen looked like, which HTTP call failed) has no artifact to
open. Logs and network live in in-app ring buffers (500 / 200 entries,
[architecture.md](../architecture.md)) and vanish on stop.

This design adds a **Session Recorder** (captures each tool call + screenshots to
`.millipede/sessions/`) and a **Dashboard server** (`millipede dashboard`) that
renders those sessions as an interactive report — a Playwright-trace-viewer-style
Master–Detail page. The developer gets a visual, shareable record of every run.

## 2. Goals / Non-goals

**Goals**
- Record every tool call of a session as an ordered event log on disk, crash-safe.
- Capture a screenshot after each mutating gesture.
- A local HTTP command, `millipede dashboard`, that lists sessions and renders a
  per-session report.
- Report layout: **Master–Detail** — step list (left) + detail pane (right:
  screenshot with element overlay, plus Network / Logs / Route / Args tabs).
- Optional agent-recorded verdict (pass/fail) via a new `note_result` tool.
- No build toolchain: the dashboard is hand-authored HTML/CSS/vanilla-JS embedded
  in the CLI binary. No npm, no bundler.
- The core report works with the **current** probe — no re-`init` required.

**Non-goals (deferred to later slices)**
- **Live dashboard** (real-time streaming mirror). Deferred — needs WebSocket/push.
- **Review + annotate + freeze-to-test** (plannotator-style). Deferred — this
  slice only *reads* recorded sessions.
- Editing / deleting sessions from the UI.
- Auth, multi-user, remote hosting. Dashboard binds to loopback only.
- Request/response bodies (network stays metadata-only, as today).

## 3. Decisions (resolved during brainstorming)

1. **v1 slice = Recorder + Report** only. Live and Annotate/Freeze are later
   iterations on the same recorded-session foundation.
2. **Recording lives at the CLI layer.** Every tool call already funnels through
   `buildTools` / `passthrough` in [tools.dart](../../../packages/millipede_cli/lib/src/tools.dart);
   a `SessionRecorder` decorates that list. The probe is not required to change
   for the core (see §7 for the one optional overlay enhancement).
3. **Delivery = local HTTP server** (`millipede dashboard`), not a static HTML
   export. Chosen for a session index + a foundation the future Live view reuses.
4. **No-build stack**: embedded HTML/CSS/vanilla-JS constants. Consistent with the
   self-contained `millipede` binary (`tool/install.sh`) and the project's
   "Dart-only, no external ports beyond loopback" ethos.
5. **Report layout = Master–Detail** (step list + detail pane). Validated against
   Vertical-Story and Filmstrip alternatives during visual brainstorming.
6. **Screenshot after each mutating tool** (`tap`, `type`, `scroll`, `long_press`,
   `double_tap`, `swipe`, `drag`, `pinch`), best-effort — a failed screenshot
   never fails the underlying action.
7. **Verdict** comes from an optional `note_result` tool the agent may call;
   if never called, the report shows the raw evidence with a "no verdict" state.
8. **Overlay** highlights the **acted element only** by default, with a toggle to
   draw all `m<N>` boxes. (Precise multi-element alignment is the overlay
   enhancement in §7.)
9. **Keep a raw `Args / Result` tab** per step — useful for debugging.
10. **Recording is default-on**; `MILLIPEDE_RECORD=0` disables it.

## 4. Architecture

Three components; disk is the source of truth between them.

```
  agent (Claude via MCP)                         developer's browser
        │                                                 ▲
        │ tool calls (stdio JSON-RPC)                     │ http://localhost:4700
        ▼                                                 │
  ┌── millipede serve ─────────────┐          ┌── millipede dashboard ──────┐
  │ SessionRecorder wraps buildTools│  writes  │ HttpServer (loopback)        │
  │  · append event per tool call   │─────────▶│  GET /            index      │
  │  · screenshot after gestures    │  .millipede/  GET /s/<id>     report     │
  │  · note_result → verdict        │  sessions/ │  GET /api/...    JSON        │
  └─────────────────────────────────┘   reads  │  GET /shots/...  PNGs         │
                                                └──────────────────────────────┘
```

**Data flow:** `boot` → recorder starts a session dir → each tool call appends an
event (+ screenshot for gestures) → `stop`/`note_result` finalize `meta.json` →
later, `millipede dashboard` serves the index and reports from that directory.

### Files touched

New (CLI):
- `packages/millipede_cli/lib/src/session_recorder.dart` — recorder + tool wrapper.
- `packages/millipede_cli/lib/src/dashboard/server.dart` — HTTP routing.
- `packages/millipede_cli/lib/src/dashboard/assets.dart` — embedded HTML/CSS/JS.
- Tests: `test/session_recorder_test.dart`, `test/dashboard_server_test.dart`.

Modified (CLI):
- `lib/src/cli.dart` — add `dashboard` to `MilliCommand`, parse it, help text.
- `bin/millipede_cli.dart` — dispatch `dashboard`; build recorder in `_serve`;
  wrap the tool list.
- `lib/src/mcp_server.dart` — add a `payload` accessor to `McpToolResult` so the
  recorder can serialize a result without re-encoding.
- `README.md` (commands table, tick roadmap), `CHANGELOG.md`, `.gitignore`
  (`.millipede/`).

Optional (probe, overlay enhancement — see §7):
- `lib/src/tree_reader.dart` + `dispatcher.dart` — add `screen{w,h}` to snapshot;
  bump `probeVersion` to `0.5.0`.

## 5. Component 1 — Session Recorder

### On-disk layout

```
<project>/.millipede/sessions/<sessionId>/
  meta.json          # session metadata + verdict (rewritten at boot/stop/verdict)
  events.jsonl       # one JSON event per line, append-only
  shots/<seq>.png    # screenshot for the step that produced it
```

- `sessionId` = local start time `yyyyMMdd-HHmmss`; if the directory already
  exists, append `-2`, `-3`, … (single-user local, no UUID needed).
- **Events are append-only JSONL** (crash-safe: an app crash mid-session leaves a
  readable prefix; also friendly to the future Live view, which can tail the file).
- `meta.json` is small and rewritten atomically (temp file + rename).

`meta.json`:
```json
{
  "id": "20260719-143207",
  "schemaVersion": 1,
  "app": "demo_app",
  "appPath": "/Users/…/demo_app",
  "device": "iPhone 15 Simulator",
  "startedAt": "2026-07-19T14:32:07.123Z",
  "endedAt": "2026-07-19T14:32:09.512Z",
  "gitCommit": "a3f19c2",
  "verdict": { "status": "failed", "summary": "401 on POST /auth/login", "at": "2026-07-19T14:32:09.400Z" }
}
```

`events.jsonl` (one per line):
```json
{"seq":4,"ts":"…","tool":"tap","args":{"id":"m3"},"ok":true,"elapsedMs":42,"shot":"shots/000004.png","result":{…},"error":null}
```

- `result` stores the tool's JSON payload verbatim. For image results
  (`screenshot`) store `{"image":true}` (the PNG is on disk, not inlined).
- `shot` is null for non-mutating tools.
- `error` carries the message when `ok` is false.

### Recorder hook

`SessionRecorder.wrap(List<McpTool> tools)` returns a new list where each tool's
`handler` is decorated:

```
1. tStart = now
2. result = await originalHandler(args)          // unchanged behaviour
3. append event {seq, ts, tool, args, payload(result), ok, elapsedMs, error}
4. if tool is a gesture (tap/type/scroll/long_press/double_tap/swipe/drag/pinch) and ok:
     png = await bridge.callExt('screenshot')     // best-effort, try/catch
     if png: write shots/<seq>.png, set event.shot
5. return result                                  // agent sees no difference
```

Special cases handled by the wrapper (not the generic path):
- `boot` → `recorder.start(meta)` (create dir, write `meta.json`, capture
  `gitCommit` via `git rev-parse --short HEAD`, best-effort).
- `stop` → `recorder.finish()` (set `endedAt`, rewrite `meta.json`).
- The recorder reads `MilliSession.deviceId` / `projectPath` for metadata.

The recorder is constructed in `bin/millipede_cli.dart#_serve` and wraps the tool
list before it is handed to `McpServer`. When `MILLIPEDE_RECORD=0`, `wrap` returns
the original list unchanged (plus `note_result`, which becomes a no-op).

### `note_result` tool

New MCP tool injected by `SessionRecorder.wrap` (it needs the recorder ref):

```
note_result(status: "passed"|"failed"|"inconclusive", summary: string)
  → writes meta.verdict, returns {recorded: true}
```

Description nudges the agent to call it once at the end of a scenario. Optional —
absence yields a "no verdict recorded" state in the report.

## 6. Component 2 — Dashboard server

New command: `millipede dashboard [--project <path>] [--port <n>] [--no-open]`.

- `MilliCommand.dashboard` added to [cli.dart](../../../packages/millipede_cli/lib/src/cli.dart);
  `parseArgs` maps the word `dashboard`; help text updated.
- `bin` dispatches to `runDashboard(rest)`.
- Binds `HttpServer` to loopback (`127.0.0.1`), default port **4700**
  (override `--port`). Sessions dir = `<project>/.millipede/sessions`.
- On start: print the URL and `open` (macOS) / `xdg-open` (Linux) it unless
  `--no-open`.

### Routes

| Method + path | Response |
|---|---|
| `GET /` | index HTML shell (embedded asset) |
| `GET /s/<id>` | report HTML shell (embedded asset; JS fetches the API) |
| `GET /api/sessions` | `[{id, app, device, startedAt, steps, verdict}]`, newest first |
| `GET /api/sessions/<id>` | `{meta, events}` (parsed `meta.json` + all JSONL lines) |
| `GET /shots/<id>/<seq>.png` | the PNG file (path-sanitised; 404 if missing) |
| `GET /app.css`, `/app.js` | embedded static assets |

The server is read-only and total: any unknown path → 404; a malformed session
directory is skipped in the index rather than crashing the listing. Path
parameters are sanitised (reject `..`, restrict to the sessions dir).

### No-build asset strategy

`dashboard/assets.dart` holds the HTML/CSS/JS as Dart raw-string constants
(`const indexHtml = r'''…''';`). The compiled binary has no runtime file
dependency — required because `tool/install.sh` produces a self-contained
executable. Assets are hand-authored (one CSS file, one JS file); no framework.

## 7. Component 3 — Report page (Master–Detail)

Single page, three regions (validated in visual brainstorming):

**Header** — instruction/verdict summary line: `app · device · time · N steps ·
duration · commit`, and a verdict badge (green `PASSED` / red `FAILED` / grey
`— no verdict`).

**Left — step list** — one row per event: `seq · tool (mono) · target/detail`,
color-cued (e.g. failed `wait_for_route` amber, error red). Click selects a step;
selected row is accent-highlighted. Keyboard ↑/↓ moves selection.

**Right — detail pane** for the selected step:
- Caption: `Step N · <tool> · <target> · <elapsedMs> ms`.
- **Screenshot** (`shots/<seq>.png`) fit to the pane, with an **element overlay**:
  the acted element (from `args.id`) drawn as an accent box; a toggle draws all
  `m<N>` boxes from the nearest preceding `snapshot` event.
- **Tabs**: `Network` · `Logs` · `Route` · `Args / Result`.
  - Network/Logs/Route are populated from the nearest following verification
    event (`get_network` / `get_logs` / `wait_for_route`) or, if the agent didn't
    call them, from this step's own result. Status codes color-cued.
  - `Args / Result` shows the raw recorded JSON for the step.

The renderer walks events once to build "current elements" (updated on each
`snapshot`) so any step can resolve `args.id` → rect for the overlay.

### Overlay coordinate handling

`snapshot` rects are **logical** pixels; the PNG is **physical** pixels. The
renderer scales rects by `k = renderedPngWidth / screen.w`.

- `screen.w/.h` (logical) is the one **optional probe enhancement**: add a
  `screen:{w,h}` field to the snapshot response (`view.physicalSize /
  devicePixelRatio`, ~3 lines), bumping `probeVersion` to `0.5.0`.
- **Graceful degradation:** if `screen` is absent (older probe), the overlay
  hides the `m<N>` boxes and shows only the acted-element name in the caption —
  so the report is fully functional against today's probe; the boxes light up
  once the probe is updated.

## 8. Error handling & edge cases

- **No sessions dir / empty:** index shows an empty state with a hint to run a
  session first. Server still starts.
- **Screenshot failure mid-record:** caught; event recorded with `shot: null`.
  Never propagates to the agent.
- **Recording disabled** (`MILLIPEDE_RECORD=0`): no dir created; dashboard shows
  empty state; `note_result` is a no-op.
- **Corrupt `events.jsonl` line:** parser skips unreadable lines, renders the rest.
- **Port in use:** `runDashboard` reports the bind error and exits non-zero.
- **Disk growth:** screenshots accumulate. v1 keeps everything; a `--keep-last N`
  prune flag is noted as a future add (not in v1).

## 9. Testing

- **`session_recorder_test.dart`** (unit, fakes like `fixtures/fake_flutter`):
  - wrapping preserves handler results; events appended in order to JSONL.
  - mutating tool records a `shot` path + writes the PNG; non-mutating does not.
  - screenshot failure → event still recorded, `ok` unaffected.
  - `boot`/`stop` write and finalize `meta.json`; `note_result` sets verdict.
  - `MILLIPEDE_RECORD=0` → no files written, passthrough unchanged.
- **`dashboard_server_test.dart`** (unit, `HttpServer` on port 0, temp sessions
  dir): `/api/sessions` lists newest-first; `/api/sessions/<id>` returns
  meta+events; `/shots/...` serves bytes; `..` traversal rejected; unknown → 404;
  malformed session dir skipped in the index.
- **`cli_test.dart`**: `parseArgs(['dashboard', …])` → `MilliCommand.dashboard`.
- **`tools_test.dart`**: `note_result` schema + handler shape.
- **Manual e2e:** boot `examples/demo_app`, run the wrong-password login scenario,
  `stop`, `millipede dashboard`, eyeball the report (steps, overlay, network 401).

## 10. Rollout

Single implementation plan, buildable in dependency order:
1. `SessionRecorder` + `note_result` + `McpToolResult.payload` + wire into `_serve`
   (recording works; verify by inspecting `.millipede/sessions/`).
2. `millipede dashboard` command + server + JSON API (index + raw JSON viewable).
3. Report page assets (Master–Detail HTML/CSS/JS) incl. overlay + tabs.
4. Optional probe `screen{w,h}` enhancement + `probeVersion` bump for exact overlay.
5. Docs: README commands table, tick the roadmap item, CHANGELOG, `.gitignore`.

## 11. Future slices (out of scope here)

- **Live dashboard** — reuse the server; tail `events.jsonl` over WebSocket/SSE
  for a real-time mirror.
- **Review + annotate + freeze** — comment on steps, curate, and export the
  approved steps to a replayable test, converting ephemeral `m<N>` ids to stable
  label/text selectors (plannotator-style).
- **Run-to-run diff**, coverage view, `--keep-last N` pruning, redaction of
  secrets before sharing.
