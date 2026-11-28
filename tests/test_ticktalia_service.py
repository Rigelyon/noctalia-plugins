import json
import os
import subprocess
import tempfile
import unittest
from datetime import datetime, timezone, timedelta

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PARSER_LUAU = os.path.join(REPO_ROOT, "ticktalia", "parser.luau")
SCHEDULER_LUAU = os.path.join(REPO_ROOT, "ticktalia", "scheduler.luau")
SERVICE_LUAU = os.path.join(REPO_ROOT, "ticktalia", "service.luau")


def run_service_scenario(lua_body: str, data_dir: str):
    harness = f"""
local json = {{}}
-- Minimal test harness mocks + json helper using python-generated JSON payloads
package.preload["./parser.luau"] = function()
    return dofile({json.dumps(PARSER_LUAU)})
end
package.preload["./scheduler.luau"] = function()
    return dofile({json.dumps(SCHEDULER_LUAU)})
end

local _state = {{}}
local _watchers = {{}}
local _config = {{
    api_token = "",
    poll_interval_seconds = 300,
    include_inbox = true,
    inbox_project_id = "",
    notify_overdue_on_startup = false,
}}
local _files = {{}}
local _logs = {{}}
local _notifications = {{}}
local _errors = {{}}
local _toggledPanels = {{}}
local _httpCalls = {{}}
local _layerCalls = {{}}
local _soundLoads = {{}}
local _soundPlays = {{}}
local _soundLoadOk = true
local _existingFiles = {{}}
local _runAsyncCalls = {{}}
local _dndStatus = "off"
local _shellSettings = {{
    ["audio.enable_sounds"] = true,
    ["audio.enable_notification_sounds"] = true,
    ["audio.sound_theme"] = "freedesktop",
    ["notification.position"] = "top_right",
    ["notification.offset_x"] = 20,
    ["notification.offset_y"] = 8,
    ["notification.layer"] = "top",
}}
local _httpResponder = function(req)
    return {{ ok = true, status = 200, body = "[]" }}
end
local _nowSec = 1795800000

-- Simple recursive JSON encoder/decoder for test harness
local function jsonEncode(val)
    local t = type(val)
    if t == "nil" then return "null"
    elseif t == "boolean" then return val and "true" or "false"
    elseif t == "number" then return tostring(val)
    elseif t == "string" then
        return string.format("%q", val)
    elseif t == "table" then
        local isArr = (#val > 0)
        if isArr then
            local parts = {{}}
            for i = 1, #val do
                table.insert(parts, jsonEncode(val[i]))
            end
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

-- Minimal recursive-descent JSON decoder for test harness
local function jsonDecode(str)
    if type(str) ~= "string" or str == "" then return nil, "empty" end
    local idx = 1
    local len = #str
    local function skipWs()
        while idx <= len do
            local c = str:sub(idx, idx)
            if c == " " or c == "\\t" or c == "\\n" or c == "\\r" then
                idx = idx + 1
            else
                break
            end
        end
    end
    local parseVal
    local function parseStr()
        idx = idx + 1
        local out = {{}}
        while idx <= len do
            local c = str:sub(idx, idx)
            if c == '"' then
                idx = idx + 1
                return table.concat(out)
            elseif c == "\\\\" then
                idx = idx + 1
                local esc = str:sub(idx, idx)
                local map = {{ n = "\\n", r = "\\r", t = "\\t", ['"'] = '"', ['\\\\'] = '\\\\', ['/'] = '/' }}
                table.insert(out, map[esc] or esc)
                idx = idx + 1
            else
                table.insert(out, c)
                idx = idx + 1
            end
        end
        error("unterminated string")
    end
    local function parseArr()
        idx = idx + 1
        local arr = {{}}
        skipWs()
        if str:sub(idx, idx) == "]" then idx = idx + 1; return arr end
        while true do
            table.insert(arr, parseVal())
            skipWs()
            local c = str:sub(idx, idx)
            if c == "]" then idx = idx + 1; return arr end
            if c ~= "," then error("expected , or ]") end
            idx = idx + 1
        end
    end
    local function parseObj()
        idx = idx + 1
        local obj = {{}}
        skipWs()
        if str:sub(idx, idx) == "}}" then idx = idx + 1; return obj end
        while true do
            skipWs()
            local k = parseStr()
            skipWs()
            if str:sub(idx, idx) ~= ":" then error("expected :") end
            idx = idx + 1
            obj[k] = parseVal()
            skipWs()
            local c = str:sub(idx, idx)
            if c == "}}" then idx = idx + 1; return obj end
            if c ~= "," then error("expected , or }}") end
            idx = idx + 1
        end
    end
    parseVal = function()
        skipWs()
        local c = str:sub(idx, idx)
        if c == '"' then return parseStr()
        elseif c == "[" then return parseArr()
        elseif c == "{{" then return parseObj()
        elseif str:sub(idx, idx + 3) == "true" then idx = idx + 4; return true
        elseif str:sub(idx, idx + 4) == "false" then idx = idx + 5; return false
        elseif str:sub(idx, idx + 3) == "null" then idx = idx + 4; return nil
        else
            local numStr = str:match("^%-?%d+%.?%d*", idx)
            if not numStr then error("bad json at " .. idx) end
            idx = idx + #numStr
            return tonumber(numStr)
        end
    end
    local ok, res = pcall(parseVal)
    if not ok then return nil, res end
    return res, nil
end

noctalia = {{
    log = function(msg) table.insert(_logs, msg) end,
    setUpdateInterval = function(ms) end,
    getConfig = function(k) return _config[k] end,
    getSetting = function(k) return _shellSettings[k] end,
    nowMs = function() return _nowSec * 1000 end,
    formatTime = function(pat, ts) return os.date(pat, ts or _nowSec) end,
    isValidTimezone = function(tz) return tz == "Asia/Jakarta" or tz == "UTC" end,
    pluginDataDir = function() return {json.dumps(data_dir)}, nil end,
    readFile = function(path)
        local f = io.open(path, "r")
        if not f then return nil, "not found" end
        local c = f:read("*a")
        f:close()
        return c, nil
    end,
    writeFile = function(path, contents)
        local f = io.open(path, "w")
        if not f then return false, "write failed" end
        f:write(contents)
        f:close()
        return true, nil
    end,
    togglePanel = function(id) table.insert(_toggledPanels, id) end,
    layer = {{
        show = function(id) table.insert(_layerCalls, {{ op = "show", id = id }}) end,
        hide = function(id) table.insert(_layerCalls, {{ op = "hide", id = id }}) end,
        configure = function(id, props) table.insert(_layerCalls, {{ op = "configure", id = id, props = props }}) end,
    }},
    sound = {{
        load = function(name, path, cb)
            table.insert(_soundLoads, path)
            if cb then cb(_soundLoadOk, _soundLoadOk and nil or "decode error") end
            return true
        end,
        play = function(name) table.insert(_soundPlays, name) end,
    }},
    fileExists = function(p)
        if next(_existingFiles) ~= nil then
            return _existingFiles[p] == true
        end
        return true
    end,
    expandPath = function(p) return (p:gsub("^~", "/home/user")) end,
    commandExists = function(cmd) return cmd == "pw-play" end,
    runAsync = function(cmd, cb)
        table.insert(_runAsyncCalls, cmd)
        if type(cmd) == "table" and cmd[3] == "notification-dnd-status" and cb then
            cb({{ exitCode = 0, stdout = _dndStatus .. "\\n", stderr = "" }})
        end
        return true
    end,
    notify = function(title, body, opts)
        table.insert(_notifications, {{ title = title, body = body, opts = opts }})
    end,
    notifyError = function(title, body)
        table.insert(_errors, {{ title = title, body = body }})
    end,
    tr = function(key, subst)
        local out = key
        if subst then
            for k, v in pairs(subst) do
                out = out .. ":" .. tostring(k) .. "=" .. tostring(v)
            end
        end
        return out
    end,
    http = function(req, cb)
        table.insert(_httpCalls, req)
        local res = _httpResponder(req)
        if cb then cb(res) end
        return true
    end,
    json = {{
        encode = function(v) return jsonEncode(v), nil end,
        decode = jsonDecode,
    }},
    string = {{
        trim = function(s) return (s:gsub("^%s*(.-)%s*$", "%1")) end,
        urlEncode = function(s) return (s:gsub("([^%w%-_%.~])", function(c) return string.format("%%%02X", string.byte(c)) end)) end,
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
            f"luajit exited with {proc.returncode}:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc.stdout.strip()


class TestTicktaliaService(unittest.TestCase):
    def test_auth_401_notifies_once_until_token_changes(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                f"""
_config.api_token = "bad-token"
_httpResponder = function(req)
    return {{ ok = true, status = 401, body = "unauthorized" }}
end
dofile({json.dumps(SERVICE_LUAU)})
-- First sync ran on load -> 1 error
-- Trigger second manual sync with same token -> still 1 error!
onIpc("sync")
print(#_errors, _state["ticktalia.state"].status)
-- Update token -> resets authErrorNotified -> new 401 notifies once more
_config.api_token = "bad-token-2"
onConfigChanged()
print(#_errors, _state["ticktalia.state"].status)
""",
                tmpdir,
            )
            lines = out.splitlines()
            self.assertEqual(lines[0], "1\tauth_error")
            self.assertEqual(lines[1], "2\tauth_error")

    def test_429_backoff_and_inbox_graceful_fallback(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                f"""
_config.api_token = "good-token"
_httpResponder = function(req)
    if req.url:match("/open/v1/project$") then
        return {{ ok = true, status = 429, body = "rate limited" }}
    end
    return {{ ok = true, status = 200, body = "{{}}" }}
end
dofile({json.dumps(SERVICE_LUAU)})
local callsAfterFirst = #_httpCalls
-- Tick 10 seconds later: still inside 30s backoff, so no new HTTP call
_nowSec = _nowSec + 10
update()
print(_state["ticktalia.state"].status, #_httpCalls == callsAfterFirst, #_errors)
""",
                tmpdir,
            )
            self.assertEqual(out, "backoff\ttrue\t0")

    def test_sync_inbox_fallback_and_notify_complete_action(self):
        wib = timezone(timedelta(hours=7))
        due_ts = int(datetime(2026, 11, 28, 12, 0, 0, tzinfo=wib).timestamp())
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                f"""
_nowSec = {due_ts - 60}
_config.api_token = "valid-token"
_config.notification_style = "system"
_httpResponder = function(req)
    if req.url:match("/open/v1/project$") then
        return {{ ok = true, status = 200, body = '[{{"id":"p1","name":"Work","color":"#0d9488"}}]' }}
    elseif req.url:match("/open/v1/project/p1/data$") then
        return {{
            ok = true,
            status = 200,
            body = '{{"tasks":[{{"id":"task1","projectId":"p1","title":"Demo Task","dueDate":"2026-11-28T12:00:00+0700","isAllDay":false,"reminders":["TRIGGER:PT0S"],"priority":5,"status":0}}]}}'
        }}
    elseif req.url:match("/open/v1/project/inbox/data$") then
        return {{ ok = true, status = 404, body = "not found" }}
    elseif req.method == "POST" and req.url:match("/open/v1/project/p1/task/task1/complete$") then
        return {{ ok = true, status = 200, body = "" }}
    end
    return {{ ok = true, status = 200, body = "{{}}" }}
end
dofile({json.dumps(SERVICE_LUAU)})
print(_state["ticktalia.state"].status, _state["ticktalia.state"].counts.total, #_notifications)

-- Advance to due time -> notification fires with "complete" action
_nowSec = {due_ts}
update()
print(#_notifications, _notifications[1].title, _notifications[1].opts.actions[1].id)

-- Second tick -> deduplicated
_nowSec = {due_ts + 5}
update()
print(#_notifications)

-- Click toast body ("default") -> toggles panel
onNotifyAction("default", _notifications[1].opts.context)
print(#_toggledPanels, _toggledPanels[1])

-- Click "complete" action -> POST complete & removes task from state
onNotifyAction("complete", _notifications[1].opts.context)
print(_state["ticktalia.state"].counts.total)
""",
                tmpdir,
            )
            lines = out.splitlines()
            self.assertEqual(lines[0], "ready\t1\t0")
            self.assertEqual(lines[1], "1\tDemo Task\tcomplete")
            self.assertEqual(lines[2], "1")
            self.assertEqual(lines[3], "1\trigelyon/ticktalia:panel")
            self.assertEqual(lines[4], "0")

    def test_custom_overlay_respects_dnd_and_supports_snooze_and_sound(self):
        wib = timezone(timedelta(hours=7))
        due_ts = int(datetime(2026, 11, 28, 12, 0, 0, tzinfo=wib).timestamp())
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                f"""
_nowSec = {due_ts}
_config.api_token = "valid-token"
_config.notification_style = "overlay"
_config.notification_sound = true
_config.notify_overdue_on_startup = true
_dndStatus = "on"
_httpResponder = function(req)
    if req.url:match("/open/v1/project$") then
        return {{ ok = true, status = 200, body = '[{{"id":"p1","name":"Work","color":"#0d9488"}}]' }}
    elseif req.url:match("/open/v1/project/p1/data$") then
        return {{
            ok = true,
            status = 200,
            body = '{{"tasks":[{{"id":"task1","projectId":"p1","title":"Overlay Task","dueDate":"2026-11-28T12:00:00+0700","isAllDay":false,"reminders":["TRIGGER:PT0S"],"priority":5,"status":0}},{{"id":"task2","projectId":"p1","title":"Second Task","dueDate":"2026-11-28T12:05:00+0700","isAllDay":false,"reminders":["TRIGGER:PT0S"],"priority":3,"status":0}}]}}'
        }}
    elseif req.url:match("/open/v1/project/inbox/data$") then
        return {{ ok = true, status = 404, body = "not found" }}
    end
    return {{ ok = true, status = 200, body = "{{}}" }}
end
dofile({json.dumps(SERVICE_LUAU)})
-- DND is ON: task1 is due now, so overlay and sound must be suppressed!
print(tostring(_state["ticktalia.overlay"] and _state["ticktalia.overlay"].visible), #_soundPlays, #_notifications)

-- Turn DND OFF and advance to task2 due time -> overlay shows AND sound plays
_dndStatus = "off"
_nowSec = {due_ts + 300}
update()
print(tostring(_state["ticktalia.overlay"].visible), #_state["ticktalia.overlay"].items, _state["ticktalia.overlay"].items[1].id, #_soundPlays)

-- Snooze task2 for 15 minutes -> overlay hides immediately
noctalia.state.set("ticktalia.command", {{ action = "snooze", taskId = "task2", minutes = 15, seq = 99 }})
print(tostring(_state["ticktalia.overlay"].visible))

-- 10 minutes later: snooze has not expired yet
_nowSec = {due_ts + 300 + 600}
update()
print(tostring(_state["ticktalia.overlay"].visible))

-- 15 minutes later: snooze wakes up and re-shows task2!
_nowSec = {due_ts + 300 + 900}
update()
print(tostring(_state["ticktalia.overlay"].visible), _state["ticktalia.overlay"].items[1].id)
""",
                tmpdir,
            )
            lines = out.splitlines()
            self.assertEqual(lines[0], "false\t0\t0")
            self.assertEqual(lines[1], "true\t1\ttask2\t1")
            self.assertEqual(lines[2], "false")
            self.assertEqual(lines[3], "false")
            self.assertEqual(lines[4], "true\ttask2")

    def test_custom_sound_path_and_fallback_playback(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                f"""
_config.api_token = "valid-token"
_config.notification_sound = true
_config.custom_sound_path = "~/Sounds/custom.ogg"
_existingFiles["~/Sounds/custom.ogg"] = true
dofile({json.dumps(SERVICE_LUAU)})

onIpc("test-overlay")
print(_soundLoads[1], #_soundPlays)

-- Switch to an unsupported format (e.g. mp3 where noctalia.sound.load fails) -> falls back to pw-play
_soundLoadOk = false
_config.custom_sound_path = "~/Sounds/alert.mp3"
_existingFiles["~/Sounds/alert.mp3"] = true
onConfigChanged()
onIpc("test-overlay")
local lastAsync = _runAsyncCalls[#_runAsyncCalls]
print(_soundLoads[2], type(lastAsync) == "table" and lastAsync[1] or "", type(lastAsync) == "table" and lastAsync[2] or "")

-- Missing file falls back cleanly to default system theme sound
_soundLoadOk = true
_config.custom_sound_path = "~/Sounds/missing.ogg"
onConfigChanged()
onIpc("test-overlay")
print(_soundLoads[3])
""",
                tmpdir,
            )
            lines = out.splitlines()
            self.assertEqual(lines[0], "~/Sounds/custom.ogg\t1")
            self.assertEqual(lines[1], "~/Sounds/alert.mp3\tpw-play\t/home/user/Sounds/alert.mp3")
            self.assertEqual(lines[2], "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga")


if __name__ == "__main__":
    unittest.main()
