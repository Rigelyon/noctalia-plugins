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
local _config = {{}}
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
    select = makeNode("select"),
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
    getConfig = function(k) return _config[k] end,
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
    def test_widget_icon_only_by_default_and_shows_count_when_enabled(self):
        out = run_ui_luajit(
            f"""
local function countLabels(node)
    local found = {{}}
    local function walk(n)
        if n.type == "label" then table.insert(found, n.props.text) end
        for _, c in ipairs(n.children or {{}}) do walk(c) end
    end
    walk(node)
    return found
end

_config.show_count_in_bar = false
_state["ticktalia.state"] = {{
    status = "ready",
    showCountInBar = false,
    lastSyncDisplay = "12:00",
    counts = {{ overdue = 2, today = 3, upcoming = 4, total = 9 }},
    tasks = {{}},
}}
dofile({json.dumps(WIDGET_LUAU)})
assert(_lastBarTree ~= nil, "widget must render tree")
assert(_lastBarTooltip ~= nil, "widget must set tooltip")
local labelsHidden = countLabels(_lastBarTree)
print(#labelsHidden)

_config.show_count_in_bar = true
noctalia.state.set("ticktalia.state", {{
    status = "ready",
    showCountInBar = true,
    lastSyncDisplay = "12:01",
    counts = {{ overdue = 2, today = 3, upcoming = 4, total = 9 }},
    tasks = {{}},
}})
local labelsShown = countLabels(_lastBarTree)
print(#labelsShown, labelsShown[1])

onClick()
onRightClick()
print(_toggledPanels[1], _state["ticktalia.command"].action)
"""
        )
        lines = out.splitlines()
        self.assertEqual(lines[0], "0")
        self.assertEqual(lines[1], "1\t5")
        self.assertEqual(lines[2], "rigelyon/ticktalia:panel\tsync")

    def test_panel_focus_filter_project_dropdown_expand_and_complete(self):
        out = run_ui_luajit(
            f"""
_state["ticktalia.state"] = {{
    status = "ready",
    lastSyncDisplay = "12:00",
    counts = {{ focus = 2, overdue = 1, today = 1, upcoming = 2, total = 4 }},
    projects = {{
        {{ id = "inbox", name = "Inbox", color = "", count = 1 }},
        {{ id = "p1", name = "Work", color = "#0d9488", count = 3 }},
    }},
    tasks = {{
        {{
            id = "t1", projectId = "p1", projectName = "Work", projectColor = "#0d9488",
            title = "Overdue Task", note = "Full multiline note here", notePreview = "Full multiline note here",
            dueDisplay = "09:00", priority = 5, bucket = "overdue", inFocus = true,
            hasReminders = true, tags = {{ "urgent" }},
            items = {{ {{ id = "s1", title = "Subtask A", completed = true }}, {{ id = "s2", title = "Subtask B", completed = false }} }},
            subtaskDone = 1, subtaskTotal = 2,
        }},
        {{
            id = "t2", projectId = "inbox", projectName = "Inbox", projectColor = "",
            title = "Today Task", note = "", notePreview = "",
            dueDisplay = "17:00", priority = 3, bucket = "today", inFocus = true,
            hasReminders = false, tags = {{}}, items = {{}}, subtaskDone = 0, subtaskTotal = 0,
        }},
        {{
            id = "t3", projectId = "p1", projectName = "Work", projectColor = "#0d9488",
            title = "Next Month", note = "", notePreview = "",
            dueDisplay = "Dec 28", priority = 0, bucket = "upcoming", inFocus = false,
            hasReminders = false, tags = {{}}, items = {{}}, subtaskDone = 0, subtaskTotal = 0,
        }},
        {{
            id = "t4", projectId = "p1", projectName = "Work", projectColor = "#0d9488",
            title = "Someday Backlog", note = "", notePreview = "",
            dueDisplay = "", priority = 0, bucket = "nodate", inFocus = false,
            hasReminders = false, tags = {{}}, items = {{}}, subtaskDone = 0, subtaskTotal = 0,
        }},
    }},
}}
dofile({json.dumps(PANEL_LUAU)})
onOpen()

local function inspectTree(tree)
    local taskKeys = {{}}
    local labels = {{}}
    local buttons = {{}}
    local clickables = {{}}
    local selectNode = nil
    local validAlign = {{ start = true, center = true, stretch = true }}
    validAlign["end"] = true
    local function walk(node)
        if node.props and node.props.align then
            assert(validAlign[node.props.align], "invalid align: " .. tostring(node.props.align))
        end
        if node.type == "row" and node.props and node.props.key and node.props.key:match("^task_") then
            table.insert(taskKeys, node.props.key)
            for _, c in ipairs(node.children or {{}}) do
                if c.type == "column" and c.props and c.props.onClick then
                    clickables[node.props.key] = c.props.onClick
                end
            end
        end
        if node.type == "label" and node.props.text then
            table.insert(labels, node.props.text)
        end
        if node.type == "button" and node.props.key then
            buttons[node.props.key] = node.props
        end
        if node.type == "select" and node.props.key == "project_filter" then
            selectNode = node.props
        end
        for _, c in ipairs(node.children or {{}}) do walk(c) end
    end
    walk(tree)
    return taskKeys, labels, buttons, clickables, selectNode
end

-- 1. Default view is Focus (7 days): only t1 and t2 visible
local tk1, _, btns1, clicks1, sel1 = inspectTree(_lastPanelTree)
print(#tk1, tk1[1], tk1[2])

-- 2. Click task t1 body to expand -> checklist items appear
clicks1["task_t1"]()
local _, lblsExpanded, _, _, _ = inspectTree(_lastPanelTree)
local hasSubtaskB = false
for _, l in ipairs(lblsExpanded) do
    if l == "Subtask B" then hasSubtaskB = true end
end
print(tostring(hasSubtaskB))

-- 3. Switch KPI filter to All -> all 4 tasks visible
-- Find kpi_all onClick
local function findKeyClick(node, k)
    if node.props and node.props.key == k then return node.props.onClick end
    for _, c in ipairs(node.children or {{}}) do
        local res = findKeyClick(c, k)
        if res then return res end
    end
end
findKeyClick(_lastPanelTree, "kpi_all")()
local tkAll, _, _, _, selAll = inspectTree(_lastPanelTree)
print(#tkAll)

-- 4. Filter by project Inbox (index "1") -> only 1 task (t2)
selAll.onChange("1")
local tkInbox, _, _, _, _ = inspectTree(_lastPanelTree)
print(#tkInbox, tkInbox[1])

-- 5. Complete task t1
btns1["done_t1"].onClick()
print(_state["ticktalia.command"].action, _state["ticktalia.command"].projectId, _state["ticktalia.command"].taskId)
"""
        )
        lines = out.splitlines()
        self.assertEqual(lines[0], "2\ttask_t1\ttask_t2")
        self.assertEqual(lines[1], "true")
        self.assertEqual(lines[2], "4")
        self.assertEqual(lines[3], "1\ttask_t2")
        self.assertEqual(lines[4], "complete\tp1\tt1")


if __name__ == "__main__":
    unittest.main()
