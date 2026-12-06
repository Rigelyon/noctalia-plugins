--!nonstrict
-- recording_widget.luau — Alternative bar widget for live recording/replay controls (visible only while active).

local state = require("./state.luau")

local STATE_KEY = "screen_toolkit.state"
local COMMAND_KEY = "screen_toolkit.command"
local PANEL_ID = "rigelyon/screen-toolkit:panel"

local commandSeq = 0
local currentState = nil

local function tr(key, subst)
  if noctalia and noctalia.tr then
    return noctalia.tr(key, subst)
  end
  return key
end

local function sendCommand(action)
  commandSeq = commandSeq + 1
  local now = (noctalia and noctalia.nowMs) and noctalia.nowMs() or 0
  noctalia.state.set(COMMAND_KEY, {
    action = action,
    seq = now + commandSeq,
  })
end

local function parseDimensions(geometry)
  if type(geometry) ~= "string" then
    return nil
  end
  local w, h = geometry:match("^(%d+)x(%d+)")
  if w and h then
    return w .. "x" .. h
  end
  return nil
end

local function statusDisplay(recState)
  if recState == "recording" then
    return tr("widget.status_recording")
  elseif recState == "replaying" then
    return tr("widget.status_replaying")
  elseif recState == "pending" or recState == "replay_pending" then
    return tr("widget.status_pending")
  end
  return tr("widget.status_idle")
end

local function barActionButton(opts)
  local child = opts.child or ui.glyph({
    name = opts.glyph,
    size = opts.glyphSize or 12,
    color = opts.glyphColor,
  })
  return ui.row({
    key = opts.key,
    width = 22,
    height = 22,
    radius = 11,
    fill = opts.fill,
    align = "center",
    justify = "center",
    tooltip = opts.tooltip,
    onClick = opts.onClick,
  }, { child })
end

local function renderRecordingWidget(st)
  if not barWidget then
    return
  end

  local s = type(st) == "table" and st or {}
  local recState = s.recordState or "idle"

  if recState == "idle" then
    if barWidget.clearTooltip then
      barWidget.clearTooltip()
    end
    if barWidget.setVisible then
      barWidget.setVisible(false)
    end
    barWidget.render(ui.box({ width = 0, height = 0 }))
    return
  end

  if barWidget.setVisible then
    barWidget.setVisible(true)
  end

  local elapsed = tonumber(s.elapsedSec) or 0
  local timeStr = state.formatDuration(elapsed)
  local isMuted = s.isMicMuted == true
  local isVertical = barWidget.isVertical and barWidget.isVertical() == true

  local dotColor = "error"
  local statusText = tr("pill.rec", { time = timeStr })
  if recState == "pending" or recState == "replay_pending" then
    dotColor = "primary"
    statusText = tr("pill.starting")
  elseif recState == "replaying" then
    dotColor = "secondary"
    statusText = tr("pill.replay", { time = timeStr })
  end

  local dotOpacity = (elapsed % 2 == 0) and 1.0 or 0.4
  local children = {
    ui.box({
      key = "bar_rec_dot",
      width = 8,
      height = 8,
      radius = 4,
      fill = dotColor,
      opacity = dotOpacity,
    }),
    ui.label({
      key = "bar_rec_timer",
      text = isVertical and timeStr or statusText,
      fontSize = isVertical and 10 or 11,
      fontWeight = "bold",
      color = "on_surface",
    }),
  }

  if not isVertical and s.recordMode ~= "fullscreen" then
    local dims = parseDimensions(s.recordGeometry)
    if dims then
      table.insert(children, ui.row({
        key = "bar_rec_size_chip",
        fill = "surface_container",
        radius = 5,
        paddingH = 5,
        paddingV = 1,
        align = "center",
      }, {
        ui.label({
          text = dims,
          fontSize = 10,
          fontWeight = "semibold",
          color = "on_surface_variant",
        }),
      }))
    end
  end

  if not isVertical then
    table.insert(children, ui.box({
      width = 1,
      height = 14,
      fill = "outline/0.3",
    }))
  end

  table.insert(children, barActionButton({
    key = "bar_rec_mic",
    glyph = isMuted and "microphone-off" or "microphone",
    glyphSize = 12,
    fill = isMuted and "surface_container" or "primary",
    glyphColor = isMuted and "on_surface_variant" or "on_primary",
    tooltip = tr("pill.mic_tooltip"),
    onClick = function()
      sendCommand("mic_toggle")
    end,
  }))

  if recState == "replaying" then
    table.insert(children, barActionButton({
      key = "bar_rec_save_replay",
      glyph = "device-floppy",
      glyphSize = 12,
      fill = "secondary",
      glyphColor = "on_secondary",
      tooltip = tr("pill.save_replay_tooltip"),
      onClick = function()
        sendCommand("record_replay_save")
      end,
    }))
  end

  table.insert(children, barActionButton({
    key = "bar_rec_stop",
    fill = "error",
    child = ui.box({
      width = 8,
      height = 8,
      radius = 2,
      fill = "on_error",
    }),
    tooltip = tr("pill.stop_tooltip"),
    onClick = function()
      sendCommand("record_stop")
    end,
  }))

  local containerFn = isVertical and ui.column or ui.row
  barWidget.render(containerFn({
    key = "bar_rec_controls_root",
    gap = isVertical and 4 or 6,
    align = "center",
    justify = "center",
  }, children))

  if barWidget.setTooltip then
    barWidget.setTooltip({
      { key = tr("widget.tooltip_title"), value = statusDisplay(recState) },
      { key = tr("widget.tooltip_mode"), value = tostring(s.recordMode or "fullscreen") },
      { key = tr("widget.tooltip_elapsed"), value = timeStr },
    })
  end
end

function onRightClick()
  if noctalia and noctalia.togglePanel then
    noctalia.togglePanel(PANEL_ID)
  end
end

function onMiddleClick()
  local recState = type(currentState) == "table" and currentState.recordState or "idle"
  if recState == "replaying" then
    sendCommand("record_replay_save")
  end
end

noctalia.state.watch(STATE_KEY, function(val)
  currentState = val
  renderRecordingWidget(currentState)
end)

currentState = noctalia.state.get(STATE_KEY)
renderRecordingWidget(currentState)
