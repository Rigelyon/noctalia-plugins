# Ticktalia (`rigelyon/ticktalia`) Design Specification

**Date:** 2026-11-28  
**Target Platform:** Noctalia v5 (`noctalia v5.6.0`, `plugin_api = 56`, Luau)  
**External API:** TickTick Open API v1 (`https://api.ticktick.com/open/v1`)

---

## 1. Overview & Goals

**Ticktalia** is a Noctalia v5 plugin that integrates with the TickTick Open API v1 to deliver reliable Linux desktop reminders for TickTick tasks, alongside a status bar counter widget and a grouped task-list popup panel.

### Core Capabilities (v1)
- Headless background `[[service]]` that polls TickTick Open API v1 on a configurable interval and evaluates local reminder schedules every 5 seconds.
- Exact parsing of TickTick ISO-8601 timestamps, timezones, `isAllDay` / `allDay` flags, and iCalendar `TRIGGER:...` reminder offsets.
- Persistent deduplication (`<taskId>:<triggerTimestamp>`) stored in `noctalia.pluginDataDir()` so reminders never repeat across ticks, reloads, or restarts.
- Interactive desktop toast notifications (`noctalia.notify` with `plugin_api = 56` action buttons) offering a **"Selesai" / "Done"** button that completes the task via `POST /open/v1/project/{projectId}/task/{taskId}/complete`, and body-click to open the panel.
- Bar `[[widget]]` showing combined Overdue + Today active task counts (with warning color on overdue) and `[[panel]]` displaying tasks grouped into **Overdue**, **Today**, and **Upcoming** with manual refresh and per-task completion.

---

## 2. Manifest & Repository Structure

Directory: `ticktalia/` (matching the `rigelyon/ticktalia` plugin ID).

```text
ticktalia/
  plugin.toml
  service.luau
  widget.luau
  panel.luau
  parser.luau
  scheduler.luau
  README.md
  thumbnail.webp          # 960x540 WebP for catalog/validator compliance
  translations/
    en.json
    id.json
```

### `plugin.toml` Metadata
- `id = "rigelyon/ticktalia"`
- `name = "Ticktalia"`
- `version = "1.0.0"`
- `plugin_api = 56` (verified against `noctalia v5.6.0` and required for `NotifyOptions` action buttons)
- `author = "rigelyon"`
- `license = "MIT"`
- `dependencies = []`
- `tags = ["productivity", "utility", "bar", "panel", "service"]`
- `icon = "checkbox"`
- `description` (≤ 120 chars): `"TickTick task reminders, desktop notifications with quick-complete actions, bar counter, and task list panel."`

### Settings Schema (`[[setting]]`)
| Key | Type | Default | Constraints / Visibility | Description |
|---|---|---|---|---|
| `api_token` | `string` | `""` | — | TickTick Personal API Token (`Bearer <token>`) |
| `poll_interval_seconds` | `int` | `300` | `min = 30`, `max = 3600`, `step = 30` | HTTP sync interval in seconds |
| `include_inbox` | `bool` | `true` | — | Fetch tasks from Inbox in addition to listed projects |
| `inbox_project_id` | `string` | `""` | `visible_when = { key = "include_inbox", values = ["true"] }` | Optional fallback Inbox project ID if `/open/v1/project/inbox/data` differs |
| `notify_overdue_on_startup` | `bool` | `false` | — | Whether overdue triggers notify when the service first starts |

### Entries
- `[[service]]`: `id = "service"`, `entry = "service.luau"`
- `[[widget]]`: `id = "widget"`, `entry = "widget.luau"`
- `[[panel]]`: `id = "panel"`, `entry = "panel.luau"`, `placement = "attached"`, `position = "auto"`, `open_near_click = true`, `width = 400`, `height = 520`, `dismiss_on_outside_click = true`

---

## 3. Architecture & Inter-Entry Communication

### Module Boundaries
- **`parser.luau` (pure logic, LuaJIT + Luau compatible):**
  - `parseIso8601(dateStr, fallbackOffsetSec)`: parses TickTick ISO-8601 timestamps (`YYYY-MM-DDTHH:MM:SS[.sss](Z|[+-]HH:?MM)?` or `YYYY-MM-DD`) into integer UTC Unix seconds using Howard Hinnant's civil-date algorithm (avoiding `os.time(table)` local DST ambiguity).
  - `parseTriggerOffset(triggerStr)`: parses iCalendar `TRIGGER:...` durations (e.g. `TRIGGER:PT0S`, `TRIGGER:-PT15M`, `TRIGGER:P0DT9H0M0S`, `TRIGGER:P1D`, `TRIGGER:-P1W`, `TRIGGER;RELATED=START:-PT10M`) into signed offset seconds.
  - `normalizeTask(rawTask, projectMeta)`: extracts `id`, `projectId`, `title`, `content`, `desc`, `startDate`, `dueDate`, `isAllDay` / `allDay`, `timeZone`, `reminders`, `priority`, `status`.
  - `computeTaskTriggers(task, localOffsetFn)`: resolves reminder trigger timestamps.
- **`scheduler.luau` (pure logic, LuaJIT + Luau compatible):**
  - `classifyTask(task, nowSec, todayYmd, localYmdFn)`: classifies active tasks into `"overdue"`, `"today"`, `"upcoming"`, or `"nodate"`.
  - `evaluateReminders(tasks, nowSec, state, options)`: checks triggers against the deduplication map, enforces startup vs running catch-up rules, caps burst notifications at 5 individual toasts + 1 summary toast, and prunes keys older than 7 days.
- **`service.luau` (Noctalia service runtime):**
  - Owns HTTP sync (`noctalia.http`), local 5-second timer (`noctalia.setUpdateInterval(5000)`), persistent deduplication (`noctalia.pluginDataDir()`), `noctalia.notify` + global `onNotifyAction(id, context)`, `onConfigChanged()`, and `onIpc(event, payload)`.
  - Publishes snapshot to `noctalia.state` (`ticktalia.state`) and consumes commands from `noctalia.state` (`ticktalia.command`) for cross-entry requests (sync now, complete task).
- **`widget.luau` & `panel.luau`:**
  - Watch `ticktalia.state` via `noctalia.state.watch`.
  - `widget.luau`: renders bar icon + `overdueCount + todayCount` (always visible, warning color role `"error"` when `overdueCount > 0`), left-click toggles `rigelyon/ticktalia:panel`, right-click triggers immediate sync.
  - `panel.luau`: renders header (last sync status + Refresh button), status/error banner when unconfigured / `401` / backoff, and scrollable sections for **Overdue**, **Today**, and **Upcoming** tasks with a per-task **"Complete" / "Selesai"** button.

### State & Command Channels
- **`ticktalia.state`**:
  - `status`: `"unconfigured" | "syncing" | "ready" | "auth_error" | "backoff"`
  - `lastSyncAt`: Unix seconds (`number?`)
  - `errorMessage`: human-readable message (`string?`)
  - `inboxWarning`: non-fatal Inbox warning (`string?`)
  - `counts`: `{ overdue: number, today: number, upcoming: number, total: number }`
  - `tasks`: sorted array of normalized task summaries `{ id, projectId, projectName, projectColor, title, note, dueTs, dueDay, dueDisplay, isAllDay, priority, bucket }`
- **`ticktalia.command`**:
  - `{ action = "sync", seq = number }`
  - `{ action = "complete", projectId = string, taskId = string, seq = number }`

---

## 4. TickTick Open API v1 Sync & Error Handling

Base URL: `https://api.ticktick.com/open/v1`  
Auth header: `Authorization: Bearer <api_token>`

### Sync Pipeline
1. Guard with `syncInFlight` and `configGeneration` (incremented in `onConfigChanged()` so responses from a superseded token/config are discarded).
2. If `api_token` is empty: set `status = "unconfigured"`, clear task list, skip HTTP.
3. `GET /open/v1/project`: collect open projects (`closed ~= true`) and map `projectId -> { name, color }`.
4. Fetch `GET /open/v1/project/{projectId}/data` for every open project.
5. If `include_inbox == true`:
   - If `inbox_project_id` is non-empty and not already fetched: fetch `GET /open/v1/project/{inbox_project_id}/data`.
   - Else: fetch `GET /open/v1/project/inbox/data`.
   - If the Inbox call fails with a non-`401`/non-`429` error (e.g., `404` on accounts where `/project/inbox/data` is unavailable), record `inboxWarning` without failing the rest of the sync.
6. Aggregate active tasks (`status == 0 or status == nil`), deduplicate by `task.id`, sort by bucket/due time/priority, publish `ticktalia.state`, and run reminder evaluation immediately.

### Error & Backoff Policy
- **`401 Unauthorized`:**
  - Set `status = "auth_error"`.
  - Fire `noctalia.notifyError` **once** (`authErrorNotified = true`).
  - Reset `authErrorNotified = false` only when `api_token` changes in `onConfigChanged()` or when a subsequent request returns `200`.
- **`429 Too Many Requests`, `5xx`, or transport failure (`ok == false`):**
  - Exponential backoff: `30s -> 60s -> 120s -> 240s -> 300s` (capped at `max(300, poll_interval_seconds)`).
  - Set `status = "backoff"` and expose retry timestamp in `errorMessage`.
  - Reset backoff counter to `0` on the next successful sync.
- **Task Completion (`POST /open/v1/project/{projectId}/task/{taskId}/complete`):**
  - Uses `task.projectId` (fallback `"inbox"`).
  - On `200`/`204`: immediately remove the task from local active list, recompute counts, and republish `ticktalia.state`.
  - On `401`: trigger single auth error handling. On other failures: show `noctalia.notifyError` with details.

---

## 5. Reminder Trigger Calculation, Deduplication & Notifications

### Trigger Rules
1. Anchor timestamp is `dueDate` (falling back to `startDate` when `dueDate` is absent). Tasks with neither date have no scheduled triggers.
2. If `reminders` is a non-empty array of strings:
   - Parse each `TRIGGER:...` offset and compute `triggerTs = anchorTs + offsetSec`.
3. If `reminders` is missing or empty:
   - Timed tasks (`isAllDay == false`): default single trigger at `anchorTs` (`offsetSec = 0`).
   - All-day tasks (`isAllDay == true`): no notification triggers (visible in bar/panel only).

### Bucket Classification (Bar & Panel)
Using local calendar date `YYYY-MM-DD`:
- **All-day tasks:** `dueDay < todayDay` → `overdue`; `dueDay == todayDay` → `today`; `dueDay > todayDay` → `upcoming`.
- **Timed tasks:** `anchorTs < nowSec` → `overdue`; else `dueDay == todayDay` → `today`; else → `upcoming`.
- **Bar count:** `overdueCount + todayCount`.

### Deduplication & Startup/Sleep Behavior
- Deduplication key: `<taskId>:<triggerTimestamp>`.
- Persisted as JSON (`notified.json`) in `noctalia.pluginDataDir()` whenever new keys are recorded; entries older than 7 days (`604800` seconds) are pruned automatically.
- **First evaluation after service start (`isFirstEval == true`):**
  - If `notify_overdue_on_startup == false`: all triggers with `triggerTs <= nowSec` are recorded as seen silently.
  - If `notify_overdue_on_startup == true`: unseen triggers with `triggerTs <= nowSec` fire up to 5 individual toasts plus 1 summary toast if more than 5 exist; all are marked seen.
- **Subsequent evaluations (`isFirstEval == false`, including wake-from-sleep catch-up):**
  - Any unseen trigger with `triggerTs <= nowSec` fires up to 5 individual toasts plus 1 summary toast if more than 5 were missed; all are marked seen.

### Notification Toast Format
- Title: task title (with overdue/priority indicator if relevant).
- Body: project name + formatted due time + truncated note preview (if present).
- Options (`plugin_api = 56`):
  - `actions = { { id = "complete", label = noctalia.tr("notify.action_complete") } }`
  - `onAction = "onNotifyAction"`
  - `context = "<projectId>\t<taskId>"`
- `onNotifyAction(actionId, context)`:
  - `"complete"`: parses `projectId` and `taskId` and invokes the completion endpoint.
  - `"default"` (toast body click): calls `noctalia.togglePanel("rigelyon/ticktalia:panel")`.

---

## 6. Verification Plan

1. **Automated Unit Tests (`tests/test_ticktalia_parser.py`, `tests/test_ticktalia_manifest.py`):**
   - Execute the actual `parser.luau` and `scheduler.luau` modules via `/usr/bin/luajit` from Python `unittest` (following the repo's test suite pattern):
     - ISO-8601 parsing (`Z`, `+0700`, `-05:00`, `.000+0000`, date-only fallback).
     - `allDay` vs timed tasks with and without `reminders`.
     - iCalendar `TRIGGER:...` parsing (`PT0S`, `-PT15M`, `P0DT9H0M0S`, `P1D`, `-P1W`, `RELATED=START`, malformed inputs).
     - Deduplication (`<taskId>:<triggerTimestamp>`), `notify_overdue_on_startup` `false` vs `true`, burst cap (5 + summary), and 7-day pruning.
   - Validate `plugin.toml`, `translations/en.json`, `translations/id.json`, `README.md`, and `thumbnail.webp` against repo rules and `.github/workflows/validate-plugins.py`.
2. **Local Noctalia CLI & Runtime Verification:**
   - Verify `noctalia msg plugins list` shows `rigelyon/ticktalia`.
   - Enable with `noctalia msg plugins enable rigelyon/ticktalia`.
   - Inspect `~/.cache/noctalia/noctalia.log` for zero Luau syntax/runtime/UI warnings, test panel toggle (`noctalia msg panel-toggle rigelyon/ticktalia:panel`), IPC sync/reload, and error handling (`unconfigured` / mock or config reload).
