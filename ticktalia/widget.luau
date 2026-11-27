--!nonstrict
-- widget.luau — Noctalia bar widget mirroring ticktalia.state with optional count display.

local STATE_KEY = "ticktalia.state"
local COMMAND_KEY = "ticktalia.command"
local PANEL_ID = "rigelyon/ticktalia:panel"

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

local function statusLabel(status)
  if status == "ready" then
    return tr("widget.status_ready")
  elseif status == "syncing" then
    return tr("widget.status_syncing")
  elseif status == "auth_error" then
    return tr("widget.status_auth_error")
  elseif status == "backoff" then
    return tr("widget.status_backoff")
  else
    return tr("widget.status_unconfigured")
  end
end

local function shouldShowCount(st)
  if noctalia and noctalia.getConfig then
    local cfgVal = noctalia.getConfig("show_count_in_bar")
    if cfgVal ~= nil then
      return cfgVal == true
    end
  end
  return st.showCountInBar == true
end

local function renderWidget(state)
  if not barWidget then
    return
  end

  local st = type(state) == "table" and state or {}
  local status = st.status or "unconfigured"
  local counts = type(st.counts) == "table" and st.counts or {}
  local overdue = tonumber(counts.overdue) or 0
  local today = tonumber(counts.today) or 0
  local upcoming = tonumber(counts.upcoming) or 0
  local dueCount = overdue + today

  local glyphName = "checkbox"
  local accentColor = "on_surface_variant"
  local badgeText = tostring(dueCount)

  if status == "unconfigured" then
    glyphName = "key"
    accentColor = "on_surface_variant"
    badgeText = "?"
  elseif status == "auth_error" then
    glyphName = "alert-triangle"
    accentColor = "error"
    badgeText = "!"
  elseif status == "backoff" then
    glyphName = "alert-circle"
    accentColor = "#f59e0b"
    badgeText = tostring(dueCount)
  elseif overdue > 0 then
    glyphName = "checkbox"
    accentColor = "error"
  elseif today > 0 then
    glyphName = "checkbox"
    accentColor = "primary"
  end

  local showCount = shouldShowCount(st)
  local isVertical = barWidget.isVertical and barWidget.isVertical()
  local containerFn = isVertical and ui.column or ui.row

  local children = {
    ui.glyph({
      name = glyphName,
      size = showCount and 15 or 16,
      color = accentColor,
    }),
  }

  if showCount then
    table.insert(children, ui.label({
      text = badgeText,
      fontSize = 12,
      fontWeight = (overdue > 0 or today > 0 or status == "auth_error") and "bold" or "medium",
      color = accentColor,
    }))
  end

  barWidget.render(containerFn({
    gap = showCount and (isVertical and 2 or 5) or 0,
    align = "center",
    justify = "center",
  }, children))

  if barWidget.setTooltip then
    local lastSync = st.lastSyncDisplay or tr("widget.never")
    barWidget.setTooltip({
      { key = tr("widget.tooltip_title"), value = statusLabel(status) },
      { key = tr("widget.tooltip_overdue"), value = tostring(overdue) },
      { key = tr("widget.tooltip_today"), value = tostring(today) },
      { key = tr("widget.tooltip_upcoming"), value = tostring(upcoming) },
      { key = tr("widget.tooltip_last_sync"), value = lastSync },
      { key = tr("widget.tooltip_hint"), value = "" },
    })
  end
end

function onClick()
  if noctalia and noctalia.togglePanel then
    noctalia.togglePanel(PANEL_ID)
  end
end

function onRightClick()
  sendCommand("sync")
end

noctalia.state.watch(STATE_KEY, function(val)
  currentState = val
  renderWidget(currentState)
end)

currentState = noctalia.state.get(STATE_KEY)
renderWidget(currentState)
