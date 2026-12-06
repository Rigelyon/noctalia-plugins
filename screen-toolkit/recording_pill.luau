--!nonstrict
-- recording_pill.luau — Interactive floating Noctalia-themed capsule for live recording controls.

local state = require("./state.luau")

local PILL_KEY = "screen_toolkit.pill"
local COMMAND_KEY = "screen_toolkit.command"

local commandSeq = 0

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

local function renderPill(pill)
  if not layer then
    return
  end

  if type(pill) ~= "table" or not pill.visible then
    layer.render(ui.column({}))
    return
  end

  local recState = pill.state or "recording"
  local elapsed = tonumber(pill.elapsedSec) or 0
  local timeStr = state.formatDuration(elapsed)
  local isMuted = pill.isMicMuted == true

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
      key = "pill_dot",
      width = 8,
      height = 8,
      radius = 4,
      fill = dotColor,
      opacity = dotOpacity,
    }),
    ui.label({
      key = "pill_timer",
      text = statusText,
      fontSize = 12,
      fontWeight = "bold",
      color = "on_surface",
    }),
  }

  if pill.mode ~= "fullscreen" then
    local dims = parseDimensions(pill.geometry)
    if dims then
      table.insert(children, ui.row({
        key = "pill_size_chip",
        fill = "surface_container",
        radius = 6,
        paddingH = 6,
        paddingV = 2,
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

  table.insert(children, ui.box({
    width = 1,
    height = 16,
    fill = "outline/0.3",
  }))

  table.insert(children, ui.button({
    key = "pill_move",
    glyph = "arrows-move",
    glyphSize = 13,
    controlSize = "sm",
    variant = "ghost",
    tooltip = tr("pill.move_tooltip"),
    onClick = function()
      sendCommand("cycle_pill_position")
    end,
  }))

  table.insert(children, ui.button({
    key = "pill_mic",
    glyph = isMuted and "microphone-off" or "microphone",
    glyphSize = 14,
    controlSize = "sm",
    variant = isMuted and "ghost" or "primary",
    tooltip = tr("pill.mic_tooltip"),
    onClick = function()
      sendCommand("mic_toggle")
    end,
  }))

  if recState == "replaying" then
    table.insert(children, ui.button({
      key = "pill_save_replay",
      glyph = "device-floppy",
      glyphSize = 14,
      controlSize = "sm",
      variant = "secondary",
      tooltip = tr("pill.save_replay_tooltip"),
      onClick = function()
        sendCommand("record_replay_save")
      end,
    }))
  end

  table.insert(children, ui.button({
    key = "pill_stop",
    glyph = "player-stop",
    glyphSize = 14,
    controlSize = "sm",
    variant = "destructive",
    tooltip = tr("pill.stop_tooltip"),
    onClick = function()
      sendCommand("record_stop")
    end,
  }))

  layer.render(ui.row({
    key = "recording_pill_root",
    fill = "surface/0.94",
    border = "outline/0.4",
    borderWidth = 1,
    radius = 18,
    paddingH = 12,
    paddingV = 6,
    gap = 8,
    align = "center",
  }, children))
end

noctalia.state.watch(PILL_KEY, renderPill)
renderPill(noctalia.state.get(PILL_KEY))
