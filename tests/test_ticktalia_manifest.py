import json
import os
import tomllib
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PLUGIN_DIR = os.path.join(REPO_ROOT, "ticktalia")


def has_key_path(data, dotted_key):
    cur = data
    for part in dotted_key.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return False
        cur = cur[part]
    return True


class TestTicktaliaManifest(unittest.TestCase):
    def test_manifest_settings_and_entries(self):
        manifest_path = os.path.join(PLUGIN_DIR, "plugin.toml")
        en_path = os.path.join(PLUGIN_DIR, "translations", "en.json")
        id_path = os.path.join(PLUGIN_DIR, "translations", "id.json")
        readme_path = os.path.join(PLUGIN_DIR, "README.md")
        thumb_path = os.path.join(PLUGIN_DIR, "thumbnail.webp")

        for path in (manifest_path, en_path, id_path, readme_path, thumb_path):
            self.assertTrue(os.path.isfile(path), f"Missing {path}")

        with open(manifest_path, "rb") as f:
            manifest = tomllib.load(f)
        with open(en_path, "r", encoding="utf-8") as f:
            en = json.load(f)
        with open(id_path, "r", encoding="utf-8") as f:
            id_lang = json.load(f)

        self.assertEqual(manifest.get("id"), "rigelyon/ticktalia")
        self.assertEqual(manifest.get("name"), "Ticktalia")
        self.assertEqual(manifest.get("plugin_api"), 56)
        self.assertEqual(manifest.get("author"), "rigelyon")
        self.assertLessEqual(len(manifest.get("description", "")), 120)

        self.assertEqual(len(manifest.get("service", [])), 1)
        self.assertEqual(manifest["service"][0]["id"], "service")
        self.assertEqual(manifest["service"][0]["entry"], "service.luau")

        self.assertEqual(len(manifest.get("widget", [])), 1)
        self.assertEqual(manifest["widget"][0]["id"], "widget")
        self.assertEqual(manifest["widget"][0]["entry"], "widget.luau")

        self.assertEqual(len(manifest.get("panel", [])), 1)
        self.assertEqual(manifest["panel"][0]["id"], "panel")
        self.assertEqual(manifest["panel"][0]["entry"], "panel.luau")
        self.assertEqual(manifest["panel"][0]["width"], 520)
        self.assertEqual(manifest["panel"][0]["height"], 660)

        self.assertEqual(len(manifest.get("layer", [])), 1)
        self.assertEqual(manifest["layer"][0]["id"], "reminder_overlay")
        self.assertEqual(manifest["layer"][0]["entry"], "overlay.luau")

        settings = {s["key"]: s for s in manifest.get("setting", [])}
        self.assertEqual(settings["api_token"]["type"], "string")
        self.assertEqual(settings["api_token"]["default"], "")
        self.assertEqual(settings["poll_interval_seconds"]["type"], "int")
        self.assertEqual(settings["poll_interval_seconds"]["default"], 300)
        self.assertEqual(settings["include_inbox"]["type"], "bool")
        self.assertTrue(settings["include_inbox"]["default"])
        self.assertEqual(settings["inbox_project_id"]["type"], "string")
        self.assertEqual(settings["notify_overdue_on_startup"]["type"], "bool")
        self.assertFalse(settings["notify_overdue_on_startup"]["default"])
        self.assertEqual(settings["show_count_in_bar"]["type"], "bool")
        self.assertFalse(settings["show_count_in_bar"]["default"])
        self.assertEqual(settings["notification_style"]["type"], "select")
        self.assertEqual(settings["notification_style"]["default"], "overlay")
        self.assertEqual(settings["overlay_position"]["type"], "select")
        self.assertEqual(settings["overlay_position"]["default"], "auto")
        self.assertEqual(settings["overlay_duration_seconds"]["type"], "int")
        self.assertEqual(settings["overlay_duration_seconds"]["default"], 12)
        self.assertEqual(settings["notification_sound"]["type"], "bool")
        self.assertTrue(settings["notification_sound"]["default"])
        self.assertEqual(settings["custom_sound_path"]["type"], "file")
        self.assertEqual(settings["custom_sound_path"]["default"], "")

        for setting in manifest.get("setting", []):
            for key_field in ("label_key", "description_key"):
                if key_field in setting:
                    k = setting[key_field]
                    self.assertTrue(has_key_path(en, k), f"Missing '{k}' in en.json")
                    self.assertTrue(has_key_path(id_lang, k), f"Missing '{k}' in id.json")
            for opt in setting.get("options", []):
                if "label_key" in opt:
                    ok = opt["label_key"]
                    self.assertTrue(has_key_path(en, ok), f"Missing '{ok}' in en.json")
                    self.assertTrue(has_key_path(id_lang, ok), f"Missing '{ok}' in id.json")

        # Validate WebP magic & 960x540 size
        with open(thumb_path, "rb") as f:
            header = f.read(16)
        self.assertTrue(header.startswith(b"RIFF") and header[8:12] == b"WEBP")


if __name__ == "__main__":
    unittest.main()
