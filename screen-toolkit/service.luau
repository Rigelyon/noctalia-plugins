--!nonstrict
-- service.luau — Headless Screen Toolkit session orchestrator:
-- screenshots, OCR, QR scanning, GPU screen recording, IPC, notifications, and overlays.

local state = require("./state.luau")
local commands = require("./commands.luau")
local storage = require("./storage.luau")

local PANEL_ID = "rigelyon/screen-toolkit:panel"
local REGION_LAYER_ID = "recording_region"
local PILL_LAYER_ID = "recording_pill"
local TOAST_LAYER_ID = "toast_overlay"

local STATE_KEY = "screen_toolkit.state"
local REGION_KEY = "screen_toolkit.region"
local PILL_KEY = "screen_toolkit.pill"
local TOAST_KEY = "screen_toolkit.toast"
local COMMAND_KEY = "screen_toolkit.command"

local TICK_MS = 500
local CHECK_TICKS = 4 -- 2 seconds between process checks
local PENDING_TICKS = 4 -- 2 seconds startup grace window
local MIC_POLL_TICKS = 2 -- 1 second while recording/replaying
local MAX_NOTIFY_CONTEXTS = 40

local GSR_PROC_PATTERN = "^([^ ]*/)?(gpu-screen-recorder|com[.]dec05eba[.]gpu_screen_recorder)"
local LAUNCHER_PATTERN = "^/bin/sh -c printf '=== screen-toolkit gsr "

noctalia.setUpdateInterval(TICK_MS)

local function tr(key, subst)
  if noctalia and noctalia.tr then
    return noctalia.tr(key, subst)
  end
  return key
end

local function log(msg)
  if noctalia and noctalia.log then
    noctalia.log("screen_toolkit: " .. tostring(msg))
  end
end

local function nowMs()
  if noctalia and noctalia.nowMs then
    return noctalia.nowMs()
  end
  return os.time() * 1000
end

local function nowSec()
  return math.floor(nowMs() / 1000)
end

local idCounter = 0
local function uniqueId(prefix)
  idCounter = idCounter + 1
  return string.format("%s_%d_%d", tostring(prefix or "item"), nowMs(), idCounter)
end

local function basename(path)
  return tostring(path or ""):match("([^/]+)$") or tostring(path or "")
end

local function resolveDataDir()
  if noctalia and noctalia.pluginDataDir then
    local dir, _ = noctalia.pluginDataDir()
    if type(dir) == "string" and dir ~= "" then
      return dir
    end
  end
  return noctalia.expandPath("~/.local/share/noctalia/plugins/screen-toolkit")
end

local function resolveLogDir()
  local base = noctalia.getenv and noctalia.getenv("XDG_STATE_HOME") or ""
  if type(base) ~= "string" or base == "" then
    base = "~/.local/state"
  end
  return noctalia.expandPath(base .. "/noctalia/screen_toolkit")
end

local dataDir = resolveDataDir()
local tmpDir = dataDir .. "/tmp"
local ocrDir = dataDir .. "/ocr"
local logDir = resolveLogDir()
local gsrLogFile = logDir .. "/gpu-screen-recorder.log"
local pickerLogFile = logDir .. "/quickshell-picker.log"

noctalia.mkdirAll(dataDir)
noctalia.mkdirAll(tmpDir)
noctalia.mkdirAll(ocrDir)
noctalia.mkdirAll(logDir)

local cfg = state.loadConfig(noctalia.getConfig)
local history = storage.loadHistory(dataDir)

local activity = "idle" -- "idle" | "picking" | "processing"
local recordState = "idle" -- "idle" | "pending" | "recording" | "replay_pending" | "replaying"
local recordMode = nil -- "fullscreen" | "area" | "active"
local recordRect = nil
local recordGeometry = nil -- "WxH+X+Y"
local recordTargetOutput = nil
local recordStartMs = 0
local maxRecordSec = nil
local activeRecordPath = nil
local isMicMuted = false
local autoMutedMicForRecord = false
local micToggledDuringRecord = false
local gsrAvailable = false
local checkedGsr = false
local processCheckPending = false
local tickCount = 0
local pendingSinceTick = 0
local stoppingUntilMs = 0
local stateGeneration = 0
local lastHandledCommandSeq = -1
local regionLayerShown = false
local lastRegionGeometry = nil
local pillLayerShown = false
local lastPillConfigSig = nil
local pillCornerOverride = nil
local PILL_CORNER_CYCLE = { "auto", "bottom_right", "bottom_left", "top_left", "top_right", "top_center" }
local toastRevision = 0
local lastToastConfigSig = nil
local loadedSounds = {}

local notifyContextMap = {}
local notifyContextOrder = {}

local function registerNotifyContext(ctx)
  local key = uniqueId("ctx")
  notifyContextMap[key] = ctx
  table.insert(notifyContextOrder, key)
  while #notifyContextOrder > MAX_NOTIFY_CONTEXTS do
    local oldest = table.remove(notifyContextOrder, 1)
    if oldest then
      notifyContextMap[oldest] = nil
    end
  end
  return key
end

local function safeLayerCall(fn, ...)
  if not noctalia or not noctalia.layer or type(fn) ~= "function" then
    return
  end
  local args = { ... }
  local ok, err = pcall(function()
    fn(unpack(args))
  end)
  if not ok then
    log("layer call failed: " .. tostring(err))
  end
end

local function resolveToastGeometry()
  local pos = cfg.toast_position or "auto"
  local offX = 20
  local offY = 8
  local toastWidth = 360
  local targetLayer = "top"

  if noctalia and noctalia.getSetting then
    local sx = tonumber(noctalia.getSetting("notification.offset_x"))
    local sy = tonumber(noctalia.getSetting("notification.offset_y"))
    local sw = tonumber(noctalia.getSetting("notification.width"))
    if sx and sx >= 0 then
      offX = sx
    end
    if sy and sy >= 0 then
      offY = sy
    end
    if sw and sw >= 240 then
      toastWidth = math.floor(sw)
    end
    local shellLayer = noctalia.getSetting("notification.layer")
    if shellLayer == "top" or shellLayer == "overlay" then
      targetLayer = shellLayer
    end
    if pos == "auto" then
      local shellPos = noctalia.getSetting("notification.position")
      if type(shellPos) == "string" and shellPos ~= "" then
        pos = shellPos
      else
        pos = "top_right"
      end
    end
  elseif pos == "auto" then
    pos = "top_right"
  end

  local anchors = { "top", "right" }
  local margins = { top = offY, right = offX, bottom = 0, left = 0 }
  if pos == "top_center" then
    anchors = { "top" }
    margins = { top = offY, right = 0, bottom = 0, left = 0 }
  elseif pos == "top_left" then
    anchors = { "top", "left" }
    margins = { top = offY, right = 0, bottom = 0, left = offX }
  elseif pos == "bottom_right" then
    anchors = { "bottom", "right" }
    margins = { top = 0, right = offX, bottom = offY, left = 0 }
  elseif pos == "bottom_left" then
    anchors = { "bottom", "left" }
    margins = { top = 0, right = 0, bottom = offY, left = offX }
  elseif pos == "bottom_center" then
    anchors = { "bottom" }
    margins = { top = 0, right = 0, bottom = offY, left = 0 }
  end

  return {
    layer = targetLayer,
    anchors = anchors,
    margins = margins,
    width = toastWidth,
    sig = string.format("%s|%s|%d|%d|%d", targetLayer, pos, toastWidth, offX, offY),
  }
end

local function playSoundCliFallback(eventId, soundPath)
  if not noctalia or not noctalia.runAsync or not noctalia.commandExists then
    return
  end
  if type(soundPath) == "string" and soundPath ~= "" and noctalia.fileExists(soundPath) and noctalia.commandExists("pw-play") then
    noctalia.runAsync("pw-play " .. commands.shellQuote(soundPath), nil, 4000)
  elseif noctalia.commandExists("canberra-gtk-play") then
    noctalia.runAsync("canberra-gtk-play -i " .. commands.shellQuote(eventId), nil, 4000)
  end
end

local function playToastSound(kind)
  if not noctalia then
    return
  end
  local theme = "freedesktop"
  if noctalia.getSetting then
    if noctalia.getSetting("audio.enable_sounds") == false then
      return
    end
    if kind == "screenshot" then
      if noctalia.getSetting("audio.enable_screenshot_sounds") == false then
        return
      end
    else
      if noctalia.getSetting("audio.enable_notification_sounds") == false then
        return
      end
    end
    local configuredTheme = noctalia.getSetting("audio.sound_theme")
    if type(configuredTheme) == "string" and configuredTheme ~= "" then
      theme = configuredTheme
    end
  end

  local eventId = "message-new-instant"
  if kind == "screenshot" then
    eventId = "camera-shutter"
  elseif kind == "error" then
    eventId = "dialog-error"
  end

  local soundKey = theme .. ":" .. eventId
  local soundPath = string.format("/usr/share/sounds/%s/stereo/%s.oga", theme, eventId)
  if not noctalia.fileExists(soundPath) and theme ~= "freedesktop" then
    soundPath = string.format("/usr/share/sounds/freedesktop/stereo/%s.oga", eventId)
  end

  if noctalia.sound and type(noctalia.sound.load) == "function" and type(noctalia.sound.play) == "function" then
    if loadedSounds[soundKey] == true then
      pcall(function()
        noctalia.sound.play(soundKey)
      end)
      return
    end
    if noctalia.fileExists(soundPath) then
      local loadOk = pcall(function()
        local started = noctalia.sound.load(soundKey, soundPath, function(ok, _)
          if ok then
            loadedSounds[soundKey] = true
            pcall(function()
              noctalia.sound.play(soundKey)
            end)
          else
            playSoundCliFallback(eventId, soundPath)
          end
        end)
        if started == false then
          playSoundCliFallback(eventId, soundPath)
        end
      end)
      if loadOk then
        return
      end
    end
  end

  playSoundCliFallback(eventId, soundPath)
end

local function dismissToast()
  noctalia.state.set(TOAST_KEY, nil)
  if noctalia.layer then
    safeLayerCall(noctalia.layer.hide, TOAST_LAYER_ID)
  end
end

local TOAST_FEATURE_CONFIG = {
  screenshot = "toast_enable_screenshot",
  ocr = "toast_enable_ocr",
  qr = "toast_enable_qr",
  recording = "toast_enable_recording",
  replay = "toast_enable_replay",
}

local function isFeatureToastEnabled(kind, isError)
  if isError or kind == "error" then
    return true
  end
  local cfgKey = TOAST_FEATURE_CONFIG[kind]
  if cfgKey and cfg[cfgKey] == false then
    return false
  end
  return true
end

local function sendNotify(title, body, actions, ctx, meta)
  local m = type(meta) == "table" and meta or {}
  local isError = m.isError == true
  local kind = m.kind or (isError and "error" or "info")
  if not isFeatureToastEnabled(kind, isError) then
    return
  end
  local ctxId = nil
  if type(actions) == "table" and #actions > 0 then
    ctxId = registerNotifyContext(ctx or {})
  elseif type(ctx) == "table" and next(ctx) ~= nil then
    ctxId = registerNotifyContext(ctx)
  end

  local style = cfg.toast_style or "custom"
  if style == "custom" or style == "both" then
    toastRevision = toastRevision + 1
    local geo = resolveToastGeometry()
    if noctalia.layer and noctalia.layer.configure and geo.sig ~= lastToastConfigSig then
      lastToastConfigSig = geo.sig
      safeLayerCall(noctalia.layer.configure, TOAST_LAYER_ID, {
        layer = geo.layer,
        anchors = geo.anchors,
        margins = geo.margins,
        width = geo.width,
        height = 0,
        exclusiveZone = 0,
        keyboard = "none",
        output = "focused",
      })
    end
    noctalia.state.set(TOAST_KEY, {
      visible = true,
      revision = toastRevision,
      durationMs = (cfg.toast_duration_seconds or 3) * 1000,
      kind = kind,
      title = title,
      body = body,
      imagePath = m.imagePath,
      actions = actions,
      context = ctxId,
    })
    if noctalia.layer then
      safeLayerCall(noctalia.layer.show, TOAST_LAYER_ID)
    end
    if style == "custom" and not m.silent then
      playToastSound(kind)
    end
  end

  if style == "system" or style == "both" then
    if isError then
      noctalia.notifyError(title, body)
    else
      local opts = nil
      if type(actions) == "table" and #actions > 0 then
        local sysActions = {}
        for _, a in ipairs(actions) do
          table.insert(sysActions, {
            id = a.id,
            label = (type(a.label) == "string" and a.label ~= "") and a.label or tostring(a.tooltip or a.id),
          })
        end
        opts = {
          actions = sysActions,
          onAction = "onNotifyAction",
          context = ctxId,
        }
      end
      noctalia.notify(title, body, opts)
    end
  end
end

local function sendError(title, body)
  sendNotify(title, body, nil, nil, { kind = "error", isError = true })
end

local function uiScale()
  if noctalia.getSetting then
    local val = tonumber(noctalia.getSetting("accessibility.ui_scale"))
    if val and val > 0 then
      return math.max(val, 0.01)
    end
  end
  return 1
end

local function getOutputs()
  if noctalia.outputs then
    local list = noctalia.outputs()
    if type(list) == "table" then
      return list
    end
  end
  return {}
end

local function findFocusedOutput()
  local outputs = getOutputs()
  local focusedName = noctalia.focusedOutputName and noctalia.focusedOutputName() or nil
  for _, out in ipairs(outputs) do
    if focusedName and out.name == focusedName then
      return out
    end
  end
  for _, out in ipairs(outputs) do
    if out.focused then
      return out
    end
  end
  return outputs[1]
end

local function findOutputForRect(rect)
  if type(rect) ~= "table" then
    return findFocusedOutput()
  end
  local cx = rect.x + rect.w / 2
  local cy = rect.y + rect.h / 2
  local outputs = getOutputs()
  for _, out in ipairs(outputs) do
    local ox = tonumber(out.x) or 0
    local oy = tonumber(out.y) or 0
    local ow = tonumber(out.width) or 0
    local oh = tonumber(out.height) or 0
    if cx >= ox and cx < ox + ow and cy >= oy and cy < oy + oh then
      return out
    end
  end
  return findFocusedOutput()
end

local function currentElapsedSec()
  if recordState == "idle" or recordStartMs <= 0 then
    return 0
  end
  return math.max(0, math.floor((nowMs() - recordStartMs) / 1000))
end

local function nextFilePath(dirSetting, pattern, ext)
  local expanded = noctalia.expandPath(dirSetting)
  if expanded:sub(-1) == "/" then
    expanded = expanded:sub(1, -2)
  end
  noctalia.mkdirAll(expanded)
  local stem = noctalia.formatTime(pattern)
  return string.format("%s/%s.%s", expanded, stem, ext)
end


local function publishOverlayStates()
  local regionActive = cfg.record_overlay_enabled and recordState ~= "idle" and recordGeometry ~= nil
  if regionActive then
    if lastRegionGeometry ~= recordGeometry then
      lastRegionGeometry = recordGeometry
      noctalia.state.set(REGION_KEY, { geometry = recordGeometry })
    end
    if not regionLayerShown and noctalia.layer then
      regionLayerShown = true
      safeLayerCall(noctalia.layer.show, REGION_LAYER_ID)
    end
  else
    if lastRegionGeometry ~= nil then
      lastRegionGeometry = nil
      noctalia.state.set(REGION_KEY, nil)
    end
    if regionLayerShown and noctalia.layer then
      regionLayerShown = false
      safeLayerCall(noctalia.layer.hide, REGION_LAYER_ID)
    end
  end

  local pillActive = cfg.record_overlay_enabled and recordState ~= "idle"
  if pillActive then
    local targetOut = recordTargetOutput or findOutputForRect(recordRect)
    local preferred = pillCornerOverride or cfg.record_pill_position
    local placement = state.computePillPlacement(
      recordMode or "fullscreen",
      recordRect,
      targetOut,
      preferred,
      uiScale(),
      pillCornerOverride ~= nil
    )
    local outName = (targetOut and targetOut.name) or "focused"
    local sig = table.concat({
      outName,
      table.concat(placement.anchors or {}, ","),
      tostring(placement.margins.top or ""),
      tostring(placement.margins.right or ""),
      tostring(placement.margins.bottom or ""),
      tostring(placement.margins.left or ""),
    }, "|")
    if sig ~= lastPillConfigSig and noctalia.layer and noctalia.layer.configure then
      lastPillConfigSig = sig
      safeLayerCall(noctalia.layer.configure, PILL_LAYER_ID, {
        anchors = placement.anchors,
        margins = placement.margins,
        output = outName,
      })
    end
    noctalia.state.set(PILL_KEY, {
      visible = true,
      state = recordState,
      mode = recordMode or "fullscreen",
      geometry = recordGeometry,
      elapsedSec = currentElapsedSec(),
      isMicMuted = isMicMuted,
    })
    if not pillLayerShown and noctalia.layer then
      pillLayerShown = true
      safeLayerCall(noctalia.layer.show, PILL_LAYER_ID)
    end
  else
    lastPillConfigSig = nil
    noctalia.state.set(PILL_KEY, nil)
    if pillLayerShown and noctalia.layer then
      pillLayerShown = false
      safeLayerCall(noctalia.layer.hide, PILL_LAYER_ID)
    end
  end
end

local function publishState()
  noctalia.state.set(STATE_KEY, {
    busy = activity ~= "idle",
    activity = activity,
    recordState = recordState,
    recordMode = recordMode,
    recordGeometry = recordGeometry,
    elapsedSec = currentElapsedSec(),
    isMicMuted = isMicMuted,
    gsrAvailable = gsrAvailable,
    hideWidgetWhenIdle = cfg.hide_widget_when_idle,
    activeRecordPath = activeRecordPath,
    history = history,
  })
end

local function saveAndPublishHistory()
  storage.saveHistory(dataDir, history)
  publishState()
end

local function addHistoryItem(item)
  history = state.pushHistoryItem(history, item, cfg.history_limit)
  saveAndPublishHistory()
end

local function updateHistoryItem(itemId, updater)
  local changed = false
  local nextList = {}
  for _, item in ipairs(history) do
    if item.id == itemId then
      local copy = {}
      for k, v in pairs(item) do
        copy[k] = v
      end
      updater(copy)
      table.insert(nextList, copy)
      changed = true
    else
      table.insert(nextList, item)
    end
  end
  if changed then
    history = nextList
    saveAndPublishHistory()
  end
end

local function findHistoryItem(itemId)
  for _, item in ipairs(history) do
    if item.id == itemId then
      return item
    end
  end
  return nil
end

local function restoreMicAfterRecord()
  local shouldRestore = autoMutedMicForRecord and not micToggledDuringRecord
  autoMutedMicForRecord = false
  micToggledDuringRecord = false
  if shouldRestore and noctalia.commandExists("wpctl") then
    isMicMuted = false
    noctalia.runAsync(commands.buildMicSetMuteCommand(false), nil, 3000)
  end
end

local function setRecordState(nextState)
  if recordState == nextState then
    return
  end
  recordState = nextState
  stateGeneration = stateGeneration + 1
  if nextState == "idle" then
    restoreMicAfterRecord()
    recordMode = nil
    recordRect = nil
    recordGeometry = nil
    recordTargetOutput = nil
    recordStartMs = 0
    maxRecordSec = nil
    activeRecordPath = nil
    pillCornerOverride = nil
  end
  publishOverlayStates()
  publishState()
end

local function checkGsrAvailable()
  if noctalia.commandExists("gpu-screen-recorder") then
    return true
  end
  if noctalia.commandExists("flatpak") and noctalia.flatpakAppInstalled and noctalia.flatpakAppInstalled("com.dec05eba.gpu_screen_recorder") then
    return true
  end
  return false
end

local function refreshMicStatus()
  if not noctalia.commandExists("wpctl") then
    return
  end
  noctalia.runAsync(commands.buildMicStatusCommand(), function(res)
    if res and res.exitCode == 0 then
      local muted = tostring(res.stdout or ""):find("[MUTED]", 1, true) ~= nil
      if muted ~= isMicMuted then
        isMicMuted = muted
        if recordState ~= "idle" then
          publishOverlayStates()
        end
        publishState()
      end
    end
  end, 3000)
end

local function autoMuteMicOnRecordStart()
  if not noctalia.commandExists("wpctl") then
    return
  end
  noctalia.runAsync(commands.buildMicAutoMuteOnStartCommand(), function(res)
    if recordState == "idle" then
      return
    end
    if res and res.exitCode == 0 then
      local out = noctalia.string and noctalia.string.trim(res.stdout or "") or tostring(res.stdout or "")
      if out:find("MUTED_NOW", 1, true) ~= nil then
        autoMutedMicForRecord = true
        if not isMicMuted then
          isMicMuted = true
          publishOverlayStates()
          publishState()
        end
      elseif out:find("WAS_MUTED", 1, true) ~= nil then
        autoMutedMicForRecord = false
        if not isMicMuted then
          isMicMuted = true
          publishOverlayStates()
          publishState()
        end
      end
    end
  end, 3000)
end

local function toggleMic()
  if not noctalia.commandExists("wpctl") then
    return
  end
  if recordState ~= "idle" then
    micToggledDuringRecord = true
  end
  isMicMuted = not isMicMuted
  if recordState ~= "idle" then
    publishOverlayStates()
  end
  publishState()
  noctalia.runAsync(commands.buildMicToggleCommand(), function(res)
    if res and res.exitCode == 0 and type(res.stdout) == "string" and res.stdout ~= "" then
      isMicMuted = res.stdout:find("[MUTED]", 1, true) ~= nil
      if recordState ~= "idle" then
        publishOverlayStates()
      end
      publishState()
    end
  end, 3000)
end

-- ── Region Picker & Active Window ─────────────────────────────────────────────

local function canUseQuickshellPicker()
  if cfg.region_backend ~= "quickshell" then
    return false, ""
  end
  local configured = noctalia.string and noctalia.string.trim(cfg.quickshell_selector_path or "") or ""
  local selectorPath = ""
  if configured ~= "" then
    selectorPath = noctalia.expandPath(configured)
  elseif noctalia.pluginDir then
    local pdir = noctalia.pluginDir()
    if type(pdir) == "string" and pdir ~= "" then
      selectorPath = pdir .. "/quickshell/region-selector.qml"
    end
  end
  if selectorPath ~= "" and noctalia.fileExists(selectorPath) and noctalia.commandExists("quickshell") then
    return true, selectorPath
  end
  return false, selectorPath
end

local PANEL_CLOSE_DELAY_SEC = 0.22

local function pickRegionAsync(modeLabel, freezePath, callback, sleepBeforeSec)
  if activity ~= "idle" then
    if freezePath and freezePath ~= "" then
      noctalia.removeFile(freezePath)
    end
    sendError(tr("notify.busy_title"), tr("notify.busy_body"))
    callback(nil, nil, true, false)
    return
  end

  local useQs, selectorPath = canUseQuickshellPicker()
  if not useQs and not noctalia.commandExists("slurp") then
    if freezePath and freezePath ~= "" then
      noctalia.removeFile(freezePath)
    end
    sendError(tr("notify.picker_missing"), tr("notify.picker_missing"))
    callback(nil, nil, true, false)
    return
  end

  local outFile = tmpDir .. "/region_" .. uniqueId("sel") .. ".txt"
  local focusedOut = findFocusedOutput()
  local cmd = commands.buildRegionPickerCommand({
    backend = useQs and "quickshell" or "slurp",
    selectorPath = selectorPath,
    selectorExists = useQs,
    outFile = outFile,
    modeLabel = modeLabel,
    freezeImage = freezePath,
    logFile = pickerLogFile,
    sleepBeforeSec = sleepBeforeSec,
  })

  activity = "picking"
  publishState()

  local ok = noctalia.runAsync(cmd, function(res)
    activity = "idle"
    publishState()

    if not res or res.exitCode ~= 0 then
      if freezePath and freezePath ~= "" then
        noctalia.removeFile(freezePath)
      end
      callback(nil, nil, true, useQs)
      return
    end

    local localRect = state.parseGeometry(res.stdout)
    if not localRect then
      if freezePath and freezePath ~= "" then
        noctalia.removeFile(freezePath)
      end
      callback(nil, nil, true, useQs)
      return
    end

    local globalRect = localRect
    local cropRect = localRect
    if useQs and focusedOut then
      globalRect = state.offsetGeometry(localRect, focusedOut)
      cropRect = state.scaleCropRect(localRect, focusedOut)
    end

    callback(globalRect, cropRect, false, useQs)
  end, 60000)

  if not ok then
    activity = "idle"
    if freezePath and freezePath ~= "" then
      noctalia.removeFile(freezePath)
    end
    publishState()
    callback(nil, nil, true, useQs)
  end
end

local function getActiveWindowRectAsync(callback)
  if not noctalia.commandExists("hyprctl") then
    sendError(tr("notify.screenshot_failed_title"), tr("notify.no_active_window"))
    callback(nil)
    return
  end

  noctalia.runAsync("hyprctl activewindow -j", function(res)
    if not res or res.exitCode ~= 0 then
      sendError(tr("notify.screenshot_failed_title"), tr("notify.no_active_window"))
      callback(nil)
      return
    end

    local decoded, err = noctalia.json.decode(res.stdout or "")
    if err or type(decoded) ~= "table" or type(decoded.at) ~= "table" or type(decoded.size) ~= "table" then
      sendError(tr("notify.screenshot_failed_title"), tr("notify.no_active_window"))
      callback(nil)
      return
    end

    local x = tonumber(decoded.at[1])
    local y = tonumber(decoded.at[2])
    local w = tonumber(decoded.size[1])
    local h = tonumber(decoded.size[2])
    if not x or not y or not w or not h or w <= 0 or h <= 0 then
      sendError(tr("notify.screenshot_failed_title"), tr("notify.no_active_window"))
      callback(nil)
      return
    end

    callback({
      x = math.floor(x),
      y = math.floor(y),
      w = math.floor(w),
      h = math.floor(h),
    })
  end, 5000)
end

-- ── Screenshot Actions ────────────────────────────────────────────────────────

local function saveTempScreenshotToFinal(itemId, tempPath)
  if type(tempPath) ~= "string" or tempPath == "" or not noctalia.fileExists(tempPath) then
    return
  end
  local finalPath = nextFilePath(cfg.screenshot_dir, cfg.screenshot_filename_pattern, "png")
  local cpCmd = "cp " .. commands.shellQuote(tempPath) .. " " .. commands.shellQuote(finalPath)
  noctalia.runAsync(cpCmd, function(res)
    if not res or res.exitCode ~= 0 or not noctalia.fileExists(finalPath) then
      sendError(tr("notify.screenshot_failed_title"), tr("notify.screenshot_failed_body"))
      return
    end

    noctalia.removeFile(tempPath)
    if itemId then
      updateHistoryItem(itemId, function(it)
        it.path = finalPath
        it.saved = true
        it.title = basename(finalPath)
      end)
    end

    sendNotify(tr("notify.screenshot_saved_title"), basename(finalPath), {
      { id = "annotate", label = tr("notify.action_annotate"), glyph = "pencil", variant = "outline" },
      { id = "open", label = tr("notify.action_open"), glyph = "external-link", variant = "outline" },
      { id = "reveal", glyph = "folder", variant = "ghost", tooltip = tr("notify.action_reveal") },
      { id = "delete", glyph = "trash", variant = "ghost", tooltip = tr("notify.action_delete") },
    }, { itemId = itemId, path = finalPath, saved = true }, { kind = "screenshot", imagePath = finalPath })
  end, 5000)
end

local function annotateScreenshot(itemId, sourcePath, isSaved)
  if type(sourcePath) ~= "string" or sourcePath == "" or not noctalia.fileExists(sourcePath) then
    sendError(tr("notify.screenshot_failed_title"), tr("notify.screenshot_failed_body"))
    return
  end

  local outputPath = isSaved and sourcePath or nextFilePath(cfg.screenshot_dir, cfg.screenshot_filename_pattern, "png")
  local cmd = commands.buildAnnotatorCommand(cfg.screenshot_editor, sourcePath, outputPath)
  noctalia.runAsync(cmd, function(_)
    if not isSaved and noctalia.fileExists(outputPath) then
      noctalia.removeFile(sourcePath)
      if itemId then
        updateHistoryItem(itemId, function(it)
          it.path = outputPath
          it.saved = true
          it.title = basename(outputPath)
        end)
      end
    end
  end, 60000)
end

local function finalizeScreenshot(capturePath, mode, autoSave)
  if not noctalia.fileExists(capturePath) then
    sendError(tr("notify.screenshot_failed_title"), tr("notify.screenshot_failed_body"))
    return
  end

  noctalia.runAsync(commands.buildClipboardImageCommand(capturePath), nil, 5000)

  local itemId = uniqueId("shot")
  local title = autoSave and basename(capturePath) or (mode == "area" and "Area Screenshot" or "Screenshot")
  addHistoryItem({
    id = itemId,
    kind = "screenshot",
    mode = mode,
    title = title,
    path = capturePath,
    saved = autoSave,
    timestamp = nowSec(),
    timeDisplay = noctalia.formatTime("%H:%M"),
  })

  if autoSave then
    sendNotify(tr("notify.screenshot_saved_title"), basename(capturePath), {
      { id = "annotate", label = tr("notify.action_annotate"), glyph = "pencil", variant = "outline" },
      { id = "open", label = tr("notify.action_open"), glyph = "external-link", variant = "outline" },
      { id = "reveal", glyph = "folder", variant = "ghost", tooltip = tr("notify.action_reveal") },
      { id = "delete", glyph = "trash", variant = "ghost", tooltip = tr("notify.action_delete") },
    }, { itemId = itemId, path = capturePath, saved = true }, { kind = "screenshot", imagePath = capturePath })
  else
    sendNotify(tr("notify.screenshot_taken_title"), tr("notify.screenshot_taken_clipboard"), {
      { id = "save", label = tr("notify.action_save"), glyph = "device-floppy", variant = "primary" },
      { id = "annotate", label = tr("notify.action_annotate"), glyph = "pencil", variant = "outline" },
      { id = "open_panel", glyph = "layout-sidebar", variant = "ghost", tooltip = tr("notify.action_open_panel") },
    }, { itemId = itemId, path = capturePath, saved = false }, { kind = "screenshot", imagePath = capturePath })
  end
end

local function captureFullscreen(payload, fromPanel)
  if activity ~= "idle" then
    sendError(tr("notify.busy_title"), tr("notify.busy_body"))
    return
  end

  local autoSave = cfg.screenshot_auto_save
  local outPath = autoSave and nextFilePath(cfg.screenshot_dir, cfg.screenshot_filename_pattern, "png")
    or (tmpDir .. "/" .. uniqueId("shot_fs") .. ".png")

  local outputName = nil
  if payload ~= "all" then
    local focused = findFocusedOutput()
    if focused and focused.name ~= "" then
      outputName = focused.name
    end
  end

  activity = "processing"
  publishState()

  local cmd = commands.buildGrimCaptureCommand(outPath, {
    outputName = outputName,
    sleepBeforeSec = fromPanel and PANEL_CLOSE_DELAY_SEC or nil,
  })
  noctalia.runAsync(cmd, function(res)
    activity = "idle"
    publishState()
    if not res or res.exitCode ~= 0 then
      noctalia.removeFile(outPath)
      sendError(tr("notify.screenshot_failed_title"), tr("notify.screenshot_failed_body"))
      return
    end
    finalizeScreenshot(outPath, "fullscreen", autoSave)
  end, 10000)
end

local function captureActiveWindow(fromPanel)
  if activity ~= "idle" then
    sendError(tr("notify.busy_title"), tr("notify.busy_body"))
    return
  end

  getActiveWindowRectAsync(function(rect)
    if not rect then
      return
    end
    local autoSave = cfg.screenshot_auto_save
    local outPath = autoSave and nextFilePath(cfg.screenshot_dir, cfg.screenshot_filename_pattern, "png")
      or (tmpDir .. "/" .. uniqueId("shot_win") .. ".png")

    activity = "processing"
    publishState()

    local cmd = commands.buildGrimCaptureCommand(outPath, {
      geometry = state.formatGrimGeometry(rect),
      sleepBeforeSec = fromPanel and PANEL_CLOSE_DELAY_SEC or nil,
    })
    noctalia.runAsync(cmd, function(res)
      activity = "idle"
      publishState()
      if not res or res.exitCode ~= 0 then
        noctalia.removeFile(outPath)
        sendError(tr("notify.screenshot_failed_title"), tr("notify.screenshot_failed_body"))
        return
      end
      finalizeScreenshot(outPath, "active", autoSave)
    end, 10000)
  end)
end

local function captureArea(payload, fromPanel)
  if activity ~= "idle" then
    sendError(tr("notify.busy_title"), tr("notify.busy_body"))
    return
  end

  local useQs, _ = canUseQuickshellPicker()
  local wantFreeze = cfg.screenshot_freeze
  if payload == "freeze" then
    wantFreeze = true
  elseif payload == "nofreeze" then
    wantFreeze = false
  end
  local shouldFreeze = wantFreeze and useQs

  local autoSave = cfg.screenshot_area_auto_save
  local outPath = autoSave and nextFilePath(cfg.screenshot_dir, cfg.screenshot_filename_pattern, "png")
    or (tmpDir .. "/" .. uniqueId("shot_area") .. ".png")

  local function runPicker(freezePath, pickerDelay)
    pickRegionAsync("Screenshot", freezePath, function(globalRect, cropRect, cancelled, _)
      if cancelled or not globalRect then
        return
      end

      activity = "processing"
      publishState()

      local capCmd
      if freezePath and noctalia.fileExists(freezePath) then
        capCmd = commands.buildCropFreezeCommand(freezePath, outPath, cropRect)
      else
        capCmd = commands.buildGrimCaptureCommand(outPath, {
          geometry = state.formatGrimGeometry(globalRect),
          compressionLevel = 1,
          sleepBeforeSec = 0.08,
        })
      end

      noctalia.runAsync(capCmd, function(res)
        activity = "idle"
        publishState()
        if not res or res.exitCode ~= 0 then
          noctalia.removeFile(outPath)
          sendError(tr("notify.screenshot_failed_title"), tr("notify.screenshot_failed_body"))
          return
        end
        finalizeScreenshot(outPath, "area", autoSave)
      end, 10000)
    end, pickerDelay)
  end

  if shouldFreeze then
    local freezePath = tmpDir .. "/" .. uniqueId("freeze") .. ".png"
    local focused = findFocusedOutput()
    local freezeCmd = commands.buildFreezeCaptureCommand(
      freezePath,
      focused and focused.name or nil,
      fromPanel and PANEL_CLOSE_DELAY_SEC or nil
    )
    noctalia.runAsync(freezeCmd, function(res)
      if res and res.exitCode == 0 and noctalia.fileExists(freezePath) then
        runPicker(freezePath, nil)
      else
        noctalia.removeFile(freezePath)
        runPicker(nil, nil)
      end
    end, 5000)
  else
    runPicker(nil, fromPanel and PANEL_CLOSE_DELAY_SEC or nil)
  end
end

-- ── OCR & QR Actions ──────────────────────────────────────────────────────────

local function runOcrScan(fromPanel)
  pickRegionAsync("OCR Scan", nil, function(globalRect, _, cancelled, _)
    if cancelled or not globalRect then
      return
    end

    local scanId = uniqueId("ocr")
    local rawImg = tmpDir .. "/" .. scanId .. ".png"
    local procImg = tmpDir .. "/" .. scanId .. "_proc.png"

    activity = "processing"
    publishState()

    local grabCmd = commands.buildGrimCaptureCommand(rawImg, {
      geometry = state.formatGrimGeometry(globalRect),
      sleepBeforeSec = 0.08,
    })

    noctalia.runAsync(grabCmd, function(grabRes)
      if not grabRes or grabRes.exitCode ~= 0 or not noctalia.fileExists(rawImg) then
        activity = "idle"
        publishState()
        noctalia.removeFile(rawImg)
        sendError(tr("notify.ocr_failed_title"), tr("notify.screenshot_failed_body"))
        return
      end

      local ocrCmd = commands.buildOcrPipelineCommand({
        imagePath = rawImg,
        processedPath = procImg,
        languages = cfg.ocr_languages,
        preprocess = cfg.ocr_preprocess,
      })

      noctalia.runAsync(ocrCmd, function(ocrRes)
        activity = "idle"
        publishState()

        local extracted = noctalia.string.trim((ocrRes and ocrRes.stdout) or "")
        if (not ocrRes or ocrRes.exitCode ~= 0) and extracted == "" then
          sendError(tr("notify.ocr_failed_title"), tr("notify.ocr_failed_title"))
          return
        end

        if extracted == "" then
          sendNotify(tr("notify.ocr_empty_title"), tr("notify.ocr_empty_body"), nil, nil, { kind = "ocr" })
          return
        end

        local textPath = ocrDir .. "/" .. scanId .. ".txt"
        noctalia.writeFile(textPath, extracted .. "\n")

        if cfg.ocr_auto_copy then
          noctalia.copyToClipboard(extracted, "text/plain")
        end

        local preview = state.truncatePreview(extracted, 5, 220)
        addHistoryItem({
          id = scanId,
          kind = "ocr",
          title = state.truncatePreview(extracted, 1, 48),
          text = extracted,
          textPath = textPath,
          preview = preview,
          timestamp = nowSec(),
          timeDisplay = noctalia.formatTime("%H:%M"),
        })

        if cfg.ocr_open_result == "panel" then
          noctalia.togglePanel(PANEL_ID)
        elseif cfg.ocr_open_result == "editor" then
          noctalia.runAsync(commands.buildOpenTextEditorCommand(cfg.ocr_editor_command, textPath), nil, 5000)
        end

        local body = (cfg.ocr_auto_copy and (tr("notify.ocr_done_copied") .. "\n\n") or "") .. preview
        sendNotify(tr("notify.ocr_done_title"), body, {
          { id = "open_editor", label = tr("notify.action_open_editor"), glyph = "edit", variant = "primary" },
          { id = "open_panel", label = tr("notify.action_open_panel"), glyph = "layout-sidebar", variant = "outline" },
        }, { itemId = scanId, text = extracted, textPath = textPath }, { kind = "ocr" })
      end, 30000)
    end, 10000)
  end, fromPanel and PANEL_CLOSE_DELAY_SEC or nil)
end

local function runQrScan(fromPanel)
  pickRegionAsync("QR Code Scan", nil, function(globalRect, _, cancelled, _)
    if cancelled or not globalRect then
      return
    end

    local scanId = uniqueId("qr")
    local rawImg = tmpDir .. "/" .. scanId .. ".png"

    activity = "processing"
    publishState()

    local grabCmd = commands.buildGrimCaptureCommand(rawImg, {
      geometry = state.formatGrimGeometry(globalRect),
      sleepBeforeSec = 0.08,
    })

    noctalia.runAsync(grabCmd, function(grabRes)
      if not grabRes or grabRes.exitCode ~= 0 or not noctalia.fileExists(rawImg) then
        activity = "idle"
        publishState()
        noctalia.removeFile(rawImg)
        sendError(tr("notify.qr_failed_title"), tr("notify.screenshot_failed_body"))
        return
      end

      noctalia.runAsync(commands.buildQrScanCommand(rawImg), function(qrRes)
        activity = "idle"
        publishState()

        local qrText = noctalia.string.trim((qrRes and qrRes.stdout) or "")
        local rc = qrRes and qrRes.exitCode or 1

        if rc == 0 and qrText ~= "" then
          local isUrl = state.isHttpUrl(qrText)
          if cfg.qr_auto_copy then
            noctalia.copyToClipboard(qrText, "text/plain")
          end

          local preview = state.truncatePreview(qrText, 3, 150)
          addHistoryItem({
            id = scanId,
            kind = "qr",
            title = state.truncatePreview(qrText, 1, 48),
            text = qrText,
            preview = preview,
            isUrl = isUrl,
            timestamp = nowSec(),
            timeDisplay = noctalia.formatTime("%H:%M"),
          })

          if isUrl and cfg.qr_open_url == "auto" then
            noctalia.runAsync("xdg-open " .. commands.shellQuote(qrText), nil, 5000)
          elseif cfg.qr_open_url == "panel" then
            noctalia.togglePanel(PANEL_ID)
          end

          local actions = {}
          if isUrl then
            table.insert(actions, { id = "open_url", label = tr("notify.action_open_url"), glyph = "world", variant = "primary" })
          end
          table.insert(actions, { id = "open_panel", label = tr("notify.action_open_panel"), glyph = "layout-sidebar", variant = "outline" })

          local body = (cfg.qr_auto_copy and (tr("notify.ocr_done_copied") .. "\n") or "") .. preview
          sendNotify(tr("notify.qr_done_title"), body, actions, { itemId = scanId, text = qrText, url = isUrl and qrText or nil }, { kind = "qr" })
        elseif rc == 4 or rc == 0 then
          sendNotify(tr("notify.qr_empty_title"), tr("notify.qr_empty_body"), nil, nil, { kind = "qr" })
        else
          sendError(tr("notify.qr_failed_title"), tr("notify.qr_failed_title"))
        end
      end, 10000)
    end, 10000)
  end, fromPanel and PANEL_CLOSE_DELAY_SEC or nil)
end

-- ── Screen Recording & Instant Replay ─────────────────────────────────────────

local function logGsrTail(reason)
  local contents = noctalia.readFile(gsrLogFile)
  if type(contents) ~= "string" or contents == "" then
    log(reason .. "; no gpu-screen-recorder output captured")
    return
  end
  if #contents > 1500 then
    contents = contents:sub(-1500)
  end
  log(reason .. "; gpu-screen-recorder output:")
  for line in contents:gmatch("[^\n]+") do
    log("  " .. line)
  end
end

local function verifyAndFinalizeRecording(savedPath, notifyIfMissing)
  if type(savedPath) ~= "string" or savedPath == "" then
    return
  end
  noctalia.runAsync("sleep 0.5; test -s " .. commands.shellQuote(savedPath), function(res)
    if not res or res.exitCode ~= 0 then
      if notifyIfMissing then
        logGsrTail("recording stopped early without output")
        sendError(tr("notify.record_failed_title"), tr("notify.record_stopped_early"))
      end
      return
    end

    if cfg.record_copy_to_clipboard then
      noctalia.copyToClipboard(state.encodeFileUri(savedPath), "text/uri-list")
    end

    local itemId = uniqueId("rec")
    addHistoryItem({
      id = itemId,
      kind = "recording",
      title = basename(savedPath),
      path = savedPath,
      saved = true,
      timestamp = nowSec(),
      timeDisplay = noctalia.formatTime("%H:%M"),
    })

    sendNotify(tr("notify.record_saved_title"), basename(savedPath), {
      { id = "open", label = tr("notify.action_open"), glyph = "external-link", variant = "primary" },
      { id = "reveal", label = tr("notify.action_reveal"), glyph = "folder", variant = "outline" },
      { id = "delete", glyph = "trash", variant = "ghost", tooltip = tr("notify.action_delete") },
    }, { itemId = itemId, path = savedPath, saved = true }, { kind = "recording" })
  end, 5000)
end

local function stopRecording()
  if recordState ~= "recording" and recordState ~= "pending" then
    return
  end
  local wasActive = (recordState == "recording")
  local savedPath = activeRecordPath

  noctalia.runAsync(commands.buildSignalGsrCommand("INT", false, 3), nil, 6000)
  stoppingUntilMs = nowMs() + 5000
  setRecordState("idle")

  if wasActive and savedPath then
    verifyAndFinalizeRecording(savedPath, false)
  end
end

local function stopReplay()
  if recordState ~= "replaying" and recordState ~= "replay_pending" then
    return
  end
  noctalia.runAsync(commands.buildSignalGsrCommand("INT", true, 3), nil, 6000)
  stoppingUntilMs = nowMs() + 5000
  setRecordState("idle")
  sendNotify(tr("notify.replay_stopped_title"), tr("notify.replay_stopped_body"), nil, nil, { kind = "replay" })
end

local function stopAnyCapture()
  if recordState == "recording" or recordState == "pending" then
    stopRecording()
  elseif recordState == "replaying" or recordState == "replay_pending" then
    stopReplay()
  end
end

local function saveReplay()
  if recordState ~= "replaying" then
    sendError(tr("notify.replay_saved_title"), tr("notify.replay_missing"))
    return
  end

  local sinceEpoch = nowSec()
  local saveDir = noctalia.expandPath(cfg.record_dir)
  noctalia.runAsync(commands.buildSignalGsrCommand("USR1", true, 0), nil, 3000)

  local findCmd = commands.buildFindLatestReplayCommand(saveDir, cfg.record_container, sinceEpoch)
  local attempts = 15

  local function pollReplay()
    noctalia.runAsync("sleep 0.3; " .. findCmd, function(res)
      local foundPath = noctalia.string.trim((res and res.stdout) or "")
      if foundPath ~= "" and noctalia.fileExists(foundPath) then
        if cfg.record_copy_to_clipboard then
          noctalia.copyToClipboard(state.encodeFileUri(foundPath), "text/uri-list")
        end

        local itemId = uniqueId("rpl")
        addHistoryItem({
          id = itemId,
          kind = "replay",
          title = basename(foundPath),
          path = foundPath,
          saved = true,
          timestamp = nowSec(),
          timeDisplay = noctalia.formatTime("%H:%M"),
        })

        sendNotify(tr("notify.replay_saved_title"), basename(foundPath), {
          { id = "open", label = tr("notify.action_open"), glyph = "external-link", variant = "primary" },
          { id = "reveal", label = tr("notify.action_reveal"), glyph = "folder", variant = "outline" },
          { id = "delete", glyph = "trash", variant = "ghost", tooltip = tr("notify.action_delete") },
        }, { itemId = itemId, path = foundPath, saved = true }, { kind = "replay" })
        return
      end

      attempts = attempts - 1
      if attempts > 0 then
        pollReplay()
      else
        sendNotify(tr("notify.replay_saved_title"), saveDir, nil, nil, { kind = "replay" })
      end
    end, 3000)
  end

  pollReplay()
end

local function launchGsr(mode, captureTarget, rect, targetOut, isReplay, durationSec)
  local saveDir = noctalia.expandPath(cfg.record_dir)
  noctalia.mkdirAll(saveDir)

  local outPath = nil
  if not isReplay then
    outPath = nextFilePath(cfg.record_dir, cfg.record_filename_pattern, cfg.record_container)
  end

  local cleanRect = rect and state.ensureEvenRect(rect) or nil
  recordMode = mode
  recordRect = cleanRect
  recordGeometry = cleanRect and state.formatGsrRegion(cleanRect) or nil
  recordTargetOutput = targetOut
  recordStartMs = nowMs()
  maxRecordSec = (not isReplay and durationSec and durationSec > 0) and durationSec or nil
  activeRecordPath = outPath
  autoMutedMicForRecord = false
  micToggledDuringRecord = false
  pillCornerOverride = nil
  pendingSinceTick = tickCount
  stoppingUntilMs = 0
  setRecordState(isReplay and "replay_pending" or "pending")
  if cfg.record_mute_mic_on_start and (cfg.record_audio_source == "both" or cfg.record_audio_source == "default_input") then
    autoMuteMicOnRecordStart()
  else
    refreshMicStatus()
  end

  local gsrCmd = commands.buildGsrCommand({
    mode = mode,
    captureTarget = captureTarget,
    regionGeometry = recordGeometry,
    outputPath = outPath,
    saveDir = saveDir,
    isReplay = isReplay,
    replayDuration = cfg.record_replay_duration,
    fps = cfg.record_fps,
    videoCodec = cfg.record_video_codec,
    quality = cfg.record_quality,
    container = cfg.record_container,
    audioSource = cfg.record_audio_source,
    audioCodec = cfg.record_audio_codec,
    showCursor = cfg.record_show_cursor,
    logFile = gsrLogFile,
  })

  if not noctalia.runAsync(gsrCmd) then
    setRecordState("idle")
    sendError(tr("notify.record_failed_title"), tr("notify.record_stopped_early"))
  end
end

local function startCapture(mode, isReplay, durationSec, fromPanel)
  if recordState ~= "idle" then
    stopAnyCapture()
    return
  end

  if not gsrAvailable then
    gsrAvailable = checkGsrAvailable()
    if not gsrAvailable then
      sendError(tr("notify.record_failed_title"), tr("notify.record_missing"))
      publishState()
      return
    end
  end

  if mode == "fullscreen" then
    local focused = findFocusedOutput()
    local target = (focused and focused.name ~= "") and focused.name or "screen"
    launchGsr("fullscreen", target, nil, focused, isReplay, durationSec)
  elseif mode == "area" then
    pickRegionAsync("Screen Record", nil, function(globalRect, _, cancelled, _)
      if cancelled or not globalRect then
        return
      end
      if recordState ~= "idle" then
        return
      end
      local targetOut = findOutputForRect(globalRect)
      launchGsr("area", "region", globalRect, targetOut, isReplay, durationSec)
    end, fromPanel and PANEL_CLOSE_DELAY_SEC or nil)
  elseif mode == "active" then
    getActiveWindowRectAsync(function(rect)
      if not rect then
        return
      end
      if recordState ~= "idle" then
        return
      end
      local targetOut = findOutputForRect(rect)
      launchGsr("active", "region", rect, targetOut, isReplay, durationSec)
    end)
  end
end

-- ── Process State Supervision ─────────────────────────────────────────────────

local function detectProcessStateAsync(callback)
  if not noctalia.processMatches then
    callback(nil)
    return
  end

  local pending = 2
  local found = false

  local function confirm()
    local pattern = GSR_PROC_PATTERN .. " |" .. LAUNCHER_PATTERN
    local ok = noctalia.runAsync({ "pgrep", "-af", "--", pattern }, function(res)
      local out = (res and res.stdout) or ""
      if out:find(" -r ", 1, true) then
        callback("replaying")
      elseif out:find(" -w ", 1, true) or out:find(" -o ", 1, true) then
        callback("recording")
      else
        callback(nil)
      end
    end, 3000)
    if not ok then
      callback(nil)
    end
  end

  local function finish(matched)
    found = found or matched
    pending = pending - 1
    if pending > 0 then
      return
    end
    if found then
      confirm()
    else
      callback(nil)
    end
  end

  local ok1 = noctalia.processMatches(finish, "gpu-screen-recorder")
  if not ok1 then
    finish(false)
  end
  local ok2 = noctalia.processMatches(finish, "com.dec05eba.gpu_screen_recorder")
  if not ok2 then
    finish(false)
  end
end

local function handleDetectedProcessState(procState)
  if recordState == "pending" then
    if tickCount - pendingSinceTick >= PENDING_TICKS then
      if procState == "recording" then
        setRecordState("recording")
      else
        logGsrTail("recording failed to start")
        setRecordState("idle")
        sendError(tr("notify.record_failed_title"), tr("notify.record_stopped_early"))
      end
    end
  elseif recordState == "replay_pending" then
    if tickCount - pendingSinceTick >= PENDING_TICKS then
      if procState == "replaying" then
        setRecordState("replaying")
      else
        logGsrTail("replay buffer failed to start")
        setRecordState("idle")
        sendError(tr("notify.record_failed_title"), tr("notify.record_stopped_early"))
      end
    end
  elseif recordState == "recording" then
    if procState ~= "recording" then
      local savedPath = activeRecordPath
      setRecordState("idle")
      verifyAndFinalizeRecording(savedPath, true)
    end
  elseif recordState == "replaying" then
    if procState ~= "replaying" then
      logGsrTail("replay buffer stopped unexpectedly")
      setRecordState("idle")
      sendNotify(tr("notify.replay_stopped_title"), tr("notify.replay_stopped_body"), nil, nil, { kind = "replay" })
    end
  elseif recordState == "idle" then
    if procState == nil then
      stoppingUntilMs = 0
    elseif nowMs() >= stoppingUntilMs then
      recordMode = "fullscreen"
      recordStartMs = nowMs()
      setRecordState(procState)
    end
  end
end

local function requestProcessStateCheck()
  if processCheckPending then
    return
  end
  processCheckPending = true
  local gen = stateGeneration
  detectProcessStateAsync(function(procState)
    processCheckPending = false
    if gen ~= stateGeneration then
      return
    end
    if procState ~= nil then
      gsrAvailable = true
    end
    handleDetectedProcessState(procState)
  end)
end

-- ── Item & History Actions ────────────────────────────────────────────────────

local function copyItemToClipboard(item)
  if not item then
    return
  end
  if item.kind == "screenshot" and type(item.path) == "string" and noctalia.fileExists(item.path) then
    noctalia.runAsync(commands.buildClipboardImageCommand(item.path), nil, 5000)
  elseif (item.kind == "ocr" or item.kind == "qr") and type(item.text) == "string" then
    noctalia.copyToClipboard(item.text, "text/plain")
  elseif (item.kind == "recording" or item.kind == "replay") and type(item.path) == "string" then
    noctalia.copyToClipboard(state.encodeFileUri(item.path), "text/uri-list")
  end
end

local function deleteItemFileAndRemove(itemId, explicitPath)
  local item = itemId and findHistoryItem(itemId) or nil
  local targetPath = explicitPath or (item and item.path)
  if type(targetPath) == "string" and targetPath ~= "" and noctalia.fileExists(targetPath) then
    noctalia.removeFile(targetPath)
  end
  if item and type(item.textPath) == "string" and item.textPath ~= "" and noctalia.fileExists(item.textPath) then
    noctalia.removeFile(item.textPath)
  end
  if itemId then
    history = state.removeHistoryItem(history, itemId)
    saveAndPublishHistory()
  end
  sendNotify(tr("notify.screenshot_deleted_title"), tr("notify.screenshot_deleted_body"), nil, nil, { kind = "info", silent = true })
end

local function removeHistoryOnly(itemId)
  local item = findHistoryItem(itemId)
  if item then
    -- Clean up temporary files owned by unsaved captures or OCR cache; keep user-saved media intact.
    if item.kind == "screenshot" and not item.saved and type(item.path) == "string" and noctalia.fileExists(item.path) then
      noctalia.removeFile(item.path)
    end
    if type(item.textPath) == "string" and item.textPath ~= "" and noctalia.fileExists(item.textPath) then
      noctalia.removeFile(item.textPath)
    end
  end
  history = state.removeHistoryItem(history, itemId)
  saveAndPublishHistory()
end

local function clearAllHistory()
  for _, item in ipairs(history) do
    if item.kind == "screenshot" and not item.saved and type(item.path) == "string" and noctalia.fileExists(item.path) then
      noctalia.removeFile(item.path)
    end
    if type(item.textPath) == "string" and item.textPath ~= "" and noctalia.fileExists(item.textPath) then
      noctalia.removeFile(item.textPath)
    end
  end
  history = {}
  saveAndPublishHistory()
end

-- ── Callbacks & Command Dispatch ──────────────────────────────────────────────

function onNotifyAction(actionId, ctxId)
  local ctx = notifyContextMap[ctxId]
  if type(ctx) ~= "table" then
    if actionId == "open_panel" then
      noctalia.togglePanel(PANEL_ID)
    end
    return
  end

  if actionId == "save" then
    saveTempScreenshotToFinal(ctx.itemId, ctx.path)
  elseif actionId == "annotate" or actionId == "view" then
    annotateScreenshot(ctx.itemId, ctx.path, ctx.saved == true)
  elseif actionId == "open" and type(ctx.path) == "string" then
    noctalia.openPath(ctx.path)
  elseif actionId == "reveal" and type(ctx.path) == "string" then
    noctalia.revealPath(ctx.path)
  elseif actionId == "delete" then
    deleteItemFileAndRemove(ctx.itemId, ctx.path)
  elseif actionId == "open_editor" then
    local textPath = ctx.textPath
    if (type(textPath) ~= "string" or textPath == "" or not noctalia.fileExists(textPath)) and type(ctx.text) == "string" then
      textPath = ocrDir .. "/" .. uniqueId("ocr_edit") .. ".txt"
      noctalia.writeFile(textPath, ctx.text .. "\n")
    end
    if type(textPath) == "string" and textPath ~= "" then
      noctalia.runAsync(commands.buildOpenTextEditorCommand(cfg.ocr_editor_command, textPath), nil, 5000)
    end
  elseif actionId == "open_url" and type(ctx.url) == "string" then
    noctalia.runAsync("xdg-open " .. commands.shellQuote(ctx.url), nil, 5000)
  elseif actionId == "open_panel" then
    noctalia.togglePanel(PANEL_ID)
  end
end

local function dispatchAction(action, payload)
  local fromPanel = type(payload) == "table" and payload.fromPanel == true
  if action == "screenshot_fullscreen" then
    captureFullscreen(type(payload) == "string" and payload or nil, fromPanel)
  elseif action == "screenshot_area" then
    captureArea(type(payload) == "string" and payload or nil, fromPanel)
  elseif action == "screenshot_active" then
    captureActiveWindow(fromPanel)
  elseif action == "ocr_scan" then
    runOcrScan(fromPanel)
  elseif action == "qr_scan" then
    runQrScan(fromPanel)
  elseif action == "record_fullscreen" then
    local maxSec = type(payload) == "table" and payload.maxTime or tonumber(payload)
    startCapture("fullscreen", false, maxSec, fromPanel)
  elseif action == "record_area" then
    local maxSec = type(payload) == "table" and payload.maxTime or tonumber(payload)
    startCapture("area", false, maxSec, fromPanel)
  elseif action == "record_active" then
    local maxSec = type(payload) == "table" and payload.maxTime or tonumber(payload)
    startCapture("active", false, maxSec, fromPanel)
  elseif action == "record_toggle" then
    local mode = "fullscreen"
    if type(payload) == "string" and (payload == "area" or payload == "active" or payload == "fullscreen") then
      mode = payload
    elseif type(payload) == "table" and (payload.mode == "area" or payload.mode == "active" or payload.mode == "fullscreen") then
      mode = payload.mode
    end
    startCapture(mode, false, nil, fromPanel)
  elseif action == "record_stop" then
    stopAnyCapture()
  elseif action == "record_replay_start" then
    local mode = (type(payload) == "string" and (payload == "area" or payload == "active" or payload == "fullscreen")) and payload or "fullscreen"
    startCapture(mode, true, nil, fromPanel)
  elseif action == "record_replay_stop" then
    stopReplay()
  elseif action == "record_replay_toggle" then
    if recordState == "replaying" or recordState == "replay_pending" then
      stopReplay()
    else
      local mode = (type(payload) == "string" and (payload == "area" or payload == "active" or payload == "fullscreen")) and payload or "fullscreen"
      startCapture(mode, true, nil, fromPanel)
    end
  elseif action == "record_replay_save" then
    saveReplay()
  elseif action == "mic_toggle" then
    toggleMic()
  elseif action == "cycle_pill_position" then
    local cur = pillCornerOverride or "auto"
    local nextCorner = PILL_CORNER_CYCLE[1]
    for i, c in ipairs(PILL_CORNER_CYCLE) do
      if c == cur then
        nextCorner = PILL_CORNER_CYCLE[(i % #PILL_CORNER_CYCLE) + 1]
        break
      end
    end
    if recordMode == "fullscreen" and pillCornerOverride == nil and nextCorner == cfg.record_pill_position then
      for i, c in ipairs(PILL_CORNER_CYCLE) do
        if c == nextCorner then
          nextCorner = PILL_CORNER_CYCLE[(i % #PILL_CORNER_CYCLE) + 1]
          break
        end
      end
    end
    pillCornerOverride = (nextCorner ~= "auto") and nextCorner or nil
    publishOverlayStates()
  elseif action == "open_panel" then
    noctalia.togglePanel(PANEL_ID)
  elseif action == "toast_dismiss" then
    dismissToast()
  elseif action == "toast_action" and type(payload) == "table" then
    dismissToast()
    if type(payload.actionId) == "string" then
      onNotifyAction(payload.actionId, payload.context)
    end
  elseif action == "save_item" and type(payload) == "table" then
    local item = findHistoryItem(payload.id)
    if item and not item.saved then
      saveTempScreenshotToFinal(item.id, item.path)
    end
  elseif action == "annotate_item" and type(payload) == "table" then
    local item = findHistoryItem(payload.id)
    if item then
      annotateScreenshot(item.id, item.path, item.saved == true)
    end
  elseif action == "copy_item" and type(payload) == "table" then
    copyItemToClipboard(findHistoryItem(payload.id))
  elseif action == "open_item" and type(payload) == "table" then
    local item = findHistoryItem(payload.id)
    if item and type(item.path) == "string" and noctalia.fileExists(item.path) then
      noctalia.openPath(item.path)
    end
  elseif action == "reveal_item" and type(payload) == "table" then
    local item = findHistoryItem(payload.id)
    if item and type(item.path) == "string" and noctalia.fileExists(item.path) then
      noctalia.revealPath(item.path)
    end
  elseif action == "open_editor_item" and type(payload) == "table" then
    local item = findHistoryItem(payload.id)
    if item then
      local textPath = item.textPath
      if (type(textPath) ~= "string" or textPath == "" or not noctalia.fileExists(textPath)) and type(item.text) == "string" then
        textPath = ocrDir .. "/" .. tostring(item.id) .. ".txt"
        noctalia.writeFile(textPath, item.text .. "\n")
      end
      if type(textPath) == "string" and textPath ~= "" then
        noctalia.runAsync(commands.buildOpenTextEditorCommand(cfg.ocr_editor_command, textPath), nil, 5000)
      end
    end
  elseif action == "open_url_item" and type(payload) == "table" then
    local item = findHistoryItem(payload.id)
    if item and type(item.text) == "string" and state.isHttpUrl(item.text) then
      noctalia.runAsync("xdg-open " .. commands.shellQuote(item.text), nil, 5000)
    end
  elseif action == "delete_item" and type(payload) == "table" then
    deleteItemFileAndRemove(payload.id, nil)
  elseif action == "remove_history_item" and type(payload) == "table" then
    removeHistoryOnly(payload.id)
  elseif action == "clear_history" then
    clearAllHistory()
  else
    log("unknown event: " .. tostring(action))
  end
end

function onIpc(event, payload)
  dispatchAction(event, payload)
end

function update()
  tickCount = tickCount + 1

  if not checkedGsr then
    checkedGsr = true
    gsrAvailable = checkGsrAvailable()
    requestProcessStateCheck()
    refreshMicStatus()
    publishState()
  end

  if recordState ~= "idle" then
    local elapsed = currentElapsedSec()
    if maxRecordSec and maxRecordSec > 0 and recordState == "recording" and elapsed >= maxRecordSec then
      stopRecording()
      return
    end
    if tickCount % MIC_POLL_TICKS == 0 then
      refreshMicStatus()
      publishOverlayStates()
      publishState()
    end
  end

  if tickCount % CHECK_TICKS == 0 then
    requestProcessStateCheck()
  end
end

function onConfigChanged()
  cfg = state.loadConfig(noctalia.getConfig)
  if #history > cfg.history_limit then
    local trimmed = {}
    for i = 1, cfg.history_limit do
      table.insert(trimmed, history[i])
    end
    history = trimmed
    storage.saveHistory(dataDir, history)
  end
  publishOverlayStates()
  publishState()
end

function onEnable()
  cfg = state.loadConfig(noctalia.getConfig)
  gsrAvailable = checkGsrAvailable()
  publishOverlayStates()
  publishState()
end

function onOutputsChanged()
  if recordState ~= "idle" then
    publishOverlayStates()
  end
end

function onExit()
  if recordState ~= "idle" then
    restoreMicAfterRecord()
    noctalia.runAsync(commands.buildSignalGsrCommand("INT", false, 3), nil, 6000)
  end
  if noctalia.layer then
    safeLayerCall(noctalia.layer.hide, REGION_LAYER_ID)
    safeLayerCall(noctalia.layer.hide, PILL_LAYER_ID)
    safeLayerCall(noctalia.layer.hide, TOAST_LAYER_ID)
  end
end

noctalia.state.watch(COMMAND_KEY, function(cmd)
  if type(cmd) ~= "table" then
    return
  end
  local seq = tonumber(cmd.seq)
  if seq then
    if seq <= lastHandledCommandSeq then
      return
    end
    lastHandledCommandSeq = seq
  end
  if type(cmd.action) == "string" then
    dispatchAction(cmd.action, cmd)
  end
end)

gsrAvailable = checkGsrAvailable()
publishOverlayStates()
publishState()
