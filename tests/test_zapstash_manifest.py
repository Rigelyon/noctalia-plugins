import json
import os
import tomllib
import unittest
from PIL import Image

PLUGIN_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "zapstash"))

ALLOWED_TAGS = {
    "bar", "desktop", "launcher", "panel", "service", "shortcut",
    "ai", "animation", "audio", "clock", "countdown", "demo", "development",
    "emoticon", "fun", "gaming", "hardware", "indicator", "language", "media",
    "music", "network", "privacy", "productivity", "recording", "system",
    "theming", "time", "utility", "video", "wallpaper",
    "hyprland", "labwc", "mangowc", "niri", "sway",
    "arch", "debian", "fedora", "gentoo", "nixos", "opensuse", "void",
}


def has_key_path(data, dotted_key):
    cur = data
    for part in dotted_key.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return False
        cur = cur[part]
    return True


class TestZapstashManifest(unittest.TestCase):
    def test_manifest_translations_docs_and_thumbnail(self):
        manifest_path = os.path.join(PLUGIN_DIR, "plugin.toml")
        en_path = os.path.join(PLUGIN_DIR, "translations", "en.json")
        readme_path = os.path.join(PLUGIN_DIR, "README.md")
        thumb_path = os.path.join(PLUGIN_DIR, "thumbnail.webp")

        self.assertTrue(os.path.isfile(manifest_path), "Missing plugin.toml")
        self.assertTrue(os.path.isfile(en_path), "Missing translations/en.json")
        self.assertTrue(os.path.isfile(readme_path), "Missing README.md")
        self.assertTrue(os.path.isfile(thumb_path), "Missing thumbnail.webp")

        with open(manifest_path, "rb") as f:
            manifest = tomllib.load(f)
        with open(en_path, "r", encoding="utf-8") as f:
            en = json.load(f)
        with open(readme_path, "r", encoding="utf-8") as f:
            readme = f.read()

        self.assertEqual(manifest.get("id"), "rigelyon/zapstash")
        self.assertEqual(manifest.get("plugin_api"), 28)
        self.assertEqual(manifest.get("author"), "rigelyon")
        self.assertLessEqual(len(manifest.get("description", "")), 120)
        for tag in manifest.get("tags", []):
            self.assertIn(tag, ALLOWED_TAGS, f"Unsupported catalog tag: {tag}")

        self.assertIn("service", manifest)
        self.assertIn("widget", manifest)
        self.assertIn("panel", manifest)
        self.assertIn("python3", manifest.get("dependencies", []))

        for setting in manifest.get("setting", []):
            lk = setting.get("label_key")
            dk = setting.get("description_key")
            if lk:
                self.assertTrue(has_key_path(en, lk), f"en.json missing {lk}")
            if dk:
                self.assertTrue(has_key_path(en, dk), f"en.json missing {dk}")
            self.assertIn(setting.get("key"), readme)

        self.assertIn("rigelyon/zapstash", readme)
        self.assertIn("noctalia msg panel-toggle rigelyon/zapstash:panel", readme)
        self.assertIn("python3", readme)

        with Image.open(thumb_path) as img:
            self.assertEqual(img.format, "WEBP")
            self.assertEqual(img.size, (960, 540))


if __name__ == "__main__":
    unittest.main()
