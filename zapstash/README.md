# Zapstash

Passively captures ZapFast desktop notifications via D-Bus and archives them locally in a read-only Noctalia inbox so you can peek at incoming WhatsApp messages without opening ZapFast or sending read receipts.

## Plugin

| Field | Value |
| --- | --- |
| ID | `rigelyon/zapstash` |
| Entries | Bar widget: `widget`; panel: `panel`; service: `service` |

## Requirements

- `python3` on `PATH` (or `/usr/bin/python3` with PyGObject `gi.repository.Gio`, with automatic fallback to `dbus-monitor` on `PATH`).
- ZapFast desktop notifications enabled (`"notifications": true` and `"notification_content": true`) and ZapFast running in the background/tray.

## Usage

1. Enable `rigelyon/zapstash` in Noctalia Settings and add the `widget` entry to your bar if you want the bar indicator.
2. By default, the bar widget stays hidden while unread count is `0` and appears when new ZapFast notifications arrive.
3. Click the bar widget or run the panel toggle command to open the inbox:

```sh
noctalia msg panel-toggle rigelyon/zapstash:panel
```

4. Click any sender or group thread in the inbox to read its captured messages and mark it read locally. Use `Copy` to copy message text, `Unread` to mark the thread unread again, or `Ignore` to hide noisy groups from future capture.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `hide_when_empty` | `bool` | `true` | Hide the bar widget whenever there are zero locally unread messages. |
| `show_unread_count` | `bool` | `true` | Show the unread number beside the bar icon; turn off for an icon-only indicator with no numbers. |
| `max_messages_per_thread` | `int` | `50` | Maximum number of messages kept per sender/group thread (`10`–`200`). |
| `app_filter` | `string` | `"zapfast"` | Case-insensitive substring matched against D-Bus `app_name`, `desktop-entry` hint, or `app_icon`. |

## Notes

- **Strictly read-only:** Zapstash never launches or communicates with ZapFast and never reads ZapFast's encrypted `archive.db`.
- **Passive D-Bus capture:** Uses `org.freedesktop.DBus.Monitoring.BecomeMonitor` on `org.freedesktop.Notifications.Notify` via `dbus_listener.py`. It does not block normal desktop notifications.
- **Storage:** Captured messages and ignored thread names are saved locally as JSON inside `noctalia.pluginDataDir()/inbox.json`.
- **Notification limitations:** Messages that do not emit desktop notifications (muted chats, initial history sync after opening ZapFast, or chats currently focused in ZapFast) are not captured, and media attachments appear only as the text summary/body emitted by ZapFast.
