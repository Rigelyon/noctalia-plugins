# Ticktalia Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and locally verify `rigelyon/ticktalia`, a Noctalia v5 Luau plugin for TickTick Open API v1 task reminders, desktop notifications with quick-complete actions, bar counter widget, and grouped task list panel.

**Architecture:** Pure date/timezone/trigger parsing (`parser.luau`) and reminder scheduling/deduplication (`scheduler.luau`) live in LuaJIT-compatible Luau modules so they execute directly in unit tests. `service.luau` handles TickTick Open API v1 HTTP calls, 5-second local schedule ticks, persistent deduplication under `noctalia.pluginDataDir()`, and `noctalia.notify` action callbacks, publishing snapshots to `noctalia.state` for `widget.luau` and `panel.luau`.

**Tech Stack:** Noctalia v5.6.0 (`plugin_api = 56`, Luau), TickTick Open API v1 (`https://api.ticktick.com/open/v1`), LuaJIT 2.1 + Python `unittest` for automated testing, Pillow for `thumbnail.webp`.

## Global Constraints

- Plugin ID: `rigelyon/ticktalia` in directory `ticktalia/`
- `plugin_api = 56` (supports `NotifyOptions` action buttons in `noctalia v5.6.0`)
- Manifest `[[setting]]` numeric fields use `type = "int"` (required by `.github/workflows/validate-plugins.py`)
- Required files: `plugin.toml`, `translations/en.json`, `translations/id.json`, `README.md`, `thumbnail.webp` (960x540)
- UI uses Noctalia semantic palette roles (`primary`, `surface`, `surface_container`, `on_surface`, `on_surface_variant`, `outline`, `error`, `tertiary`) and valid Tabler `ui.glyph` icons (no emojis)

---

### Task 1: Pure Date, Timezone & `TRIGGER:...` Parser (`ticktalia/parser.luau`)

**Files:**
- Create: `ticktalia/parser.luau`
- Test: `tests/test_ticktalia_parser.py`

**Interfaces:**
- Produces:
  - `parser.parseIso8601(dateStr, fallbackOffsetSec) -> number?` (UTC Unix seconds)
  - `parser.parseTriggerOffset(triggerStr) -> number?` (signed offset seconds)
  - `parser.normalizeTask(rawTask, projectMeta) -> NormalizedTask`
  - `parser.computeTaskTriggers(task, localOffsetFn) -> { { triggerTs: number, triggerKey: string } }`
  - `parser.localUtcOffsetSeconds(unixSec) -> number`

- [ ] **Step 1: Write failing tests in `tests/test_ticktalia_parser.py`**
  Tests covering `parseIso8601` (`Z`, `+0700`, `-05:00`, `.000+0000`, date-only with fallback offset), `parseTriggerOffset` (`TRIGGER:PT0S`, `TRIGGER:-PT15M`, `TRIGGER:P0DT9H0M0S`, `TRIGGER:-P1W`, `TRIGGER;RELATED=START:-PT10M`, invalid), and `computeTaskTriggers` (`reminders` vs empty reminders on timed vs `isAllDay`/`allDay`).
- [ ] **Step 2: Run `python3 -m unittest tests/test_ticktalia_parser.py` and confirm failure**
- [ ] **Step 3: Implement `ticktalia/parser.luau` (LuaJIT + Luau compatible)**
- [ ] **Step 4: Run `python3 -m unittest tests/test_ticktalia_parser.py` and confirm PASS**
- [ ] **Step 5: Commit `ticktalia/parser.luau` and `tests/test_ticktalia_parser.py`**

---

### Task 2: Pure Reminder Scheduler & Deduplication (`ticktalia/scheduler.luau`)

**Files:**
- Create: `ticktalia/scheduler.luau`
- Test: `tests/test_ticktalia_scheduler.py`

**Interfaces:**
- Consumes: `ticktalia/parser.luau`
- Produces:
  - `scheduler.classifyTask(task, nowSec, todayYmd, localYmdFn) -> "overdue" | "today" | "upcoming" | "nodate"`
  - `scheduler.sortTasks(tasks) -> { NormalizedTask }`
  - `scheduler.pruneNotified(notifiedMap, nowSec, maxAgeSec) -> (table, boolean)`
  - `scheduler.evaluateReminders(tasks, nowSec, notifiedMap, options) -> { toNotify = {...}, suppressedCount = number, overflowCount = number, dirty = boolean }`

- [ ] **Step 1: Write failing tests in `tests/test_ticktalia_scheduler.py`**
  Tests covering `classifyTask` (`isAllDay` vs timed), deduplication (`<taskId>:<triggerTs>` never fires twice), `notifyOverdueOnStartup = false` vs `true`, wake-from-sleep catch-up, burst cap at 5 + overflow count, and 7-day pruning.
- [ ] **Step 2: Run `python3 -m unittest tests/test_ticktalia_scheduler.py` and confirm failure**
- [ ] **Step 3: Implement `ticktalia/scheduler.luau`**
- [ ] **Step 4: Run `python3 -m unittest tests/test_ticktalia_scheduler.py` and confirm PASS**
- [ ] **Step 5: Commit `ticktalia/scheduler.luau` and `tests/test_ticktalia_scheduler.py`**

---

### Task 3: Manifest, Translations, README, and Thumbnail

**Files:**
- Create: `ticktalia/plugin.toml`
- Create: `ticktalia/translations/en.json`
- Create: `ticktalia/translations/id.json`
- Create: `ticktalia/README.md`
- Create: `ticktalia/thumbnail.webp`
- Test: `tests/test_ticktalia_manifest.py`

- [ ] **Step 1: Write failing manifest & translation tests in `tests/test_ticktalia_manifest.py`**
- [ ] **Step 2: Run test and confirm failure**
- [ ] **Step 3: Create `plugin.toml`, `translations/en.json`, `translations/id.json`, `README.md`, and generate 960x540 `thumbnail.webp`**
- [ ] **Step 4: Run `tests/test_ticktalia_manifest.py` and verify `validate-plugins.py` reports zero errors on `ticktalia`**
- [ ] **Step 5: Commit manifest, translations, README, thumbnail, and test**

---

### Task 4: Headless TickTick Background Service (`ticktalia/service.luau`)

**Files:**
- Create: `ticktalia/service.luau`
- Test: `tests/test_ticktalia_service.py`

**Interfaces:**
- Consumes: `parser.luau`, `scheduler.luau`, `noctalia.http`, `noctalia.getConfig`, `noctalia.state`, `noctalia.pluginDataDir`, `noctalia.notify`, `noctalia.notifyError`
- Produces:
  - `ticktalia.state` shared state snapshots
  - Global callbacks: `update()`, `onConfigChanged()`, `onEnable()`, `onIpc(event, payload)`, `onNotifyAction(id, context)`

- [ ] **Step 1: Write failing structural & behavior tests in `tests/test_ticktalia_service.py`**
- [ ] **Step 2: Run test and confirm failure**
- [ ] **Step 3: Implement `ticktalia/service.luau`**
  - Config loading + `onConfigChanged()` token change detection & `authErrorNotified` reset
  - TickTick Open API v1 sync (`GET /open/v1/project`, `GET /open/v1/project/{id}/data`, explicit Inbox handling with `inbox_project_id` or `/open/v1/project/inbox/data` graceful fallback)
  - `401` single-shot `noctalia.notifyError`, `429` / `5xx` / network error exponential backoff (`30s..300s`)
  - `5000ms` local update interval for reminder checks & due-sync scheduling
  - Persistent `notified.json` in `noctalia.pluginDataDir()`
  - `noctalia.notify` with `"complete"` action button + `onNotifyAction` calling `POST /open/v1/project/{projectId}/task/{taskId}/complete`
- [ ] **Step 4: Run `tests/test_ticktalia_service.py` and confirm PASS**
- [ ] **Step 5: Commit `ticktalia/service.luau` and `tests/test_ticktalia_service.py`**

---

### Task 5: Bar Widget & Polished Panel UI (`ticktalia/widget.luau`, `ticktalia/panel.luau`)

**Files:**
- Create: `ticktalia/widget.luau`
- Create: `ticktalia/panel.luau`
- Test: `tests/test_ticktalia_ui.py`

**Interfaces:**
- Consumes: `ticktalia.state`, sends commands on `ticktalia.command`

- [ ] **Step 1: Write failing UI verification tests in `tests/test_ticktalia_ui.py`**
- [ ] **Step 2: Run test and confirm failure**
- [ ] **Step 3: Implement `ticktalia/widget.luau` and `ticktalia/panel.luau`**
  - `widget.luau`: vertical/horizontal-aware `barWidget.render`, Overdue+Today badge count, semantic color roles (`error`/`primary`/`on_surface_variant`), structured tooltip rows, left-click toggle panel, right-click force sync.
  - `panel.luau`: polished flat card hierarchy using Noctalia theme tokens, header with brand badge + live sync status + refresh/settings buttons, interactive 3-card KPI filter strip (`Overdue` / `Today` / `Upcoming`), status/onboarding/401/backoff banner with CTA, grouped task cards with left priority/urgency stripe, project pill, due timestamp, reminder bell, and per-task "Complete" button.
- [ ] **Step 4: Run `tests/test_ticktalia_ui.py` and confirm PASS**
- [ ] **Step 5: Commit `ticktalia/widget.luau`, `ticktalia/panel.luau`, and `tests/test_ticktalia_ui.py`**

---

### Task 6: Local Noctalia Integration & Verification

**Files:**
- Verify: all `tests/test_ticktalia_*.py`
- Runtime verify: `noctalia msg plugins`, `noctalia msg panel-toggle`, `~/.cache/noctalia/noctalia.log`

- [ ] **Step 1: Run full Ticktalia test suite (`python3 -m unittest discover -s tests -p 'test_ticktalia_*.py' -v`)**
- [ ] **Step 2: Verify `validate-plugins.py` has zero errors for `ticktalia/`**
- [ ] **Step 3: Register/reload plugin in Noctalia (`noctalia msg plugins source list`, `noctalia msg plugins enable rigelyon/ticktalia`, `noctalia msg panel-toggle rigelyon/ticktalia:panel`)**
- [ ] **Step 4: Inspect `~/.cache/noctalia/noctalia.log` for any runtime, glyph, or UI tree warnings/errors and fix if any occur**
- [ ] **Step 5: Verify IPC commands (`sync`, `status`) and clean reload behavior**
