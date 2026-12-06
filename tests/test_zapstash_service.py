import json
import os
import subprocess
import tempfile
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
STORAGE_LUAU = os.path.join(REPO_ROOT, "zapstash", "storage.luau")
SERVICE_LUAU = os.path.join(REPO_ROOT, "zapstash", "service.luau")


def run_service_scenario(lua_body: str, data_dir: str):
    harness = f"""
package.preload["./storage.luau"] = function()
    return dofile({json.dumps(STORAGE_LUAU)})
end

local _state = {{}}
local _watchers = {{}}
local _config = {{
    app_filter = "zapfast",
    max_messages_per_thread = 50,
    hide_when_empty = true,
    show_unread_count = true,
}}
local _files = {{}}
local _logs = {{}}
local _streamCmds = {{}}
local _streamHandlers = {{}}
local _processMatched = false
local _nowMs = 1796107000000

local function skipWs(s, pos)
    while pos <= #s do
        local c = string.sub(s, pos, pos)
        if c ~= " " and c ~= "\\t" and c ~= "\\r" and c ~= "\\n" then break end
        pos = pos + 1
    end
    return pos
end

local decodeVal
local function decodeStr(s, pos)
    pos = pos + 1
    local out = {{}}
    while pos <= #s do
        local c = string.sub(s, pos, pos)
        if c == '"' then return table.concat(out), pos + 1
        elseif c == "\\\\" then
            local n = string.sub(s, pos + 1, pos + 1)
            if n == "n" then table.insert(out, "\\n")
            elseif n == "r" then table.insert(out, "\\r")
            elseif n == "t" then table.insert(out, "\\t")
            else table.insert(out, n) end
            pos = pos + 2
        else
            table.insert(out, c)
            pos = pos + 1
        end
    end
    return nil, pos
end

local function decodeArr(s, pos)
    pos = skipWs(s, pos + 1)
    local res = {{}}
    if string.sub(s, pos, pos) == "]" then return res, pos + 1 end
    while pos <= #s do
        local v
        v, pos = decodeVal(s, pos)
        table.insert(res, v)
        pos = skipWs(s, pos)
        local c = string.sub(s, pos, pos)
        if c == "]" then return res, pos + 1 end
        pos = skipWs(s, pos + 1)
    end
    return res, pos
end

local function decodeObj(s, pos)
    pos = skipWs(s, pos + 1)
    local res = {{}}
    if string.sub(s, pos, pos) == "}}" then return res, pos + 1 end
    while pos <= #s do
        local k
        k, pos = decodeStr(s, pos)
        pos = skipWs(s, pos)
        pos = skipWs(s, pos + 1)
        local v
        v, pos = decodeVal(s, pos)
        res[k] = v
        pos = skipWs(s, pos)
        local c = string.sub(s, pos, pos)
        if c == "}}" then return res, pos + 1 end
        pos = skipWs(s, pos + 1)
    end
    return res, pos
end

decodeVal = function(s, pos)
    pos = skipWs(s, pos)
    local c = string.sub(s, pos, pos)
    if c == '"' then return decodeStr(s, pos)
    elseif c == "{{" then return decodeObj(s, pos)
    elseif c == "[" then return decodeArr(s, pos)
    elseif string.sub(s, pos, pos + 3) == "true" then return true, pos + 4
    elseif string.sub(s, pos, pos + 4) == "false" then return false, pos + 5
    elseif string.sub(s, pos, pos + 3) == "null" then return nil, pos + 4
    else
        local numStr = string.match(s, "^%-?%d+%.?%d*", pos)
        return tonumber(numStr), pos + #numStr
    end
end

local function jsonEncode(val)
    local t = type(val)
    if t == "nil" then return "null"
    elseif t == "boolean" then return val and "true" or "false"
    elseif t == "number" then return tostring(val)
    elseif t == "string" then return string.format("%q", val)
    elseif t == "table" then
        if #val > 0 then
            local parts = {{}}
            for i = 1, #val do table.insert(parts, jsonEncode(val[i])) end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {{}}
            for k, v in pairs(val) do
                table.insert(parts, jsonEncode(tostring(k)) .. ":" .. jsonEncode(v))
            end
            return "{{" .. table.concat(parts, ",") .. "}}"
        end
    end
    return "null"
end

noctalia = {{
    log = function(msg) table.insert(_logs, msg) end,
    nowMs = function() return _nowMs end,
    setUpdateInterval = function(_) end,
    pluginDir = function() return {json.dumps(os.path.join(REPO_ROOT, "zapstash"))} end,
    pluginDataDir = function() return {json.dumps(data_dir)} end,
    getConfig = function(k) return _config[k] end,
    fileExists = function(p) return _files[p] ~= nil end,
    readFile = function(p) return _files[p], (_files[p] and nil or "missing") end,
    writeFile = function(p, c) _files[p] = c; return true end,
    mkdirAll = function(_) return true end,
    runStream = function(cmd, onLine)
        table.insert(_streamCmds, cmd)
        table.insert(_streamHandlers, onLine)
        return true
    end,
    processMatches = function(cb, ...)
        cb(_processMatched)
        return true
    end,
    string = {{
        trim = function(s) return (string.gsub(s or "", "^%s*(.-)%s*$", "%1")) end,
    }},
    json = {{
        decode = function(str)
            local ok, v = pcall(function()
                local res, _ = decodeVal(str, 1)
                return res
            end)
            if ok then return v, nil end
            return nil, "decode error"
        end,
        encode = function(val, _) return jsonEncode(val), nil end,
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

dofile({json.dumps(SERVICE_LUAU)})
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


class TestZapstashService(unittest.TestCase):
    def test_service_streams_filters_persists_and_handles_commands(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                """
assert(#_streamCmds == 1)
assert(string.find(_streamCmds[1], "dbus_listener.py", 1, true) ~= nil)
-- Calling onEnable() after module load must not spawn a duplicate listener
onEnable()
assert(#_streamCmds == 1)

local handler = _streamHandlers[1]
handler('{"_status":"listening","backend":"gio"}')
local st = noctalia.state.get("zapstash.state")
assert(st.listenerStatus == "listening")

-- Non-matching notification is ignored
handler('{"app_name":"Slack","app_icon":"slack","summary":"Boss","body":"Ping","hints":{},"timestamp_ms":1796107001000}')
st = noctalia.state.get("zapstash.state")
assert(#st.threads == 0)
assert(st.totalUnread == 0)

-- Matching ZapFast notification via desktop-entry hint is stored
handler('{"app_name":"Other","app_icon":"","summary":"Alice","body":"Halo","hints":{"desktop-entry":"zapfast"},"timestamp_ms":1796107002000}')
st = noctalia.state.get("zapstash.state")
assert(#st.threads == 1)
assert(st.threads[1].id == "Alice")
assert(st.totalUnread == 1)
assert(_files[noctalia.pluginDataDir() .. "/inbox.json"] ~= nil)

-- Mark read via command channel
noctalia.state.set("zapstash.command", { action = "mark_read", threadId = "Alice", seq = 1 })
st = noctalia.state.get("zapstash.state")
assert(st.totalUnread == 0)

-- Mark unread via command channel
noctalia.state.set("zapstash.command", { action = "mark_unread", threadId = "Alice", seq = 2 })
st = noctalia.state.get("zapstash.state")
assert(st.totalUnread == 1)

-- Ignore thread clears unread and blocks subsequent messages
noctalia.state.set("zapstash.command", { action = "toggle_ignore", threadId = "Alice", ignored = true, seq = 3 })
st = noctalia.state.get("zapstash.state")
assert(st.totalUnread == 0)
assert(st.ignored["Alice"] == true)

handler('{"app_name":"ZapFast","app_icon":"zapfast","summary":"Alice","body":"More","hints":{},"timestamp_ms":1796107005000}')
st = noctalia.state.get("zapstash.state")
assert(st.totalUnread == 0)
assert(#st.threads[1].messages == 1)

print("OK")
""",
                tmpdir,
            )
            self.assertEqual(out, "OK")

    def test_service_handles_listener_error_and_restarts_when_process_missing(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                """
local handler = _streamHandlers[1]
handler("zapstash: dbus listener error: boom")
local st = noctalia.state.get("zapstash.state")
assert(st.listenerStatus == "error")
assert(string.find(st.lastError, "boom", 1, true) ~= nil)

-- Simulate periodic update finding no running listener after backoff elapsed
_processMatched = false
_nowMs = _nowMs + 5000
update()
assert(#_streamCmds == 2)
print("OK")
""",
                tmpdir,
            )
            self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
