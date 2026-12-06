import json
import os
import subprocess
import tempfile
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PLUGIN_DIR = os.path.join(REPO_ROOT, "screen-toolkit")
STATE_LUAU = os.path.join(PLUGIN_DIR, "state.luau")
COMMANDS_LUAU = os.path.join(PLUGIN_DIR, "commands.luau")
STORAGE_LUAU = os.path.join(PLUGIN_DIR, "storage.luau")
SERVICE_LUAU = os.path.join(PLUGIN_DIR, "service.luau")


def run_service_scenario(lua_body: str, data_dir: str):
    harness = f"""
package.preload["./state.luau"] = function() return dofile({json.dumps(STATE_LUAU)}) end
package.preload["./commands.luau"] = function() return dofile({json.dumps(COMMANDS_LUAU)}) end
package.preload["./storage.luau"] = function() return dofile({json.dumps(STORAGE_LUAU)}) end

local _state = {{}}
local _watchers = {{}}
local _config = {{}}
local _files = {{}}
local _logs = {{}}
local _notifies = {{}}
local _errors = {{}}
local _clipboard = {{}}
local _layerCalls = {{}}
local _toggledPanels = {{}}
local _openedPaths = {{}}
local _revealedPaths = {{}}
local _removedFiles = {{}}
local _soundsLoaded = {{}}
local _soundsPlayed = {{}}
local _settings = {{
    ["accessibility.ui_scale"] = 1,
    ["audio.enable_sounds"] = true,
    ["audio.enable_notification_sounds"] = true,
    ["audio.enable_screenshot_sounds"] = true,
    ["audio.sound_theme"] = "freedesktop",
    ["notification.offset_x"] = 20,
    ["notification.offset_y"] = 8,
    ["notification.width"] = 360,
    ["notification.position"] = "top_right",
    ["notification.layer"] = "top",
}}
local _runCmds = {{}}
local _nowMs = 1796200000000
local _procMatched = false
local _outputs = {{
    {{ name = "eDP-1", x = 0, y = 0, width = 1920, height = 1080, scale = 1, focused = true }},
}}
local _commandsMap = {{
    grim = true,
    ["wl-copy"] = true,
    ["gpu-screen-recorder"] = true,
    tesseract = true,
    zbarimg = true,
    magick = true,
    satty = true,
    quickshell = true,
    slurp = true,
    hyprctl = true,
    wpctl = true,
    pgrep = true,
}}
local _runHandler = nil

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
        local isArr = true
        local maxI = 0
        for k, _ in pairs(val) do
            if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then
                isArr = false
                break
            end
            if k > maxI then maxI = k end
        end
        if isArr and maxI > 0 then
            local parts = {{}}
            for i = 1, maxI do table.insert(parts, jsonEncode(val[i])) end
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
    tr = function(k) return k end,
    nowMs = function() return _nowMs end,
    setUpdateInterval = function(_) end,
    pluginDir = function() return {json.dumps(PLUGIN_DIR)} end,
    pluginDataDir = function() return {json.dumps(data_dir)} end,
    getenv = function(_) return "" end,
    expandPath = function(p) return (tostring(p or ""):gsub("^~", "/home/u")) end,
    formatTime = function(pat)
        if pat == "%H:%M" then return "13:45" end
        return "2026-12-06_13-45-00"
    end,
    getConfig = function(k) return _config[k] end,
    getSetting = function(p) return _settings[p] end,
    sound = {{
        load = function(name, path, cb)
            _soundsLoaded[name] = path
            if cb then cb(true, nil) end
            return true
        end,
        play = function(name)
            table.insert(_soundsPlayed, name)
        end,
    }},
    outputs = function() return _outputs end,
    focusedOutputName = function() return "eDP-1" end,
    commandExists = function(name) return _commandsMap[name] == true end,
    fileExists = function(p) return _files[p] ~= nil end,
    readFile = function(p) return _files[p], (_files[p] and nil or "missing") end,
    writeFile = function(p, c) _files[p] = c; return true end,
    removeFile = function(p) _files[p] = nil; table.insert(_removedFiles, p); return true end,
    mkdirAll = function(_) return true end,
    openPath = function(p) table.insert(_openedPaths, p) end,
    revealPath = function(p) table.insert(_revealedPaths, p) end,
    togglePanel = function(id) table.insert(_toggledPanels, id) end,
    copyToClipboard = function(txt, mime) table.insert(_clipboard, {{ text = txt, mime = mime }}) return true end,
    notify = function(title, body, opts) table.insert(_notifies, {{ title = title, body = body, opts = opts }}) end,
    notifyError = function(title, body) table.insert(_errors, {{ title = title, body = body }}) end,
    processMatches = function(cb, _) cb(_procMatched); return true end,
    runAsync = function(cmd, cb, _)
        local cmdStr = type(cmd) == "table" and table.concat(cmd, " ") or tostring(cmd)
        table.insert(_runCmds, cmdStr)
        local res = {{ exitCode = 0, stdout = "", stderr = "" }}
        if _runHandler then
            res = _runHandler(cmdStr, _files) or res
        end
        if cb then cb(res) end
        return true
    end,
    string = {{
        trim = function(s) return (string.gsub(s or "", "^%s*(.-)%s*$", "%1")) end,
    }},
    json = {{
        decode = function(str)
            local ok, v = pcall(function() local res, _ = decodeVal(str, 1); return res end)
            if ok then return v, nil end
            return nil, "decode error"
        end,
        encode = function(val, _) return jsonEncode(val), nil end,
    }},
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

_files[{json.dumps(os.path.join(PLUGIN_DIR, "quickshell", "region-selector.qml"))}] = "// qml"
_files["/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"] = "OGG"
_files["/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"] = "OGG"
_files["/usr/share/sounds/freedesktop/stereo/dialog-error.oga"] = "OGG"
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


class TestScreenToolkitService(unittest.TestCase):
    def test_screenshots_fullscreen_area_save_cancel_and_active(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                """
_runHandler = function(cmd, files)
    if cmd:find("grim %-l 0 ") then
        local path = cmd:match("('[^']+')$")
        if path then files[path:sub(2, -2)] = "FREEZE_BYTES" end
    elseif cmd:find("grim ") then
        local path = cmd:match("('[^']+')$")
        if path then files[path:sub(2, -2)] = "PNG_BYTES" end
    elseif cmd:find("quickshell %-%-path") then
        return { exitCode = 0, stdout = "50,60 400x300", stderr = "" }
    elseif cmd:find("python3 %-c") then
        local outp = cmd:match(" '/[^']+' '([^']+)' %d+")
        if outp then files[outp] = "CROP_PNG" end
    elseif cmd:find("^cp ") then
        local s, d = cmd:match("^cp '([^']+)' '([^']+)'$")
        if s and d then files[d] = files[s] end
    elseif cmd == "hyprctl activewindow -j" then
        return { exitCode = 0, stdout = '{"at":[120,80],"size":[800,600]}', stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end

dofile("""
                + json.dumps(SERVICE_LUAU)
                + """)

onIpc("screenshot_fullscreen")
local st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 1 and st.history[1].kind == "screenshot" and st.history[1].saved == true)
local toast = noctalia.state.get("screen_toolkit.toast")
assert(toast ~= nil and toast.visible == true and toast.kind == "screenshot")
assert(toast.title == "notify.screenshot_saved_title")
assert(toast.imagePath == st.history[1].path)
assert(#_soundsPlayed == 1 and _soundsPlayed[1] == "freedesktop:camera-shutter")
local toastCfg = nil
for _, lc in ipairs(_layerCalls) do
    if lc.op == "configure" and lc.id == "toast_overlay" then toastCfg = lc.props end
end
assert(toastCfg ~= nil and toastCfg.margins.right == 20 and toastCfg.margins.top == 8 and toastCfg.width == 360 and toastCfg.layer == "top")

onIpc("screenshot_area")
st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 2 and st.history[1].mode == "area" and st.history[1].saved == false)
local saveToast = noctalia.state.get("screen_toolkit.toast")
assert(saveToast.title == "notify.screenshot_taken_title" and saveToast.imagePath == st.history[1].path)
noctalia.state.set("screen_toolkit.command", { action = "toast_action", actionId = "save", context = saveToast.context, seq = 500 })
st = noctalia.state.get("screen_toolkit.state")
assert(st.history[1].saved == true)
assert(noctalia.state.get("screen_toolkit.toast").title == "notify.screenshot_saved_title")

-- Also verify system notification mode ("both") calls noctalia.notify
_config.toast_style = "both"
onConfigChanged()
onIpc("screenshot_active")
st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 3 and st.history[1].mode == "active")
assert(_notifies[#_notifies].title == "notify.screenshot_saved_title")

-- Triggering via command with fromPanel = true adds close delay before capture
local prevCmdCount = #_runCmds
noctalia.state.set("screen_toolkit.command", { action = "screenshot_fullscreen", fromPanel = true, seq = 999 })
assert(_runCmds[prevCmdCount + 1]:find("^sleep 0%.22; grim ") ~= nil)
st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 4)

-- Cancel area selection cleans up freeze file, adds no item, and emits NO toast/notify
_runHandler = function(cmd, files)
    if cmd:find("grim %-l 0 ") then
        local path = cmd:match("('[^']+')$")
        if path then files[path:sub(2, -2)] = "FREEZE_BYTES" end
    elseif cmd:find("quickshell %-%-path") then
        return { exitCode = 1, stdout = "", stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end
local prevNotifiesCount = #_notifies
local prevToastRev = noctalia.state.get("screen_toolkit.toast") and noctalia.state.get("screen_toolkit.toast").revision or 0
onIpc("screenshot_area")
st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 4)
assert(#_notifies == prevNotifiesCount)
assert((noctalia.state.get("screen_toolkit.toast") and noctalia.state.get("screen_toolkit.toast").revision or 0) == prevToastRev)

-- Per-feature toast toggle: disabling screenshot toasts suppresses toast & sound, while keeping errors enabled
_config.toast_enable_screenshot = false
onConfigChanged()
local prevSounds = #_soundsPlayed
local prevToastRevBeforeDisable = noctalia.state.get("screen_toolkit.toast").revision
_runHandler = function(cmd, files)
    if cmd:find("grim ") then
        local path = cmd:match("('[^']+')$")
        if path then files[path:sub(2, -2)] = "PNG_BYTES" end
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end
onIpc("screenshot_fullscreen")
assert(#_soundsPlayed == prevSounds)
assert(noctalia.state.get("screen_toolkit.toast").revision == prevToastRevBeforeDisable)
print("OK")
""",
                tmpdir,
            )
            self.assertEqual(out, "OK")

    def test_ocr_and_qr_scans(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                """
_config.ocr_open_result = "editor"
_config.qr_open_url = "auto"

_runHandler = function(cmd, files)
    if cmd:find("quickshell %-%-path") then
        return { exitCode = 0, stdout = "10,10 200x80", stderr = "" }
    elseif cmd:find("grim ") then
        local path = cmd:match("('[^']+')$")
        if path then files[path:sub(2, -2)] = "IMG" end
    elseif cmd:find("tesseract") then
        return { exitCode = 0, stdout = "Hello Noctalia OCR\\nLine 2", stderr = "" }
    elseif cmd:find("zbarimg") then
        return { exitCode = 0, stdout = "https://noctalia.dev/plugins", stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end

dofile("""
                + json.dumps(SERVICE_LUAU)
                + """)

onIpc("ocr_scan")
local st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 1 and st.history[1].kind == "ocr")
assert(_clipboard[#_clipboard].text == "Hello Noctalia OCR\\nLine 2")
assert(#_notifies == 0)
assert(#_soundsPlayed == 1 and _soundsPlayed[1] == "freedesktop:message-new-instant")
local openedEditor = false
for _, c in ipairs(_runCmds) do
    if c:find("kitty %-e micro") then openedEditor = true end
end
assert(openedEditor)

onIpc("qr_scan")
st = noctalia.state.get("screen_toolkit.state")
assert(#st.history == 2 and st.history[1].kind == "qr" and st.history[1].isUrl == true)
local openedUrl = false
for _, c in ipairs(_runCmds) do
    if c:find("xdg%-open 'https://noctalia.dev/plugins'") then openedUrl = true end
end
assert(openedUrl)

-- Empty QR (zbarimg exit code 4) triggers notify empty instead of error
_runHandler = function(cmd, files)
    if cmd:find("quickshell %-%-path") then return { exitCode = 0, stdout = "10,10 100x100", stderr = "" }
    elseif cmd:find("grim ") then
        local path = cmd:match("('[^']+')$")
        if path then files[path:sub(2, -2)] = "IMG" end
    elseif cmd:find("zbarimg") then return { exitCode = 4, stdout = "", stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end
onIpc("qr_scan")
assert(noctalia.state.get("screen_toolkit.toast").title == "notify.qr_empty_title")
assert(#_errors == 0 and #_notifies == 0)
print("OK")
""",
                tmpdir,
            )
            self.assertEqual(out, "OK")

    def test_recording_area_layers_mic_replay_and_exit(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                """
_runHandler = function(cmd, files)
    if cmd:find("quickshell %-%-path") then
        return { exitCode = 0, stdout = "100,120 640x360", stderr = "" }
    elseif cmd:find("wpctl set%-mute") then
        return { exitCode = 0, stdout = "Volume: 0.70 [MUTED]", stderr = "" }
    elseif cmd:find("wpctl get%-volume") then
        return { exitCode = 0, stdout = "Volume: 0.70", stderr = "" }
    elseif cmd:find("pgrep %-af") then
        return { exitCode = 0, stdout = "gpu-screen-recorder -w region -o /home/u/Videos/Recordings/r.mp4", stderr = "" }
    elseif cmd:find("test %-s ") then
        local p = cmd:match("test %-s '([^']+)'")
        if p then files[p] = "MP4" end
        return { exitCode = 0, stdout = "", stderr = "" }
    elseif cmd:find("^sleep 0%.3; find ") then
        local replayFile = "/home/u/Videos/Recordings/Replay_test.mp4"
        files[replayFile] = "REPLAY_MP4"
        return { exitCode = 0, stdout = replayFile, stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end

dofile("""
                + json.dumps(SERVICE_LUAU)
                + """)

onIpc("record_area")
assert(noctalia.state.get("screen_toolkit.toast") == nil)
local st = noctalia.state.get("screen_toolkit.state")
assert(st.recordState == "pending" and st.recordMode == "area")
assert(noctalia.state.get("screen_toolkit.region").geometry == "640x352+100+120")
assert(noctalia.state.get("screen_toolkit.pill").visible == true)

-- Advance ticks so service transitions pending -> recording
_procMatched = true
for _ = 1, 4 do update() end
st = noctalia.state.get("screen_toolkit.state")
assert(st.recordState == "recording")

onIpc("mic_toggle")
st = noctalia.state.get("screen_toolkit.state")
assert(st.isMicMuted == true)

local prevLayers = #_layerCalls
onIpc("cycle_pill_position")
assert(#_layerCalls > prevLayers and _layerCalls[#_layerCalls].op == "configure")
-- Cycling through all preset corners returns back to initial auto position (adjacent to 500x300+100+200)
for _ = 1, 5 do
    onIpc("cycle_pill_position")
end
assert(_layerCalls[#_layerCalls].op == "configure")
assert(_layerCalls[#_layerCalls].props.anchors[1] == "top" and _layerCalls[#_layerCalls].props.anchors[2] == "left")

onIpc("record_stop")
st = noctalia.state.get("screen_toolkit.state")
assert(st.recordState == "idle")
assert(noctalia.state.get("screen_toolkit.region") == nil)
assert(noctalia.state.get("screen_toolkit.pill") == nil)
assert(#st.history == 1 and st.history[1].kind == "recording")
assert(noctalia.state.get("screen_toolkit.toast").title == "notify.record_saved_title")

-- While gpu-screen-recorder flushes and exits, polling ticks must NOT flicker recordState back to active
_procMatched = true
for _ = 1, 4 do update() end
assert(noctalia.state.get("screen_toolkit.state").recordState == "idle")
_procMatched = false
for _ = 1, 4 do update() end

-- Replay start emits NO start toast; save emits saved toast
local prevToastBeforeReplay = noctalia.state.get("screen_toolkit.toast").revision
_procMatched = false
_runHandler = function(cmd, files)
    if cmd:find("pgrep %-af") then
        return { exitCode = 0, stdout = "gpu-screen-recorder -w eDP-1 -r 60 -ro /home/u/Videos/Recordings", stderr = "" }
    elseif cmd:find("^sleep 0%.3; find ") then
        local replayFile = "/home/u/Videos/Recordings/Replay_test.mp4"
        files[replayFile] = "REPLAY_MP4"
        return { exitCode = 0, stdout = replayFile, stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end
onIpc("record_replay_toggle")
assert(noctalia.state.get("screen_toolkit.toast").revision == prevToastBeforeReplay)
_procMatched = true
for _ = 1, 4 do update() end
st = noctalia.state.get("screen_toolkit.state")
assert(st.recordState == "replaying")

onIpc("record_replay_save")
st = noctalia.state.get("screen_toolkit.state")
assert(st.history[1].kind == "replay")
assert(noctalia.state.get("screen_toolkit.toast").title == "notify.replay_saved_title")

-- Disabling overlay in settings hides layers mid-recording
_config.record_overlay_enabled = false
onConfigChanged()
assert(noctalia.state.get("screen_toolkit.pill") == nil)

onExit()
local killedOnExit = false
for _, c in ipairs(_runCmds) do
    if c:find("kill %-s INT") then killedOnExit = true end
end
assert(killedOnExit)
print("OK")
""",
                tmpdir,
            )
            self.assertEqual(out, "OK")

    def test_auto_mute_mic_on_start_preserves_pre_recording_state(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            out = run_service_scenario(
                """
local _micVol = "Volume: 0.70"
local _setMuteCalls = {}
_runHandler = function(cmd, files)
    if cmd:find("quickshell %-%-path") then
        return { exitCode = 1, stdout = "", stderr = "" }
    elseif cmd:find("MUTED_NOW") then
        if _micVol:find("[MUTED]", 1, true) then
            return { exitCode = 0, stdout = "WAS_MUTED", stderr = "" }
        else
            _micVol = "Volume: 0.70 [MUTED]"
            table.insert(_setMuteCalls, "1")
            return { exitCode = 0, stdout = "MUTED_NOW", stderr = "" }
        end
    elseif cmd:find("wpctl set%-mute @DEFAULT_AUDIO_SOURCE@ 0") then
        _micVol = "Volume: 0.70"
        table.insert(_setMuteCalls, "0")
        return { exitCode = 0, stdout = _micVol, stderr = "" }
    elseif cmd:find("wpctl get%-volume") then
        return { exitCode = 0, stdout = _micVol, stderr = "" }
    elseif cmd:find("pgrep %-af") then
        return { exitCode = 0, stdout = "gpu-screen-recorder -w eDP-1 -o /home/u/Videos/Recordings/r.mp4", stderr = "" }
    elseif cmd:find("test %-s ") then
        local p = cmd:match("test %-s '([^']+)'")
        if p then files[p] = "MP4" end
        return { exitCode = 0, stdout = "", stderr = "" }
    end
    return { exitCode = 0, stdout = "", stderr = "" }
end

dofile("""
                + json.dumps(SERVICE_LUAU)
                + """)

-- Case 1: Cancelling area selection must NOT touch mic state
onIpc("record_area")
assert(#_setMuteCalls == 0 and _micVol == "Volume: 0.70")

-- Case 2: Unmuted before recording -> auto-muted on start -> restored to unmuted on stop
onIpc("record_fullscreen")
assert(#_setMuteCalls == 1 and _setMuteCalls[1] == "1")
assert(noctalia.state.get("screen_toolkit.state").isMicMuted == true)
onIpc("record_stop")
assert(#_setMuteCalls == 2 and _setMuteCalls[2] == "0")
assert(_micVol == "Volume: 0.70")

-- Case 3: Already muted before recording -> stays muted on start AND NEVER unmuted on stop
_micVol = "Volume: 0.70 [MUTED]"
_setMuteCalls = {}
onIpc("record_fullscreen")
assert(#_setMuteCalls == 0)
assert(noctalia.state.get("screen_toolkit.state").isMicMuted == true)
onIpc("record_stop")
assert(#_setMuteCalls == 0)
assert(_micVol == "Volume: 0.70 [MUTED]")
print("OK")
""",
                tmpdir,
            )
            self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
