import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
STATE_LUAU = os.path.join(REPO_ROOT, "screen-toolkit", "state.luau")


def run_state_luajit(lua_body: str):
    harness = f"""
local state = dofile({json.dumps(STATE_LUAU)})
{lua_body}
"""
    proc = subprocess.run(
        ["/usr/bin/luajit", "-e", harness],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(f"luajit failed ({proc.returncode}):\n{proc.stdout}\n{proc.stderr}")
    return proc.stdout.strip()


class TestScreenToolkitState(unittest.TestCase):
    def test_normalize_config_clamps_and_validates(self):
        out = run_state_luajit(
            """
local cfg = state.normalizeConfig({
    region_backend = "invalid",
    record_fps = 999,
    record_replay_duration = 1,
    history_limit = 500,
    record_quality = "ultra",
    ocr_languages = "  eng  ",
    screenshot_dir = "",
})
assert(cfg.region_backend == "quickshell")
assert(cfg.quickshell_selector_path == "")
assert(cfg.record_fps == 240)
assert(cfg.record_replay_duration == 5)
assert(cfg.history_limit == 100)
assert(cfg.record_quality == "ultra")
assert(cfg.ocr_languages == "eng")
assert(cfg.screenshot_dir == "~/Pictures/Screenshots")
assert(cfg.screenshot_freeze == true)
assert(cfg.record_mute_mic_on_start == true)
assert(cfg.toast_style == "custom")
assert(cfg.toast_position == "auto")
assert(cfg.toast_duration_seconds == 3)
assert(cfg.toast_enable_screenshot == true)
assert(cfg.toast_enable_ocr == true)
assert(cfg.toast_enable_qr == true)
assert(cfg.toast_enable_recording == true)
assert(cfg.toast_enable_replay == true)
local mutedToasts = state.normalizeConfig({
    toast_enable_screenshot = false,
    toast_enable_ocr = false,
    toast_enable_qr = false,
    toast_enable_recording = false,
    toast_enable_replay = false,
})
assert(mutedToasts.toast_enable_screenshot == false)
assert(mutedToasts.toast_enable_ocr == false)
assert(mutedToasts.toast_enable_qr == false)
assert(mutedToasts.toast_enable_recording == false)
assert(mutedToasts.toast_enable_replay == false)
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_geometry_parsing_offset_and_scaling(self):
        out = run_state_luajit(
            """
local r1 = state.parseGeometry("100,200 640x480")
assert(r1.x == 100 and r1.y == 200 and r1.w == 640 and r1.h == 480)
assert(state.formatGrimGeometry(r1) == "100,200 640x480")
assert(state.formatGsrRegion(r1) == "640x480+100+200")

local r2 = state.parseGeometry("320x180+-10+40")
assert(r2.x == -10 and r2.y == 40 and r2.w == 320 and r2.h == 180)

assert(state.parseGeometry("0,0 0x0") == nil)
assert(state.parseGeometry("garbage") == nil)

local off = state.offsetGeometry(r1, { x = 1920, y = 0 })
assert(off.x == 2020 and off.y == 200 and off.w == 640 and off.h == 480)

local scaled = state.scaleCropRect({ x = 10, y = 20, w = 100, h = 50 }, { scale = 1.5 })
assert(scaled.x == 15 and scaled.y == 30 and scaled.w == 150 and scaled.h == 75)

local even = state.ensureEvenRect({ x = 10, y = 20, w = 565, h = 261 })
assert(even.w == 560 and even.h == 256)
assert(even.w % 16 == 0 and even.h % 16 == 0)
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_url_duration_truncate_history_and_uri(self):
        out = run_state_luajit(
            """
assert(state.isHttpUrl("https://noctalia.dev/plugins?a=1") == true)
assert(state.isHttpUrl("http://localhost:8080") == true)
assert(state.isHttpUrl("not a url") == false)
assert(state.isHttpUrl("https://a.com\\nsecond") == false)

assert(state.formatDuration(0) == "00:00")
assert(state.formatDuration(65) == "01:05")
assert(state.formatDuration(3661) == "1:01:01")

local trunc = state.truncatePreview("a\\nb\\nc\\nd", 2, 100)
assert(trunc == "a\\nb\\n...")

local list = {}
for i = 1, 7 do
    list = state.pushHistoryItem(list, { id = "id_" .. i, kind = "screenshot" }, 5)
end
assert(#list == 5)
assert(list[1].id == "id_7" and list[5].id == "id_3")

list = state.removeHistoryItem(list, "id_5")
assert(#list == 4)

assert(state.encodeFileUri("/home/user/My Shot's.png") == "file:///home/user/My%20Shot%27s.png")
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_pill_placement_branches(self):
        out = run_state_luajit(
            """
local outMonitor = { name = "eDP-1", x = 0, y = 0, width = 1920, height = 1080 }

local fs = state.computePillPlacement("fullscreen", nil, outMonitor, "top_center", 1)
assert(fs.anchors[1] == "top" and fs.margins.top == 56)

-- Room below (including uiScale = 1.05 must NOT divide Wayland logical margins by uiScale)
local below = state.computePillPlacement("area", { x = 400, y = 200, w = 500, h = 300 }, outMonitor, "bottom_right", 1.05)
assert(below.anchors[1] == "top" and below.anchors[2] == "left")
assert(below.margins.top == 500 + 18)

-- Near bottom -> should place above
local above = state.computePillPlacement("area", { x = 400, y = 600, w = 500, h = 470 }, outMonitor, "bottom_right", 1)
assert(above.margins.top == 600 - 48 - 18)

-- Covers top & bottom, room on right
local right = state.computePillPlacement("area", { x = 40, y = 10, w = 500, h = 1060 }, outMonitor, "bottom_right", 1)
assert(right.margins.left == 540 + 18)

-- Covers almost entire screen -> falls back to preferred corner
local fb = state.computePillPlacement("area", { x = 10, y = 10, w = 1900, h = 1060 }, outMonitor, "bottom_left", 1)
assert(fb.anchors[1] == "bottom" and fb.anchors[2] == "left")
print("OK")
"""
        )
        self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
