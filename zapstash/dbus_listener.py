#!/usr/bin/python3
"""Passive D-Bus monitor for org.freedesktop.Notifications.Notify calls.

Emits one compact JSON line on stdout for each desktop notification captured
via D-Bus BecomeMonitor without intercepting or blocking delivery.
"""

from __future__ import annotations

import json
import re
import signal
import subprocess
import sys
import time
from typing import Any, Dict, Iterable, List, Optional

IGNORED_HINT_KEYS = frozenset({"image-data", "image_data", "icon_data"})
NOTIFY_MATCH_RULE = (
    "type='method_call',interface='org.freedesktop.Notifications',member='Notify'"
)
_HEADER_RE = re.compile(
    r"^(method call|method return|signal|error)\b.*\bmember=(\S+)"
)


def _to_json_scalar(value: Any) -> Any:
    """Convert a D-Bus value into a JSON-safe scalar or small list."""
    if value is None or isinstance(value, (bool, int, float, str)):
        return value
    if isinstance(value, (list, tuple)):
        if len(value) > 32:
            return None
        items = [_to_json_scalar(v) for v in value]
        return [v for v in items if v is not None]
    return str(value)


def sanitize_hints(raw_hints: Optional[Dict[Any, Any]]) -> Dict[str, Any]:
    """Filter heavy image blobs from D-Bus notification hints."""
    cleaned: Dict[str, Any] = {}
    if not isinstance(raw_hints, dict):
        return cleaned
    for k, v in raw_hints.items():
        key = str(k)
        if key in IGNORED_HINT_KEYS:
            continue
        scalar = _to_json_scalar(v)
        if scalar is not None:
            cleaned[key] = scalar
    return cleaned


def build_notify_payload(
    app_name: Any,
    replaces_id: Any,
    app_icon: Any,
    summary: Any,
    body: Any,
    actions: Any = None,
    hints: Optional[Dict[Any, Any]] = None,
    expire_timeout: Any = -1,
    timestamp_ms: Optional[int] = None,
) -> Dict[str, Any]:
    """Build a normalized JSON-serializable dict for a Notify call."""
    ts = int(timestamp_ms) if timestamp_ms is not None else int(time.time() * 1000)
    try:
        rep_id = int(replaces_id)
    except (TypeError, ValueError):
        rep_id = 0
    return {
        "app_name": "" if app_name is None else str(app_name),
        "replaces_id": rep_id,
        "app_icon": "" if app_icon is None else str(app_icon),
        "summary": "" if summary is None else str(summary),
        "body": "" if body is None else str(body),
        "hints": sanitize_hints(hints),
        "timestamp_ms": ts,
    }


def _collect_top_level_tokens(lines: List[str]) -> List[tuple[str, Any]]:
    """Extract top-level string/uint32/hints from a dbus-monitor Notify block."""
    tokens: List[tuple[str, Any]] = []
    hints: Dict[str, Any] = {}
    i = 1
    total = len(lines)
    depth = 0
    in_dict_entry = False
    current_dict_key: Optional[str] = None

    while i < total:
        raw = lines[i]
        stripped = raw.lstrip(" ")
        indent = len(raw) - len(stripped)

        if stripped.startswith("array ["):
            depth += 1
            i += 1
            continue
        if stripped == "]":
            depth = max(0, depth - 1)
            i += 1
            continue
        if stripped.startswith("dict entry("):
            in_dict_entry = True
            current_dict_key = None
            i += 1
            continue
        if stripped == ")":
            in_dict_entry = False
            current_dict_key = None
            i += 1
            continue

        # Parse quoted string (possibly spanning multiple lines in dbus-monitor output)
        str_match = re.match(r'^(?:variant\s+)?string "(.*)$', stripped, re.DOTALL)
        if str_match:
            buf = str_match.group(1)
            while not _has_closing_quote(buf) and i + 1 < total:
                i += 1
                buf += "\n" + lines[i]
            val = _strip_closing_quote(buf)
            if in_dict_entry:
                if current_dict_key is None:
                    current_dict_key = val
                else:
                    hints[current_dict_key] = val
            elif depth == 0 and indent <= 4:
                tokens.append(("string", val))
            i += 1
            continue

        int_match = re.match(r"^(?:variant\s+)?(?:uint32|int32|byte)\s+(-?\d+)$", stripped)
        if int_match:
            num = int(int_match.group(1))
            if in_dict_entry and current_dict_key is not None:
                hints[current_dict_key] = num
            elif depth == 0 and indent <= 4:
                tokens.append(("int", num))
            i += 1
            continue

        bool_match = re.match(r"^(?:variant\s+)?boolean\s+(true|false)$", stripped)
        if bool_match and in_dict_entry and current_dict_key is not None:
            hints[current_dict_key] = bool_match.group(1) == "true"

        i += 1

    tokens.append(("hints", hints))
    return tokens


def _has_closing_quote(text: str) -> bool:
    escaped = False
    for idx, ch in enumerate(text):
        if escaped:
            escaped = False
            continue
        if ch == "\\":
            escaped = True
            continue
        if ch == '"' and idx == len(text) - 1:
            return True
    return False


def _strip_closing_quote(text: str) -> str:
    if text.endswith('"'):
        return text[:-1]
    return text


def parse_dbus_monitor_block(
    lines: List[str], timestamp_ms: Optional[int] = None
) -> Optional[Dict[str, Any]]:
    """Parse a single dbus-monitor message block for Notifications.Notify."""
    if not lines:
        return None
    header = lines[0]
    if "interface=org.freedesktop.Notifications" not in header or "member=Notify" not in header:
        return None
    if not header.startswith("method call"):
        return None

    tokens = _collect_top_level_tokens(lines)
    strings = [val for kind, val in tokens if kind == "string"]
    ints = [val for kind, val in tokens if kind == "int"]
    hints = next((val for kind, val in tokens if kind == "hints"), {})

    if len(strings) < 4:
        return None

    app_name = strings[0]
    replaces_id = ints[0] if ints else 0
    app_icon = strings[1]
    summary = strings[2]
    body = strings[3]
    return build_notify_payload(
        app_name=app_name,
        replaces_id=replaces_id,
        app_icon=app_icon,
        summary=summary,
        body=body,
        hints=hints,
        timestamp_ms=timestamp_ms,
    )


def _emit_payload(payload: Dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def run_gio_monitor() -> int:
    """Monitor Notify calls via PyGObject Gio.DBusConnection + BecomeMonitor."""
    import gi

    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib  # type: ignore

    addr = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
    conn = Gio.DBusConnection.new_for_address_sync(
        addr,
        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
        | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
        None,
        None,
    )
    loop = GLib.MainLoop()

    def on_message(_connection: Any, message: Any, incoming: bool) -> Any:
        if not incoming:
            return message
        if message.get_message_type() != Gio.DBusMessageType.METHOD_CALL:
            return message
        if (
            message.get_interface() == "org.freedesktop.Notifications"
            and message.get_member() == "Notify"
        ):
            variant_body = message.get_body()
            if variant_body is not None:
                args = variant_body.unpack()
                if len(args) >= 7:
                    payload = build_notify_payload(
                        app_name=args[0],
                        replaces_id=args[1],
                        app_icon=args[2],
                        summary=args[3],
                        body=args[4],
                        actions=args[5],
                        hints=args[6],
                        expire_timeout=args[7] if len(args) > 7 else -1,
                    )
                    _emit_payload(payload)
        return message

    conn.add_filter(on_message)
    conn.call_sync(
        "org.freedesktop.DBus",
        "/org/freedesktop/DBus",
        "org.freedesktop.DBus.Monitoring",
        "BecomeMonitor",
        GLib.Variant("(asu)", ([NOTIFY_MATCH_RULE], 0)),
        None,
        Gio.DBusCallFlags.NONE,
        -1,
        None,
    )
    _emit_payload({"_status": "listening", "backend": "gio"})

    def handle_stop(_signum: int, _frame: Any) -> None:
        loop.quit()

    signal.signal(signal.SIGTERM, handle_stop)
    signal.signal(signal.SIGINT, handle_stop)
    loop.run()
    return 0


def run_dbus_monitor_fallback() -> int:
    """Fallback monitor using the dbus-monitor CLI when PyGObject is absent."""
    proc = subprocess.Popen(
        ["dbus-monitor", "--session", "--monitor", NOTIFY_MATCH_RULE],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )

    def handle_stop(_signum: int, _frame: Any) -> None:
        if proc.poll() is None:
            proc.terminate()

    signal.signal(signal.SIGTERM, handle_stop)
    signal.signal(signal.SIGINT, handle_stop)

    block: List[str] = []
    assert proc.stdout is not None
    _emit_payload({"_status": "listening", "backend": "dbus-monitor"})
    for raw_line in proc.stdout:
        line = raw_line.rstrip("\n")
        if _HEADER_RE.match(line) and block:
            payload = parse_dbus_monitor_block(block)
            if payload is not None:
                _emit_payload(payload)
            block = [line]
        else:
            if line or block:
                block.append(line)

    if block:
        payload = parse_dbus_monitor_block(block)
        if payload is not None:
            _emit_payload(payload)

    return proc.wait()


def main() -> int:
    try:
        return run_gio_monitor()
    except ImportError:
        try:
            return run_dbus_monitor_fallback()
        except FileNotFoundError:
            sys.stderr.write(
                "zapstash: neither PyGObject (gi) nor dbus-monitor is available\n"
            )
            sys.stderr.flush()
            return 1
    except Exception as exc:
        sys.stderr.write(f"zapstash: dbus listener error: {exc}\n")
        sys.stderr.flush()
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
