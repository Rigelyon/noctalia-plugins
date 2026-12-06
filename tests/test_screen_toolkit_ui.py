import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PLUGIN_DIR = os.path.join(REPO_ROOT, "screen-toolkit")
STATE_LUAU = os.path.join(PLUGIN_DIR, "state.luau")
REGION_LUAU = os.path.join(PLUGIN_DIR, "recording_region.luau")
PILL_LUAU = os.path.join(PLUGIN_DIR, "recording_pill.luau")
TOAST_LUAU = os.path.join(PLUGIN_DIR, "toast_overlay.luau")
WIDGET_LUAU = os.path.join(PLUGIN_DIR, "widget.luau")
RECORD_WIDGET_LUAU = os.path.join(PLUGIN_DIR, "recording_widget.luau")
PANEL_LUAU = os.path.join(PLUGIN_DIR, "panel.luau")


def run_ui_luajit(lua_body: str):
    harness = f"""
package.preload["./state.luau"] = function() return dofile({json.dumps(STATE_LUAU)}) end

local _state = {{}}
local _watchers = {{}}
local _config = {{}}
local _files = {{}}
local _layerTree = nil
local _layerRenderCount = 0
local _needsFrameTick = false
local _widgetTree = nil
local _widgetVisible = true
local _widgetTooltip = nil
local _panelTree = nil
local _panelClosedCount = 0
local _toggledPanels = {{}}
local _settingsOpened = false
local _outputs = {{
    {{ name = "eDP-1", x = 0, y = 0, width = 1920, height = 1080, scale = 1, focused = true }},
}}

local function makeNode(kind)
    return function(props, children)
        return {{ type = kind, props = props or {{}}, children = children or {{}} }}
    end
end

ui = {{
    column = makeNode("column"),
    row = makeNode("row"),
    scroll = makeNode("scroll"),
    box = makeNode("box"),
    label = makeNode("label"),
    glyph = makeNode("glyph"),
    image = makeNode("image"),
    button = makeNode("button"),
    progress = makeNode("progress"),
    separator = makeNode("separator"),
    spacer = makeNode("spacer"),
}}

layer = {{
    render = function(tree) _layerTree = tree; _layerRenderCount = _layerRenderCount + 1 end,
    setNeedsFrameTick = function(v) _needsFrameTick = v end,
    outputName = function() return "eDP-1" end,
}}

barWidget = {{
    render = function(tree) _widgetTree = tree end,
    setVisible = function(v) _widgetVisible = v end,
    setTooltip = function(rows) _widgetTooltip = rows end,
    clearTooltip = function() _widgetTooltip = nil end,
    isVertical = function() return false end,
}}

panel = {{
    render = function(tree) _panelTree = tree end,
    close = function() _panelClosedCount = _panelClosedCount + 1 end,
}}

noctalia = {{
    tr = function(k) return k end,
    nowMs = function() return 1796200000000 end,
    getConfig = function(k) return _config[k] end,
    getSetting = function(p)
        if p == "accessibility.ui_scale" then return 1 end
        return nil
    end,
    getenv = function() return "" end,
    outputs = function() return _outputs end,
    fileExists = function(p) return _files[p] ~= nil end,
    togglePanel = function(id) table.insert(_toggledPanels, id) end,
    openSettings = function() _settingsOpened = true end,
    layer = {{
        show = function() end,
        hide = function() end,
        configure = function() end,
    }},
    state = {{
        set = function(k, v)
            _state[k] = v
            if _watchers[k] then
                for _, cb in ipairs(_watchers[k]) do cb(v) end
            end
        end,
        get = function(k) return _state[k] end,
        watch = function(k, cb)
            _watchers[k] = _watchers[k] or {{}}
            table.insert(_watchers[k], cb)
        end,
    }},
}}

local function findButtons(node, out)
    out = out or {{}}
    if not node then return out end
    if (node.type == "button" or (node.props and node.props.onClick)) and node.props and node.props.key then
        out[node.props.key] = node.props
    end
    for _, c in ipairs(node.children or {{}}) do
        findButtons(c, out)
    end
    return out
end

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


class TestScreenToolkitUI(unittest.TestCase):
    def test_recording_region_and_pill_layers(self):
        out = run_ui_luajit(
            f"""
_state["screen_toolkit.region"] = {{ geometry = "500x300+100+200" }}
dofile({json.dumps(REGION_LUAU)})
assert(_layerTree ~= nil and #_layerTree.children == 5)
-- Middle row contains transparent hole pushed 2px outward on each side (504px)
assert(_layerTree.children[3].children[3].props.width == 504)
assert(_layerTree.children[3].children[3].props.height == 304)
assert(_layerTree.children[3].children[3].props.fill == "#00000000")
-- Left and right dim bands have explicit width and height
assert(_layerTree.children[3].children[1].props.height == 304)
assert(_layerTree.children[3].children[5].props.height == 304)

-- Clear region -> empty tree
noctalia.state.set("screen_toolkit.region", nil)
assert(#_layerTree.children == 0)

-- Pill overlay
_state["screen_toolkit.pill"] = {{
    visible = true,
    state = "replaying",
    mode = "area",
    geometry = "500x300+100+200",
    elapsedSec = 75,
    isMicMuted = true,
}}
dofile({json.dumps(PILL_LUAU)})
local btns = findButtons(_layerTree)
assert(btns["pill_move"] ~= nil and btns["pill_mic"] ~= nil and btns["pill_save_replay"] ~= nil and btns["pill_stop"] ~= nil)
btns["pill_move"].onClick()
assert(_state["screen_toolkit.command"].action == "cycle_pill_position")
btns["pill_mic"].onClick()
assert(_state["screen_toolkit.command"].action == "mic_toggle")
btns["pill_save_replay"].onClick()
assert(_state["screen_toolkit.command"].action == "record_replay_save")
btns["pill_stop"].onClick()
assert(_state["screen_toolkit.command"].action == "record_stop")
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_widget_visibility_and_clicks(self):
        out = run_ui_luajit(
            f"""
_config.hide_widget_when_idle = true
_state["screen_toolkit.state"] = {{ recordState = "idle", activity = "idle", history = {{}} }}
dofile({json.dumps(WIDGET_LUAU)})
assert(_widgetVisible == false)

onClick()
assert(_toggledPanels[#_toggledPanels] == "rigelyon/screen-toolkit:panel")

onMiddleClick()
assert(_state["screen_toolkit.command"].action == "screenshot_area")

noctalia.state.set("screen_toolkit.state", {{
    recordState = "recording",
    activity = "idle",
    elapsedSec = 12,
    recordMode = "area",
    history = {{}},
}})
assert(_widgetVisible == true)
assert(#_widgetTree.children == 1)
assert(_widgetTree.children[1].type == "glyph" and _widgetTree.children[1].props.color == "error")

local prevPanels = #_toggledPanels
onClick()
assert(#_toggledPanels == prevPanels + 1)
assert(_state["screen_toolkit.command"].action ~= "record_stop")
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_panel_actions_close_first_and_history_filters(self):
        out = run_ui_luajit(
            f"""
_files["/tmp/shot1.png"] = "PNG"
_state["screen_toolkit.state"] = {{
    recordState = "idle",
    activity = "idle",
    history = {{
        {{ id = "s1", kind = "screenshot", title = "Area Shot", path = "/tmp/shot1.png", saved = false, timeDisplay = "13:00" }},
        {{ id = "q1", kind = "qr", title = "https://noctalia.dev", text = "https://noctalia.dev", isUrl = true, timeDisplay = "13:01" }},
        {{ id = "o1", kind = "ocr", title = "OCR text", text = "Extracted OCR text", timeDisplay = "13:02" }},
    }},
}}
dofile({json.dumps(PANEL_LUAU)})
onOpen()
local btns = findButtons(_panelTree)
assert(btns["act_area"] ~= nil and btns["save_s1"] ~= nil and btns["url_q1"] ~= nil and btns["edit_o1"] ~= nil)

-- Quick action closes panel before issuing capture command with fromPanel flag
btns["act_area"].onClick()
assert(_panelClosedCount == 1)
assert(_state["screen_toolkit.command"].action == "screenshot_area")
assert(_state["screen_toolkit.command"].fromPanel == true)

-- History card actions
btns["save_s1"].onClick()
assert(_state["screen_toolkit.command"].action == "save_item" and _state["screen_toolkit.command"].id == "s1")

btns["url_q1"].onClick()
assert(_state["screen_toolkit.command"].action == "open_url_item" and _state["screen_toolkit.command"].id == "q1")

-- Filter to QR shows only q1
btns["flt_qr"].onClick()
local filteredBtns = findButtons(_panelTree)
assert(filteredBtns["url_q1"] ~= nil and filteredBtns["save_s1"] == nil)

filteredBtns["btn_settings"].onClick()
assert(_settingsOpened == true)
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_toast_overlay_preview_hover_pause_and_actions(self):
        out = run_ui_luajit(
            f"""
_files["/tmp/shot1.png"] = "PNG"
_state["screen_toolkit.toast"] = {{
    visible = true,
    revision = 1,
    durationMs = 7000,
    kind = "screenshot",
    title = "Screenshot Taken",
    body = "Copied to clipboard",
    imagePath = "/tmp/shot1.png",
    context = "ctx_1",
    actions = {{
        {{ id = "save", label = "Save", glyph = "device-floppy", variant = "primary" }},
        {{ id = "annotate", label = "Annotate", glyph = "pencil", variant = "outline" }},
    }},
}}
dofile({json.dumps(TOAST_LUAU)})
assert(_layerTree ~= nil and _needsFrameTick == true)

local imgNode = nil
local progNode = nil
local hoverFn = nil
local function walk(node)
    if node.props and node.props.onHover then hoverFn = node.props.onHover end
    if node.type == "image" then imgNode = node end
    if node.type == "progress" then progNode = node end
    for _, c in ipairs(node.children or {{}}) do walk(c) end
end
walk(_layerTree)
assert(imgNode ~= nil and imgNode.props.path == "/tmp/shot1.png")
assert(progNode ~= nil and math.abs(progNode.props.progress - 1.0) < 0.01)

-- Steady sub-step ticks (<50ms) do not rebuild ui.image tree unnecessarily
local beforeSteadyRenders = _layerRenderCount
onFrameTick(10)
assert(_layerRenderCount == beforeSteadyRenders)

onFrameTick(3490)
walk(_layerTree)
assert(math.abs(progNode.props.progress - 0.5) < 0.01)

-- Hover pauses countdown
hoverFn("true", "toast_card")
onFrameTick(2000)
walk(_layerTree)
assert(math.abs(progNode.props.progress - 0.5) < 0.01)

-- Clicking action dispatches toast_action immediately
local btns = findButtons(_layerTree)
assert(btns["toast_act_1_save"] ~= nil and btns["toast_close"] ~= nil)
btns["toast_act_1_save"].onClick()
assert(_state["screen_toolkit.command"].action == "toast_action")
assert(_state["screen_toolkit.command"].actionId == "save")
assert(_state["screen_toolkit.command"].context == "ctx_1")

-- Unhover and finish countdown dispatches toast_dismiss immediately
hoverFn("false", "toast_card")
onFrameTick(3600)
assert(_state["screen_toolkit.command"].action == "toast_dismiss")
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_recording_bar_widget_visibility_and_controls(self):
        out = run_ui_luajit(
            f"""
_state["screen_toolkit.state"] = {{ recordState = "idle", activity = "idle", elapsedSec = 0, isMicMuted = false }}
dofile({json.dumps(RECORD_WIDGET_LUAU)})
assert(_widgetVisible == false)
assert(_widgetTree.type == "box" and _widgetTree.props.width == 0)

-- Recording active -> widget visible with mic toggle, area size, and stop button (no save replay)
_state["screen_toolkit.state"] = {{
    recordState = "recording",
    recordMode = "area",
    recordGeometry = "640x360+100+200",
    elapsedSec = 12,
    isMicMuted = true,
}}
for _, cb in ipairs(_watchers["screen_toolkit.state"]) do cb(_state["screen_toolkit.state"]) end
assert(_widgetVisible == true)
local btns = findButtons(_widgetTree)
assert(btns["bar_rec_mic"] ~= nil and btns["bar_rec_stop"] ~= nil and btns["bar_rec_save_replay"] == nil)
assert(btns["bar_rec_stop"].radius == 11 and btns["bar_rec_stop"].fill == "error" and btns["bar_rec_stop"].opacity == nil)
assert(btns["bar_rec_mic"].fill == "surface_container" and btns["bar_rec_mic"].opacity == nil)
btns["bar_rec_mic"].onClick()
assert(_state["screen_toolkit.command"].action == "mic_toggle")
btns["bar_rec_stop"].onClick()
assert(_state["screen_toolkit.command"].action == "record_stop")

-- Replaying -> Save Replay button appears and dispatches record_replay_save
_state["screen_toolkit.state"] = {{
    recordState = "replaying",
    recordMode = "fullscreen",
    elapsedSec = 45,
    isMicMuted = false,
}}
for _, cb in ipairs(_watchers["screen_toolkit.state"]) do cb(_state["screen_toolkit.state"]) end
local replayBtns = findButtons(_widgetTree)
assert(replayBtns["bar_rec_save_replay"] ~= nil)
replayBtns["bar_rec_save_replay"].onClick()
assert(_state["screen_toolkit.command"].action == "record_replay_save")

-- Back to idle -> widget hides automatically
_state["screen_toolkit.state"] = {{ recordState = "idle", activity = "idle" }}
for _, cb in ipairs(_watchers["screen_toolkit.state"]) do cb(_state["screen_toolkit.state"]) end
assert(_widgetVisible == false and _widgetTooltip == nil)
print("OK")
"""
        )
        self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
