import json
import os
import re
import subprocess
import tomllib
import unittest
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PLUGIN_DIR = os.path.join(REPO_ROOT, "screen-toolkit")

ALLOWED_TAGS = {
    "bar", "desktop", "launcher", "panel", "service", "shortcut",
    "ai", "animation", "audio", "clock", "countdown", "demo", "development",
    "emoticon", "fun", "gaming", "hardware", "indicator", "language", "media",
    "music", "network", "privacy", "productivity", "recording", "system",
    "theming", "time", "utility", "video", "wallpaper",
    "hyprland", "labwc", "mangowc", "niri", "sway",
    "arch", "debian", "fedora", "gentoo", "nixos", "opensuse", "void",
}

SEGMENT_RE = re.compile(r"^[a-z0-9-][a-z0-9_-]*$")
HTML_RE = re.compile(
    r"<!--|<\?|<!\[CDATA\[|<![A-Z]|"
    r"</[A-Za-z][A-Za-z0-9-]*\s*>|"
    r"<[A-Za-z][A-Za-z0-9-]*"
    r"(?:\s+[A-Za-z_:][A-Za-z0-9_.:-]*"
    r"(?:\s*=\s*(?:[^\s\"'=<>`]+|'[^']*'|\"[^\"]*\"))?)*\s*/?>",
    re.DOTALL,
)


def has_key_path(data, dotted_key):
    cur = data
    for part in dotted_key.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return False
        cur = cur[part]
    return True


def check_translation_keys(testcase, node, prefix=""):
    for key, val in node.items():
        testcase.assertRegex(
            key,
            SEGMENT_RE,
            f"Invalid translation segment '{prefix}{key}' (must be lowercase without dots)",
        )
        if isinstance(val, dict):
            check_translation_keys(testcase, val, f"{prefix}{key}.")


class TestScreenToolkitManifest(unittest.TestCase):
    def test_manifest_translations_readme_and_thumbnail(self):
        manifest_path = os.path.join(PLUGIN_DIR, "plugin.toml")
        en_path = os.path.join(PLUGIN_DIR, "translations", "en.json")
        readme_path = os.path.join(PLUGIN_DIR, "README.md")
        thumb_path = os.path.join(PLUGIN_DIR, "thumbnail.webp")

        for path in (
            manifest_path,
            en_path,
            readme_path,
            thumb_path,
            os.path.join(PLUGIN_DIR, "quickshell", "region-selector.qml"),
            os.path.join(PLUGIN_DIR, "quickshell", "dimming.frag.qsb"),
        ):
            self.assertTrue(os.path.isfile(path), f"Missing {path}")
            self.assertFalse(os.path.islink(path), f"Must not be symlink: {path}")

        with open(manifest_path, "rb") as f:
            manifest = tomllib.load(f)
        with open(en_path, "r", encoding="utf-8") as f:
            en = json.load(f)
        with open(readme_path, "r", encoding="utf-8") as f:
            readme = f.read()

        self.assertEqual(manifest.get("id"), "rigelyon/screen-toolkit")
        self.assertEqual(manifest.get("name"), "Screen Toolkit")
        self.assertEqual(manifest.get("plugin_api"), 56)
        self.assertEqual(manifest.get("author"), "rigelyon")
        self.assertLessEqual(len(manifest.get("description", "")), 120)

        for tag in manifest.get("tags", []):
            self.assertIn(tag, ALLOWED_TAGS, f"Unsupported catalog tag: {tag}")

        self.assertEqual(manifest["service"][0]["id"], "service")
        widget_ids = {w["id"]: w for w in manifest.get("widget", [])}
        self.assertIn("widget", widget_ids)
        self.assertEqual(widget_ids["widget"]["actions"]["middle"], "none")
        self.assertIn("record_controls", widget_ids)
        self.assertEqual(widget_ids["record_controls"]["entry"], "recording_widget.luau")
        self.assertEqual(widget_ids["record_controls"]["actions"]["middle"], "none")
        self.assertEqual(manifest["panel"][0]["id"], "panel")

        layer_ids = {layer["id"]: layer for layer in manifest.get("layer", [])}
        self.assertIn("recording_region", layer_ids)
        self.assertTrue(layer_ids["recording_region"]["click_through"])
        self.assertIn("recording_pill", layer_ids)
        self.assertFalse(layer_ids["recording_pill"]["click_through"])
        self.assertIn("toast_overlay", layer_ids)
        self.assertEqual(layer_ids["toast_overlay"]["entry"], "toast_overlay.luau")

        check_translation_keys(self, en)

        for setting in manifest.get("setting", []):
            key = setting["key"]
            self.assertIn(key, readme, f"README missing setting '{key}'")
            for kf in ("label_key", "description_key"):
                if kf in setting:
                    self.assertTrue(has_key_path(en, setting[kf]), f"en.json missing {setting[kf]}")
            for opt in setting.get("options", []):
                self.assertTrue(has_key_path(en, opt["label_key"]), f"en.json missing {opt['label_key']}")

        for dep in manifest.get("dependencies", []):
            self.assertIn(dep, readme, f"README missing dependency '{dep}'")

        self.assertIn("rigelyon/screen-toolkit", readme)
        self.assertIn("noctalia msg panel-toggle rigelyon/screen-toolkit:panel", readme)
        for ev in (
            "screenshot_fullscreen",
            "screenshot_area",
            "screenshot_active",
            "ocr_scan",
            "qr_scan",
            "record_fullscreen",
            "record_area",
            "record_active",
            "record_stop",
            "record_replay_toggle",
            "record_replay_save",
            "mic_toggle",
        ):
            self.assertIn(f"noctalia msg plugin rigelyon/screen-toolkit:service all {ev}", readme)

        self.assertIsNone(HTML_RE.search(readme), "README must not contain raw HTML tags")

        self.assertLessEqual(os.path.getsize(thumb_path), 512 * 1024)
        with Image.open(thumb_path) as img:
            self.assertEqual(img.format, "WEBP")
            self.assertEqual(img.size, (960, 540))

    def test_all_luau_scripts_compile_under_luajit(self):
        for fname in sorted(os.listdir(PLUGIN_DIR)):
            if fname.endswith(".luau"):
                fpath = os.path.join(PLUGIN_DIR, fname)
                with open(fpath, "r", encoding="utf-8") as f:
                    first_line = f.readline().strip()
                self.assertEqual(first_line, "--!nonstrict", f"{fname} must start with --!nonstrict")
                proc = subprocess.run(
                    ["/usr/bin/luajit", "-b", fpath, "/dev/null"],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(
                    proc.returncode,
                    0,
                    f"luajit bytecode check failed for {fname}:\n{proc.stderr}",
                )


if __name__ == "__main__":
    unittest.main()
