# Ticktalia

TickTick Open API v1 integration for Noctalia v5: background task reminder notifications with one-click completion, a live bar counter widget, and a grouped task-list popup panel.

## Plugin

| Field | Value |
| --- | --- |
| ID | `rigelyon/ticktalia` |
| Entries | Bar widget: `widget`; panel: `panel`; service: `service`; layer: `reminder_overlay` |

## Usage

1. Enable `rigelyon/ticktalia` in **Settings -> Plugins**, add the `widget` entry to your bar, and enter your TickTick Personal API Token in plugin settings.
2. Left-click the bar widget (or toggle the panel directly) to view overdue, today, and upcoming tasks and mark tasks complete:

```sh
noctalia msg panel-toggle rigelyon/ticktalia:panel
```

3. Right-click the bar widget to trigger an immediate sync with TickTick.
4. When a reminder toast fires, click **Done** (**Selesai**) to complete the task via the TickTick Open API, or click the toast body to open the panel.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `api_token` | `string` | `""` | TickTick Personal API Token sent in `Authorization: Bearer <token>`. |
| `poll_interval_seconds` | `int` | `300` | HTTP sync interval in seconds (range `30` to `3600`). |
| `include_inbox` | `bool` | `true` | Fetch active tasks from Inbox in addition to open projects. |
| `inbox_project_id` | `string` | `""` | Optional fallback project ID when `/open/v1/project/inbox/data` is unavailable. |
| `notify_overdue_on_startup` | `bool` | `false` | Notify already-overdue task triggers when the service starts. |
| `show_count_in_bar` | `bool` | `false` | Display the combined overdue and today task count next to the bar icon. |
| `notification_style` | `select` | `overlay` | Reminder delivery mode: `overlay`, `system`, or `both`. |
| `overlay_position` | `select` | `auto` | Screen anchor for the custom reminder overlay (`auto`, `top_right`, `top_center`, `bottom_right`, `bottom_left`). |
| `overlay_duration_seconds` | `int` | `12` | Auto-dismiss timer in seconds for the custom overlay (`0` disables auto-dismiss). |
| `notification_sound` | `bool` | `true` | Play a chime when reminders appear (respects Noctalia DND and shell sound settings). |
| `custom_sound_path` | `file` | `""` | Optional custom audio file path; leave empty to use the active Noctalia sound theme. |

## IPC

```sh
noctalia msg plugin rigelyon/ticktalia:service all sync
```

- `sync`: immediately fetches projects and tasks from TickTick Open API v1.
- `complete <projectId>\t<taskId>`: marks the specified task complete.
- `test-overlay`: shows a sample reminder card in the custom overlay for layout and sound preview.

## Notes

- **Network access:** Communicates exclusively with `https://api.ticktick.com/open/v1` over HTTPS using your configured Bearer token.
- **Persistent state:** Stores deduplicated reminder keys (`<taskId>:<triggerTimestamp>`) in `notified.json` inside `noctalia.pluginDataDir()` and prunes entries older than 7 days.
- **Error handling:** HTTP `401` notifies once until the token changes or succeeds; HTTP `429`, `5xx`, and network errors apply exponential backoff (`30s` up to `300s`).
