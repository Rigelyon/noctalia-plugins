--!nonstrict
-- overlay.luau — Custom Wayland [[layer]] reminder overlay with balanced buttons, hover-pause, and compact stacking.

local OVERLAY_KEY = "ticktalia.overlay"
local COMMAND_KEY = "ticktalia.command"
local PANEL_ID = "rigelyon/ticktalia:panel"
local LAYER_ID = "reminder_overlay"

local currentOverlay = nil
local lastRevision = -1
local durationMs = 12000
local remainingMs = 12000
local hoverCount = 0
local elapsedSinceRenderMs = 0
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

local function priorityColor(item)
  if item.bucket == "overdue" then
    return "error"
  end
  local p = tonumber(item.priority) or 0
  if p >= 5 then
    return "error"
  elseif p >= 3 then
    return "#f59e0b"
  end
  return "primary"
end

local renderNow

local function buildOverlayItemCard(item, isStacked)
  local stripeColor = priorityColor(item)
  local isOverdue = item.bucket == "overdue"
  local dotColor = (type(item.projectColor) == "string" and item.projectColor ~= "")
    and item.projectColor
    or "primary"
  local subtaskTotal = tonumber(item.subtaskTotal) or 0
  local subtaskDone = tonumber(item.subtaskDone) or 0

  local metaChildren = {
    ui.row({ gap = 5, align = "center" }, {
      ui.box({ width = 7, height = 7, radius = 4, fill = dotColor }),
      ui.label({
        text = tostring(item.projectName or "Inbox"),
        fontSize = 11,
        color = "on_surface_variant",
        maxLines = 1,
      }),
    }),
  }

  if type(item.dueDisplay) == "string" and item.dueDisplay ~= "" then
    table.insert(metaChildren, ui.row({ gap = 3, align = "center" }, {
      ui.glyph({
        name = item.isAllDay and "calendar" or "clock",
        size = 11,
        color = isOverdue and "error" or "on_surface_variant",
      }),
      ui.label({
        text = item.dueDisplay,
        fontSize = 11,
        fontWeight = isOverdue and "semibold" or "normal",
        color = isOverdue and "error" or "on_surface_variant",
      }),
    }))
  end

  if subtaskTotal > 0 then
    table.insert(metaChildren, ui.row({
      fill = "outline/0.16",
      radius = 4,
      paddingH = 5,
      paddingV = 1,
      gap = 3,
      align = "center",
    }, {
      ui.glyph({ name = "list-check", size = 11, color = "on_surface_variant" }),
      ui.label({
        text = tostring(subtaskDone) .. "/" .. tostring(subtaskTotal),
        fontSize = 10,
        fontWeight = "semibold",
        color = "on_surface_variant",
      }),
    }))
  end

  local cardChildren = {
    ui.row({ gap = 10, align = "start" }, {
      ui.box({
        width = 4,
        height = 36,
        radius = 2,
        fill = stripeColor,
      }),
      ui.column({ flexGrow = 1, gap = 4 }, {
        ui.label({
          text = tostring(item.title or ""),
          fontSize = 13,
          fontWeight = "bold",
          color = "on_surface",
          maxLines = 2,
        }),
        ui.row({ gap = 8, align = "center" }, metaChildren),
      }),
      ui.button({
        key = "ov_close_" .. tostring(item.id),
        glyph = "x",
        glyphSize = 13,
        variant = "ghost",
        controlSize = "sm",
        onHover = onElementHover,
        onClick = function()
          sendCommand({
            action = "dismiss_overlay_item",
            taskId = tostring(item.id),
          })
        end,
      }),
    }),
  }

  if type(item.notePreview) == "string" and item.notePreview ~= "" then
    table.insert(cardChildren, ui.label({
      text = item.notePreview,
      fontSize = 11,
      color = "on_surface_variant",
      maxLines = isStacked and 1 or 2,
    }))
  end

  -- Balanced 50/50 action row: Snooze (secondary) on left, Done (primary) on right
  table.insert(cardChildren, ui.row({ gap = 8, align = "center" }, {
    ui.button({
      key = "ov_snooze_" .. tostring(item.id),
      text = tr("overlay.snooze_15m"),
      glyph = "clock",
      glyphSize = 14,
      variant = "secondary",
      controlSize = "sm",
      flexGrow = 1,
      onHover = onElementHover,
      onClick = function()
        sendCommand({
          action = "snooze",
          taskId = tostring(item.id),
          triggerKey = tostring(item.triggerKey or ""),
          minutes = 15,
        })
      end,
    }),
    ui.button({
      key = "ov_done_" .. tostring(item.id),
      text = tr("notify.action_complete"),
      glyph = "check",
      glyphSize = 14,
      variant = "primary",
      controlSize = "sm",
      flexGrow = 1,
      onHover = onElementHover,
      onClick = function()
        sendCommand({
          action = "complete",
          projectId = tostring(item.projectId or "inbox"),
          taskId = tostring(item.id),
        })
      end,
    }),
  }))

  return ui.column({
    key = "ov_item_" .. tostring(item.id),
    fill = "surface_container",
    border = isOverdue and "error/0.38" or "outline/0.24",
    borderWidth = 1,
    radius = 10,
    padding = 10,
    gap = 8,
  }, cardChildren)
end

renderNow = function()
  if not layer then
    return
  end

  local ov = type(currentOverlay) == "table" and currentOverlay or {}
  local items = type(ov.items) == "table" and ov.items or {}
  if not ov.visible or #items == 0 then
    layer.setNeedsFrameTick(false)
    if noctalia and noctalia.layer then
      noctalia.layer.hide(LAYER_ID)
    end
    return
  end

  local isPaused = hoverCount > 0
  local isStacked = #items > 1

  local headerLeft = {
    ui.row({
      width = 24,
      height = 24,
      radius = 7,
      fill = "primary/0.16",
      align = "center",
      justify = "center",
    }, {
      ui.glyph({ name = "checkbox", size = 14, color = "primary" }),
    }),
    ui.label({
      text = tr("overlay.title"),
      fontSize = 12,
      fontWeight = "bold",
      color = "on_surface",
    }),
  }

  if isPaused and durationMs > 0 then
    table.insert(headerLeft, ui.row({
      fill = "#f59e0b/0.15",
      radius = 4,
      paddingH = 6,
      paddingV = 2,
      align = "center",
    }, {
      ui.label({
        text = tr("overlay.paused"),
        fontSize = 10,
        fontWeight = "semibold",
        color = "#f59e0b",
      }),
    }))
  end

  local headerRight = {
    ui.button({
      key = "ov_open_panel",
      text = tr("overlay.open_panel"),
      glyph = "list-check",
      glyphSize = 13,
      variant = "outline",
      controlSize = "sm",
      onHover = onElementHover,
      onClick = function()
        if noctalia and noctalia.togglePanel then
          noctalia.togglePanel(PANEL_ID)
        end
        sendCommand({ action = "dismiss_overlay" })
      end,
    }),
    ui.button({
      key = "ov_dismiss_all",
      glyph = "x",
      glyphSize = 14,
      variant = "outline",
      controlSize = "sm",
      tooltip = tr("overlay.dismiss_all"),
      onHover = onElementHover,
      onClick = function()
        sendCommand({ action = "dismiss_overlay" })
      end,
    }),
  }

  local children = {
    ui.row({ gap = 8, align = "center", justify = "space_between" }, {
      ui.row({ gap = 7, align = "center", flexGrow = 1 }, headerLeft),
      ui.row({ gap = 6, align = "center" }, headerRight),
    }),
  }

  if durationMs > 0 then
    local ratio = math.max(0, math.min(1, remainingMs / durationMs))
    table.insert(children, ui.progress({
      key = "ov_progress",
      height = 3,
      radius = 2,
      progress = ratio,
      fill = isPaused and "#f59e0b" or "primary",
      track = "outline/0.2",
    }))
  end

  for _, item in ipairs(items) do
    table.insert(children, buildOverlayItemCard(item, isStacked))
  end

  local overflowCount = tonumber(ov.overflowCount) or 0
  if overflowCount > 0 then
    table.insert(children, ui.button({
      key = "ov_more_panel",
      text = tr("overlay.more_count", { count = overflowCount }),
      glyph = "list-check",
      glyphSize = 13,
      variant = "outline",
      controlSize = "sm",
      onHover = onElementHover,
      onClick = function()
        if noctalia and noctalia.togglePanel then
          noctalia.togglePanel(PANEL_ID)
        end
        sendCommand({ action = "dismiss_overlay" })
      end,
    }))
  end

  layer.render(ui.column({
    key = "overlay_card",
    fill = "surface",
    border = "outline/0.45",
    borderWidth = 1,
    radius = 14,
    padding = 12,
    gap = 8,
    onHover = onElementHover,
  }, children))
end

local function applyOverlayState(val)
  currentOverlay = val
  local ov = type(val) == "table" and val or {}
  local rev = tonumber(ov.revision) or 0
  local dur = tonumber(ov.durationMs)
  if dur == nil then
    dur = 12000
  end

  if not ov.visible then
    hoverCount = 0
    layer.setNeedsFrameTick(false)
    if noctalia and noctalia.layer then
      noctalia.layer.hide(LAYER_ID)
    end
    return
  end

  if rev ~= lastRevision then
    lastRevision = rev
    durationMs = dur
    remainingMs = dur
    hoverCount = 0
    elapsedSinceRenderMs = 0
  else
    durationMs = dur
  end

  layer.setNeedsFrameTick(durationMs > 0)
  renderNow()
end

function onFrameTick(deltaMs)
  local ov = type(currentOverlay) == "table" and currentOverlay or {}
  if not ov.visible or durationMs <= 0 then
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
  elapsedSinceRenderMs = elapsedSinceRenderMs + dt

  if remainingMs <= 0 then
    layer.setNeedsFrameTick(false)
    sendCommand({ action = "dismiss_overlay" })
    if noctalia and noctalia.layer then
      noctalia.layer.hide(LAYER_ID)
    end
    return
  end

  if elapsedSinceRenderMs >= 100 then
    elapsedSinceRenderMs = 0
    renderNow()
  end
end

noctalia.state.watch(OVERLAY_KEY, applyOverlayState)
applyOverlayState(noctalia.state.get(OVERLAY_KEY))
