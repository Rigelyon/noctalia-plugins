# Zapstash Design Specification

**Date:** 2026-12-01  
**Plugin ID:** `rigelyon/zapstash`  
**Directory:** `zapstash/`  
**Target Noctalia API:** `plugin_api = 28` (tested on `noctalia v5.6.0`)

## 1. Goal & Scope

Zapstash is a read-only Noctalia plugin that passively captures desktop notifications emitted by ZapFast (`org.freedesktop.Notifications.Notify`) via D-Bus monitoring, archives them locally per sender/group thread, and lets the user peek at incoming messages from a Noctalia bar widget and attached popover panel without opening ZapFast and without triggering WhatsApp read receipts.

### Non-Goals & Known Limitations
- Does **not** read ZapFast's encrypted `archive.db` directly.
- Does **not** send messages or open ZapFast (strictly read-only to eliminate accidental read receipts).
- Only captures messages that trigger a desktop notification while the Noctalia service is active (muted chats, offline catch-up history sync, or already-focused chats in ZapFast do not emit desktop notifications).
- Media attachments are stored only as the summary/body text emitted by ZapFast's notification.

## 2. Architecture & Component Boundaries

```
org.freedesktop.Notifications.Notify (session D-Bus)
   │  (passive BecomeMonitor copy; never blocks Noctalia's notification daemon)
   ▼
zapstash/dbus_listener.py  (/usr/bin/python3 + Gio.DBusConnection)
   │  emits 1 JSON line per Notify call on stdout
   ▼
zapstash/service.luau  ([[service]], single writer)
   ├── filters by app_filter (app_name / desktop-entry / app_icon)
   ├── skips ignored threads
   ├── mutates & persists via zapstash/storage.luau -> <pluginDataDir>/inbox.json
   ├── publishes snapshot via noctalia.state ("zapstash.state")
   └── watches commands via noctalia.state ("zapstash.command")
          ▲                                     ▲
          │                                     │
zapstash/widget.luau ([[widget]])     zapstash/panel.luau ([[panel]])
                                         └── uses zapstash/components.luau
```

### Files
1. `zapstash/plugin.toml` — Manifest declaring `[[service]]`, `[[widget]]`, `[[panel]]`, `[[setting]]`, and `dependencies = ["python3"]`.
2. `zapstash/dbus_listener.py` — Readable, stdlib + PyGObject (`gi.repository.Gio`) D-Bus monitor that connects to the session bus via `Gio.DBusConnection.new_for_address_sync`, invokes `org.freedesktop.DBus.Monitoring.BecomeMonitor` for `type='method_call',interface='org.freedesktop.Notifications',member='Notify'`, and prints structured JSON lines (`app_name`, `replaces_id`, `app_icon`, `summary`, `body`, `hints`, `timestamp_ms`) to stdout.
3. `zapstash/storage.luau` — Pure data model & JSON persistence helpers (`defaultData`, `normalizeData`, `ingestMessage`, `markThreadRead`, `markThreadUnread`, `markAllRead`, `toggleIgnoreThread`, `deleteMessage`, `deleteThread`, `clearAll`, `matchesAppFilter`). Uses Lua 5.1-compatible Luau syntax (`--!nonstrict`) so LuaJIT unit tests execute it directly.
4. `zapstash/service.luau` — Lifecycle (`onEnable`, `onConfigChanged`, `onExit`), launches `dbus_listener.py` via `noctalia.runStream` with bounded restart backoff, processes commands from `zapstash.command`, persists `inbox.json`, and publishes snapshots to `zapstash.state`.
5. `zapstash/widget.luau` — Bar indicator (`message-circle` glyph). Respects `hide_when_empty` (default `true`, hides when `totalUnread == 0`) and `show_unread_count` (default `true`, when `false` renders icon-only without any count text). Tooltip shows unread/thread count and listener status without leaking message content.
6. `zapstash/components.luau` & `zapstash/panel.luau` — Attached popover (`440x580`, `placement = "attached"`, `open_near_click = true`, `dismiss_on_outside_click = true`). Two-view drill-down:
   - **Inbox View:** Header (status pill, `Unread only` filter chip, `Mark all read`, `Ignored (N)` manager toggle), `ui.input` search box, and `ui.scroll` thread list sorted by `lastMessageAtMs` descending. Clicking a thread opens Thread Detail and dispatches `mark_read` locally.
   - **Thread Detail View:** Back button, thread title, `Mark unread`, `Ignore` / `Unignore`, `Clear` thread actions, and `ui.scroll` (`stickToBottom = true`) message cards with `Copy` (`noctalia.copyToClipboard`) and per-message `Delete`. No button or action to launch ZapFast.
   - **Ignored View:** Lists ignored thread keys with one-click `Unignore`.
7. `zapstash/translations/en.json` — All `label_key`, `description_key`, and UI strings.
8. `zapstash/README.md` & `zapstash/thumbnail.webp` — Repo documentation and 960×540 card asset.

## 3. Data Schema (`inbox.json`)

```json
{
  "version": 1,
  "threads": [
    {
      "id": "Alice",
      "title": "Alice",
      "unreadCount": 2,
      "lastMessageAtMs": 1796107000000,
      "lastPreview": "See you at 5",
      "messages": [
        {
          "id": "msg_1796107000000_1",
          "summary": "Alice",
          "body": "See you at 5",
          "timestampMs": 1796107000000,
          "appName": "ZapFast"
        }
      ]
    }
  ],
  "ignored": {
    "Spam Group": true
  }
}
```

- Thread `id` is derived from trimmed `summary` (fallback `"Unknown"` when empty).
- Messages are appended chronologically; when `#thread.messages > maxMessagesPerThread`, oldest entries are dropped.
- Duplicate consecutive notifications with identical `summary`, `body`, and `replaces_id > 0` (within a short window or same `replaces_id`) or identical `(summary, body)` within 2000ms are deduplicated to avoid double entries from notification updates.

## 4. Settings (`plugin.toml`)

| Key | Type | Default | Range | Description |
|---|---|---|---|---|
| `hide_when_empty` | `bool` | `true` | — | Hide the bar widget when there are zero unread messages. |
| `show_unread_count` | `bool` | `true` | — | Show unread count next to the bar icon (`false` = icon only). |
| `max_messages_per_thread` | `int` | `50` | `10..200`, step `10` | Maximum stored messages kept per thread. |
| `app_filter` | `string` | `"zapfast"` | — | Case-insensitive substring matched against D-Bus `app_name`, `desktop-entry` hint, or `app_icon`. |

## 5. Error Handling & Testing

- **Missing PyGObject / listener exit:** `dbus_listener.py` exits non-zero with a concise error line on stderr; `service.luau` captures stderr/stream termination into `state.listenerStatus` (`"error"`) and `state.lastError`, retrying with exponential backoff (`2s`, `5s`, `15s`, `30s` cap) and offering a manual retry action in the panel header.
- **Corrupt `inbox.json`:** `storage.load` safely falls back to `defaultData()` and logs via `noctalia.log` without crashing the service.
- **Automated Tests (`tests/test_zapstash_*.py`):**
  1. `test_zapstash_manifest.py` — Validates `plugin.toml`, `translations/en.json` keys, `README.md`, and `thumbnail.webp`.
  2. `test_zapstash_listener.py` — Tests `dbus_listener.py` payload extraction/normalization and error handling.
  3. `test_zapstash_storage.py` — Executes `storage.luau` via `/usr/bin/luajit` for thread grouping, unread counting, trimming, dedup, ignore list, and deletion.
  4. `test_zapstash_service.py` — Executes `service.luau` via `/usr/bin/luajit` harness for stream ingestion, `app_filter`, command handling, restart backoff, and config reload.
  5. `test_zapstash_ui.py` — Executes `widget.luau` and `panel.luau` via `/usr/bin/luajit` harness verifying `hide_when_empty`, `show_unread_count`, drill-down navigation, auto-mark-read, copy, ignore, and absence of any ZapFast launcher call.
