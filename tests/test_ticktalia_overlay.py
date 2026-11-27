import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OVERLAY_LUAU = os.path.join(REPO_ROOT, "ticktalia", "overlay.luau")


def run_overlay_luajit(lua_code: str):
    harness = f"""
local _state = {{}}
local _watchers = {{}}
local _toggledPanels = {{}}
local _layerCalls = {{}}
local _lastLayerTree = nil
local _needsFrameTick = false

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
    button = makeNode("button"),
    progress = makeNode("progress"),
    separator = makeNode("separator"),
    spacer = makeNode("spacer"),
}}

layer = {{
    render = function(tree) _lastLayerTree = tree end,
    setNeedsFrameTick = function(v) _needsFrameTick = v end,
    outputName = function() return "eDP-1" end,
}}

noctalia = {{
    log = function() end,
    nowMs = function() return 1795800000000 end,
    tr = function(k) return k end,
    togglePanel = function(id) table.insert(_toggledPanels, id) end,
    layer = {{
        show = function(id) table.insert(_layerCalls, {{ op = "show", id = id }}) end,
        hide = function(id) table.insert(_layerCalls, {{ op = "hide", id = id }}) end,
        configure = function(id, props) table.insert(_layerCalls, {{ op = "configure", id = id, props = props }}) end,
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

{lua_code}
"""
    proc = subprocess.run(
        ["/usr/bin/luajit", "-e", harness],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(
            f"luajit exited with {proc.returncode}:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc.stdout.strip()


class TestTicktaliaOverlay(unittest.TestCase):
    def test_overlay_renders_cards_pauses_on_hover_and_handles_actions(self):
        out = run_overlay_luajit(
            f"""
_state["ticktalia.overlay"] = {{
    visible = true,
    position = "top_right",
    durationMs = 12000,
    revision = 1,
    overflowCount = 0,
    items = {{
        {{
            id = "t1",
            projectId = "p1",
            projectName = "Work",
            projectColor = "#0d9488",
            title = "Deploy build",
            notePreview = "Check staging first",
            dueDisplay = "14:00",
            isAllDay = false,
            priority = 5,
            bucket = "today",
            subtaskDone = 1,
            subtaskTotal = 3,
            triggerKey = "t1:123",
        }},
    }},
}}
dofile({json.dumps(OVERLAY_LUAU)})
assert(_lastLayerTree ~= nil, "overlay must render")
assert(_needsFrameTick == true, "overlay with durationMs > 0 needs frame tick")

local buttons = {{}}
local hoverHandler = nil
local progressVal = nil
local function walk(node)
    if node.props and node.props.onHover then hoverHandler = node.props.onHover end
    if node.type == "progress" then progressVal = node.props.progress end
    if node.type == "button" and node.props.key then buttons[node.props.key] = node.props end
    for _, c in ipairs(node.children or {{}}) do walk(c) end
end
walk(_lastLayerTree)
print(string.format("%.2f", progressVal))

onFrameTick(6000)
walk(_lastLayerTree)
print(string.format("%.2f", progressVal))

hoverHandler("true", "overlay_card")
onFrameTick(5000)
walk(_lastLayerTree)
print(string.format("%.2f", progressVal))

buttons["ov_snooze_t1"].onClick()
print(_state["ticktalia.command"].action, _state["ticktalia.command"].taskId, _state["ticktalia.command"].minutes)

buttons["ov_done_t1"].onClick()
print(_state["ticktalia.command"].action, _state["ticktalia.command"].projectId, _state["ticktalia.command"].taskId)

hoverHandler("false", "overlay_card")
onFrameTick(6000)
print(_state["ticktalia.command"].action)
"""
        )
        lines = out.splitlines()
        self.assertEqual(lines[0], "1.00")
        self.assertEqual(lines[1], "0.50")
        self.assertEqual(lines[2], "0.50")
        self.assertEqual(lines[3], "snooze\tt1\t15")
        self.assertEqual(lines[4], "complete\tp1\tt1")
        self.assertEqual(lines[5], "dismiss_overlay")


if __name__ == "__main__":
    unittest.main()
