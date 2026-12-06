--!nonstrict
-- widget.luau — Bar widget reflecting recording/capture status and opening the Screen Toolkit panel.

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

local function shouldHideWhenIdle(st)
  if noctalia and noctalia.getConfig then
    local cfgVal = noctalia.getConfig("hide_widget_when_idle")
    if cfgVal ~= nil then
      return cfgVal == true
    end
  end
  return type(st) == "table" and st.hideWidgetWhenIdle == true
end

local function statusDisplay(recState, activity)
  if recState == "recording" then
    return tr("widget.status_recording")
  elseif recState == "replaying" then
    return tr("widget.status_replaying")
  elseif recState == "pending" or recState == "replay_pending" then
    return tr("widget.status_pending")
  elseif activity == "picking" then
    return tr("widget.status_picking")
  elseif activity == "processing" then
    return tr("widget.status_busy")
  end
  return tr("widget.status_idle")
end

local function renderWidget(st)
  if not barWidget then
    return
  end

  local s = type(st) == "table" and st or {}
  local recState = s.recordState or "idle"
  local activity = s.activity or "idle"
  local elapsed = tonumber(s.elapsedSec) or 0
  local histCount = type(s.history) == "table" and #s.history or 0

  local isIdle = (recState == "idle" and activity == "idle")
  if barWidget.setVisible then
    barWidget.setVisible(not (isIdle and shouldHideWhenIdle(s)))
  end

  local glyphName = "camera"
  local accentColor = "on_surface"

  if recState == "recording" then
    glyphName = "video"
    accentColor = "error"
  elseif recState == "replaying" then
    glyphName = "repeat"
    accentColor = "secondary"
  elseif recState == "pending" or recState == "replay_pending" then
    glyphName = "video"
    accentColor = "primary"
  elseif activity ~= "idle" then
    glyphName = "scan"
    accentColor = "primary"
  end

  barWidget.render(ui.row({
    gap = 0,
    align = "center",
    justify = "center",
  }, {
    ui.glyph({
      name = glyphName,
      size = 16,
      color = accentColor,
    }),
  }))

  if barWidget.setTooltip then
    local rows = {
      { key = tr("widget.tooltip_title"), value = statusDisplay(recState, activity) },
    }
    if recState ~= "idle" then
      table.insert(rows, { key = tr("widget.tooltip_mode"), value = tostring(s.recordMode or "fullscreen") })
      table.insert(rows, { key = tr("widget.tooltip_elapsed"), value = state.formatDuration(elapsed) })
    end
    table.insert(rows, { key = tr("widget.tooltip_history"), value = tostring(histCount) })
    table.insert(rows, { key = tr("widget.tooltip_hint"), value = "" })
    barWidget.setTooltip(rows)
  end
end

function onClick()
  if noctalia and noctalia.togglePanel then
    noctalia.togglePanel(PANEL_ID)
  end
end

function onRightClick()
  if noctalia and noctalia.togglePanel then
    noctalia.togglePanel(PANEL_ID)
  end
end

function onMiddleClick()
  sendCommand("screenshot_area")
end

noctalia.state.watch(STATE_KEY, function(val)
  currentState = val
  renderWidget(currentState)
end)

currentState = noctalia.state.get(STATE_KEY)
renderWidget(currentState)
