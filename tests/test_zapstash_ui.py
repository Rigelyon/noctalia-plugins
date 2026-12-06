import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
WIDGET_LUAU = os.path.join(REPO_ROOT, "zapstash", "widget.luau")
COMPONENTS_LUAU = os.path.join(REPO_ROOT, "zapstash", "components.luau")
PANEL_LUAU = os.path.join(REPO_ROOT, "zapstash", "panel.luau")


def run_ui_scenario(entry_path: str, lua_body: str, is_panel: bool = False):
    preload = ""
    if is_panel:
        preload = f"""
package.preload["./components.luau"] = function()
    return dofile({json.dumps(COMPONENTS_LUAU)})
end
"""
    harness = f"""
{preload}
local _state = {{}}
local _watchers = {{}}
local _config = {{
    hide_when_empty = true,
    show_unread_count = true,
}}
local _widgetState = {{
    glyph = nil,
    text = nil,
    visible = nil,
    tooltip = nil,
    glyphColor = nil,
}}
local _toggledPanels = {{}}
local _copied = {{}}
local _lastTree = nil
local _runCalls = {{}}

local function makeNode(kind)
    return function(props, children)
        return {{
            type = kind,
            props = props or {{}},
            children = children or {{}},
        }}
    end
end

ui = {{
    column = makeNode("column"),
    row = makeNode("row"),
    scroll = makeNode("scroll"),
    box = makeNode("box"),
    label = makeNode("label"),
    glyph = makeNode("glyph"),
    separator = makeNode("separator"),
    spacer = makeNode("spacer"),
    button = makeNode("button"),
    input = makeNode("input"),
}}

barWidget = {{
    setGlyph = function(g) _widgetState.glyph = g end,
    setText = function(t) _widgetState.text = t end,
    setVisible = function(v) _widgetState.visible = v end,
    setTooltip = function(t) _widgetState.tooltip = t end,
    setGlyphColor = function(c, _) _widgetState.glyphColor = c end,
}}

panel = {{
    render = function(tree) _lastTree = tree end,
    close = function() end,
}}

noctalia = {{
    nowMs = function() return 1796107000000 end,
    formatTime = function(fmt, sec) return "14:00" end,
    togglePanel = function(id) table.insert(_toggledPanels, id) end,
    copyToClipboard = function(txt, mime)
        table.insert(_copied, {{ text = txt, mime = mime }})
        return true
    end,
    runAsync = function(...) table.insert(_runCalls, "runAsync"); return true end,
    getConfig = function(k) return _config[k] end,
    tr = function(k) return k end,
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

local function findNodes(node, pred, out)
    out = out or {{}}
    if type(node) ~= "table" then return out end
    if pred(node) then table.insert(out, node) end
    if type(node.children) == "table" then
        for _, child in ipairs(node.children) do
            findNodes(child, pred, out)
        end
    end
    return out
end

dofile({json.dumps(entry_path)})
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
        raise AssertionError(
            f"luajit exited with {proc.returncode}\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc.stdout.strip()


class TestZapstashUI(unittest.TestCase):
    def test_widget_respects_hide_when_empty_and_show_unread_count_false(self):
        out = run_ui_scenario(
            WIDGET_LUAU,
            """
-- Initially totalUnread is 0 and hide_when_empty = true -> hidden
assert(_widgetState.visible == false)

-- With unread > 0 and show_unread_count = true -> visible with count
noctalia.state.set("zapstash.state", {
    totalUnread = 3,
    threads = {
        { id = "Alice", title = "Alice", lastPreview = "Secret message", unreadCount = 3 },
    },
    listenerStatus = "listening",
})
assert(_widgetState.visible == true)
assert(_widgetState.text == "3")
assert(_widgetState.glyph == "message-circle")

-- Tooltip must NOT contain message content or sender names
for _, row in ipairs(_widgetState.tooltip) do
    assert(string.find(tostring(row.value), "Secret", 1, true) == nil)
    assert(string.find(tostring(row.value), "Alice", 1, true) == nil)
end

-- When show_unread_count = false -> visible icon ONLY, no number in text
_config.show_unread_count = false
update()
assert(_widgetState.visible == true)
assert(_widgetState.text == "")

-- Clicking toggles the panel
onClick()
assert(#_toggledPanels == 1)
assert(_toggledPanels[1] == "rigelyon/zapstash:panel")
print("OK")
""",
            is_panel=False,
        )
        self.assertEqual(out, "OK")

    def test_panel_inbox_thread_drilldown_copy_and_no_zapfast_launch(self):
        out = run_ui_scenario(
            PANEL_LUAU,
            """
noctalia.state.set("zapstash.state", {
    totalUnread = 2,
    listenerStatus = "listening",
    ignored = { ["Noisy Group"] = true },
    threads = {
        {
            id = "Alice",
            title = "Alice",
            unreadCount = 2,
            lastMessageAtMs = 1796107000000,
            lastPreview = "See you soon",
            messages = {
                { id = "m1", summary = "Alice", body = "Hi", timestampMs = 1796106990000 },
                { id = "m2", summary = "Alice", body = "See you soon", timestampMs = 1796107000000 },
            },
        },
        {
            id = "Bob",
            title = "Bob",
            unreadCount = 0,
            lastMessageAtMs = 1796106000000,
            lastPreview = "Old msg",
            messages = {
                { id = "m3", summary = "Bob", body = "Old msg", timestampMs = 1796106000000 },
            },
        },
    },
})

onOpen()
assert(_lastTree ~= nil)

-- Find Alice thread row and click it -> opens detail and dispatches mark_read
local aliceRows = findNodes(_lastTree, function(n)
    return n.type == "row" and n.props and n.props.key == "thread_Alice"
end)
assert(#aliceRows == 1)
aliceRows[1].props.onClick()

local cmd = noctalia.state.get("zapstash.command")
assert(cmd ~= nil)
assert(cmd.action == "mark_read")
assert(cmd.threadId == "Alice")

-- Detail view shows message cards with Copy buttons; clicking Copy copies message text
local copyBtns = findNodes(_lastTree, function(n)
    return n.type == "button" and n.props and n.props.key == "copy_m2"
end)
assert(#copyBtns == 1)
copyBtns[1].props.onClick()
assert(#_copied == 1)
assert(_copied[1].text == "See you soon")

-- Verify pure read-only: no runAsync calls ever occurred
assert(#_runCalls == 0)
print("OK")
""",
            is_panel=True,
        )
        self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
