import importlib.util
import json
import os
import unittest

LISTENER_PATH = os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "zapstash", "dbus_listener.py")
)


def load_listener():
    spec = importlib.util.spec_from_file_location("zapstash_dbus_listener", LISTENER_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class TestZapstashListener(unittest.TestCase):
    def test_build_notify_payload_normalizes_fields_and_drops_blob_hints(self):
        mod = load_listener()
        payload = mod.build_notify_payload(
            app_name="ZapFast",
            replaces_id=42,
            app_icon="zapfast",
            summary="Alice",
            body="Line 1\nLine 2 \"quoted\"",
            actions=["default", "Open"],
            hints={
                "desktop-entry": "zapfast",
                "urgency": 1,
                "image-data": (64, 64, 256, True, 8, 4, b"\x00" * 100),
                "icon_data": [1, 2, 3],
            },
            expire_timeout=5000,
            timestamp_ms=1796107000123,
        )
        self.assertEqual(payload["app_name"], "ZapFast")
        self.assertEqual(payload["replaces_id"], 42)
        self.assertEqual(payload["app_icon"], "zapfast")
        self.assertEqual(payload["summary"], "Alice")
        self.assertEqual(payload["body"], 'Line 1\nLine 2 "quoted"')
        self.assertEqual(payload["timestamp_ms"], 1796107000123)
        self.assertEqual(payload["hints"]["desktop-entry"], "zapfast")
        self.assertEqual(payload["hints"]["urgency"], 1)
        self.assertNotIn("image-data", payload["hints"])
        self.assertNotIn("icon_data", payload["hints"])
        # Must be valid JSON
        encoded = json.dumps(payload)
        self.assertIn("ZapFast", encoded)

    def test_parse_dbus_monitor_block_extracts_multiline_notify(self):
        mod = load_listener()
        block = [
            'method call time=1796107000.500 sender=:1.99 -> destination=org.freedesktop.Notifications serial=12 path=/org/freedesktop/Notifications; interface=org.freedesktop.Notifications; member=Notify',
            '   string "ZapFast"',
            '   uint32 7',
            '   string "zapfast"',
            '   string "Family Group"',
            '   string "Budi: Halo',
            'Apa kabar?"',
            '   array [',
            '      string "default"',
            '      string "Open"',
            '   ]',
            '   array [',
            '      dict entry(',
            '         string "desktop-entry"',
            '         variant             string "zapfast"',
            '      )',
            '      dict entry(',
            '         string "urgency"',
            '         variant             byte 1',
            '      )',
            '   ]',
            '   int32 5000',
        ]
        parsed = mod.parse_dbus_monitor_block(block, timestamp_ms=1796107000500)
        self.assertIsNotNone(parsed)
        self.assertEqual(parsed["app_name"], "ZapFast")
        self.assertEqual(parsed["replaces_id"], 7)
        self.assertEqual(parsed["app_icon"], "zapfast")
        self.assertEqual(parsed["summary"], "Family Group")
        self.assertEqual(parsed["body"], "Budi: Halo\nApa kabar?")
        self.assertEqual(parsed["hints"].get("desktop-entry"), "zapfast")
        self.assertEqual(parsed["timestamp_ms"], 1796107000500)

    def test_parse_dbus_monitor_block_ignores_non_notify(self):
        mod = load_listener()
        block = [
            'signal time=1796107000.500 sender=org.freedesktop.DBus -> destination=:1.1 serial=1 path=/org/freedesktop/DBus; interface=org.freedesktop.DBus; member=NameAcquired',
            '   string ":1.1"',
        ]
        self.assertIsNone(mod.parse_dbus_monitor_block(block))


if __name__ == "__main__":
    unittest.main()
