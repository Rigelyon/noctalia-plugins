import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
WIDGET_LUAU = os.path.join(REPO_ROOT, "ticktalia", "widget.luau")
PANEL_LUAU = os.path.join(REPO_ROOT, "ticktalia", "panel.luau")


def run_ui_luajit(lua_code: str):
    harness = f"""
local _state = {{}}
local _watchers = {{}}
local _toggledPanels = {{}}
local _settingsOpened = 0
local _lastBarTree = nil
local _lastBarTooltip = nil
local _lastPanelTree = nil
local _isVertical = false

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
    separator = makeNode("separator"),
    spacer = makeNode("spacer"),
}}

barWidget = {{
    isVertical = function() return _isVertical end,
    render = function(tree) _lastBarTree = tree end,
    setTooltip = function(t) _lastBarTooltip = t end,
}}

panel = {{
    render = function(tree) _lastPanelTree = tree end,
    close = function() end,
}}

noctalia = {{
    log = function() end,
    nowMs = function() return 1795800000000 end,
    tr = function(k) return k end,
    togglePanel = function(id) table.insert(_toggledPanels, id) end,
    openSettings = function() _settingsOpened = _settingsOpened + 1 end,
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


class TestTicktaliaUI(unittest.TestCase):
    def test_widget_renders_counts_tooltip_and_handles_clicks(self):
        out = run_ui_luajit(
            f"""
_state["ticktalia.state"] = {{
    status = "ready",
    lastSyncDisplay = "12:00",
    counts = {{ overdue = 2, today = 3, upcoming = 4, total = 9 }},
    tasks = {{}},
}}
dofile({json.dumps(WIDGET_LUAU)})
assert(_lastBarTree ~= nil, "widget must render tree")
assert(_lastBarTooltip ~= nil, "widget must set tooltip")

-- Find label text in bar tree
local labelText = nil
local function walk(node)
    if node.type == "label" then labelText = node.props.text end
    for _, c in ipairs(node.children or {{}}) do walk(c) end
end
walk(_lastBarTree)
print(labelText)

onClick()
onRightClick()
print(_toggledPanels[1], _state["ticktalia.command"].action)
"""
        )
        lines = out.splitlines()
        self.assertEqual(lines[0], "5")
        self.assertEqual(lines[1], "rigelyon/ticktalia:panel\tsync")

    def test_panel_renders_grouped_tasks_filters_and_complete_command(self):
        out = run_ui_luajit(
            f"""
_state["ticktalia.state"] = {{
    status = "ready",
    lastSyncDisplay = "12:00",
    counts = {{ overdue = 1, today = 1, upcoming = 1, total = 3 }},
    tasks = {{
        {{ id = "t1", projectId = "p1", projectName = "Work", title = "Overdue Task", note = "Check logs", dueDisplay = "09:00", priority = 5, bucket = "overdue", hasReminders = true }},
        {{ id = "t2", projectId = "inbox", projectName = "Inbox", title = "Today Task", note = "", dueDisplay = "17:00", priority = 3, bucket = "today", hasReminders = false }},
        {{ id = "t3", projectId = "p1", projectName = "Work", title = "Next Week", note = "", dueDisplay = "Dec 01", priority = 0, bucket = "upcoming", hasReminders = false }},
    }},
}}
dofile({json.dumps(PANEL_LUAU)})
onOpen()
assert(_lastPanelTree ~= nil, "panel must render on open")

local labels = {{}}
local buttons = {{}}
local validAlign = {{ start = true, center = true, end_ = true, stretch = true }}
validAlign["end"] = true
local function walk(node)
    if node.props and node.props.align then
        assert(validAlign[node.props.align], "invalid align: " .. tostring(node.props.align))
    end
    if node.type == "label" and node.props.text then
        table.insert(labels, node.props.text)
    end
    if node.type == "button" and node.props.key then
        buttons[node.props.key] = node.props
    end
    for _, c in ipairs(node.children or {{}}) do walk(c) end
end
walk(_lastPanelTree)

assert(buttons["done_t1"] ~= nil, "missing complete button for t1")
buttons["done_t1"].onClick()
print(_state["ticktalia.command"].action, _state["ticktalia.command"].projectId, _state["ticktalia.command"].taskId)
"""
        )
        self.assertEqual(out, "complete\tp1\tt1")


if __name__ == "__main__":
    unittest.main()
