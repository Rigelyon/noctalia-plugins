--!nonstrict
-- toast_overlay.luau — Custom Wayland [[layer]] toast with image preview, hover-pause, progress bar, and actions.

local TOAST_KEY = "screen_toolkit.toast"
local COMMAND_KEY = "screen_toolkit.command"
local LAYER_ID = "toast_overlay"

local PROGRESS_STEP_MS = 50

local currentToast = nil
local lastRevision = -1
local durationMs = 3000
local remainingMs = 3000
local progressAccumMs = 0
local hoverCount = 0
local commandSeq = 0

local function tr(key, subst)
  if noctalia and noctalia.tr then
    return noctalia.tr(key, subst)
  end
  return key
end

local function sendCommand(payload)
  commandSeq = commandSeq + 1
  local now = (noctalia and noctalia.nowMs) and noctalia.nowMs() or 0
  payload.seq = now + commandSeq
  noctalia.state.set(COMMAND_KEY, payload)
end

local function onElementHover(stateStr)
  if stateStr == "true" then
    hoverCount = hoverCount + 1
  else
    hoverCount = math.max(0, hoverCount - 1)
  end
end

local function kindTheme(kind)
  if kind == "error" then
    return "alert-triangle", "error"
  elseif kind == "screenshot" then
    return "photo", "primary"
  elseif kind == "ocr" then
    return "scan", "secondary"
  elseif kind == "qr" then
    return "qrcode", "tertiary"
  elseif kind == "recording" then
    return "video", "error"
  elseif kind == "replay" then
    return "repeat", "secondary"
  end
  return "camera", "primary"
end

local renderNow

renderNow = function()
  if not layer then
    return
  end

  local t = type(currentToast) == "table" and currentToast or {}
  if not t.visible then
    layer.setNeedsFrameTick(false)
    if noctalia and noctalia.layer then
      pcall(function()
        noctalia.layer.hide(LAYER_ID)
      end)
    end
    return
  end

  local glyphName, accentColor = kindTheme(t.kind)
  local isPaused = hoverCount > 0

  local headerLeft = {
    ui.row({
      width = 24,
      height = 24,
      radius = 7,
      fill = accentColor .. "/0.16",
      align = "center",
      justify = "center",
    }, {
      ui.glyph({ name = glyphName, size = 14, color = accentColor }),
    }),
    ui.label({
      text = tostring(t.title or ""),
      fontSize = 12,
      fontWeight = "bold",
      color = "on_surface",
      maxLines = 1,
      flexGrow = 1,
    }),
  }

  if isPaused and durationMs > 0 then
    table.insert(headerLeft, ui.row({
      fill = "#f59e0b/0.15",
      radius = 4,
      paddingH = 5,
      paddingV = 1,
      align = "center",
    }, {
      ui.label({
        text = tr("toast.paused"),
        fontSize = 10,
        fontWeight = "semibold",
        color = "#f59e0b",
      }),
    }))
  end

  local children = {
    ui.row({ gap = 8, align = "center", justify = "space_between" }, {
      ui.row({ gap = 8, align = "center", flexGrow = 1 }, headerLeft),
      ui.button({
        key = "toast_close",
        glyph = "x",
        glyphSize = 13,
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("toast.dismiss_tooltip"),
        onHover = onElementHover,
        onClick = function()
          sendCommand({ action = "toast_dismiss" })
        end,
      }),
    }),
  }

  if durationMs > 0 then
    local ratio = math.max(0, math.min(1, remainingMs / durationMs))
    table.insert(children, ui.progress({
      key = "toast_progress",
      height = 3,
      radius = 2,
      progress = ratio,
      fill = isPaused and "#f59e0b" or accentColor,
      track = "outline/0.2",
    }))
  end

  local hasImage = type(t.imagePath) == "string" and t.imagePath ~= ""
    and (not noctalia.fileExists or noctalia.fileExists(t.imagePath))
  if hasImage then
    table.insert(children, ui.row({
      key = "toast_image_frame",
      fill = "surface_container",
      border = "outline/0.25",
      borderWidth = 1,
      radius = 8,
      padding = 4,
      align = "center",
      justify = "center",
      onHover = onElementHover,
    }, {
      ui.image({
        key = "toast_image",
        path = t.imagePath,
        width = 326,
        height = 160,
        radius = 6,
        fit = "contain",
        tooltip = tr("toast.image_tooltip"),
        onHover = onElementHover,
        onClick = function()
          sendCommand({
            action = "toast_action",
            actionId = "open",
            context = t.context,
          })
        end,
      }),
    }))
  end

  if type(t.body) == "string" and t.body ~= "" then
    table.insert(children, ui.label({
      text = t.body,
      fontSize = 11,
      color = "on_surface_variant",
      maxLines = 4,
    }))
  end

  local actions = type(t.actions) == "table" and t.actions or {}
  if #actions > 0 then
    local btnNodes = {}
    for idx, act in ipairs(actions) do
      if type(act) == "table" and type(act.id) == "string" then
        local actId = act.id
        table.insert(btnNodes, ui.button({
          key = "toast_act_" .. tostring(idx) .. "_" .. actId,
          text = act.label,
          glyph = act.glyph,
          glyphSize = 13,
          fontSize = 11,
          variant = act.variant or "outline",
          controlSize = "sm",
          flexGrow = (act.label ~= nil and act.label ~= "") and 1 or 0,
          tooltip = act.tooltip,
          onHover = onElementHover,
          onClick = function()
            sendCommand({
              action = "toast_action",
              actionId = actId,
              context = t.context,
            })
          end,
        }))
      end
    end
    if #btnNodes > 0 then
      table.insert(children, ui.row({ gap = 6, align = "center" }, btnNodes))
    end
  end

  local borderCol = t.kind == "error" and "error/0.55" or "outline_variant"
  layer.render(ui.column({
    key = "toast_card",
    fill = "surface/0.97",
    border = borderCol,
    borderWidth = 1,
    radius = 12,
    padding = 10,
    gap = 8,
    onHover = onElementHover,
  }, children))
end

local function applyToastState(val)
  currentToast = val
  local t = type(val) == "table" and val or {}
  local rev = tonumber(t.revision) or 0
  local dur = tonumber(t.durationMs)
  if dur == nil then
    dur = 3000
  end

  if not t.visible then
    hoverCount = 0
    progressAccumMs = 0
    layer.setNeedsFrameTick(false)
    if noctalia and noctalia.layer then
      pcall(function()
        noctalia.layer.hide(LAYER_ID)
      end)
    end
    return
  end

  if rev ~= lastRevision then
    lastRevision = rev
    durationMs = dur
    remainingMs = dur
    progressAccumMs = 0
    hoverCount = 0
  else
    durationMs = dur
  end

  layer.setNeedsFrameTick(durationMs > 0)
  renderNow()
end

function onFrameTick(deltaMs)
  local t = type(currentToast) == "table" and currentToast or {}
  if not t.visible or durationMs <= 0 then
    layer.setNeedsFrameTick(false)
    return
  end

  if hoverCount > 0 then
    return
  end

  local dt = tonumber(deltaMs) or 0
  if dt <= 0 then
    return
  end

  remainingMs = math.max(0, remainingMs - dt)
  if remainingMs <= 0 then
    layer.setNeedsFrameTick(false)
    sendCommand({ action = "toast_dismiss" })
    if noctalia and noctalia.layer then
      pcall(function()
        noctalia.layer.hide(LAYER_ID)
      end)
    end
    return
  end

  progressAccumMs = progressAccumMs + dt
  if progressAccumMs >= PROGRESS_STEP_MS then
    progressAccumMs = 0
    renderNow()
  end
end

noctalia.state.watch(TOAST_KEY, applyToastState)
applyToastState(noctalia.state.get(TOAST_KEY))
