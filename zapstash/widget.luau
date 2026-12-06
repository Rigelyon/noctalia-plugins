--!nonstrict
-- widget.luau — Bar indicator for Zapstash (supports hide_when_empty and icon-only mode).

local STATE_KEY = "zapstash.state"
local PANEL_ID = "rigelyon/zapstash:panel"

local currentState = nil

local function getBoolConfig(key, defaultVal)
  if not noctalia or not noctalia.getConfig then
    return defaultVal
  end
  local val = noctalia.getConfig(key)
  if val == nil then
    return defaultVal
  end
  return val == true
end

local function statusLabel(status)
  if status == "listening" then
    return "Listening"
  elseif status == "error" then
    return "Listener Error"
  end
  return "Starting"
end

local function renderWidget()
  if not barWidget then
    return
  end

  local st = currentState or (noctalia and noctalia.state and noctalia.state.get(STATE_KEY)) or {}
  local totalUnread = math.max(0, math.floor(tonumber(st.totalUnread) or 0))
  local threads = st.threads or {}
  local hideWhenEmpty = getBoolConfig("hide_when_empty", true)
  local showUnreadCount = getBoolConfig("show_unread_count", true)

  if hideWhenEmpty and totalUnread == 0 then
    barWidget.setVisible(false)
    return
  end

  barWidget.setVisible(true)
  barWidget.setGlyph("message-circle")

  if showUnreadCount and totalUnread > 0 then
    barWidget.setText(tostring(totalUnread))
  else
    barWidget.setText("")
  end

  if barWidget.setGlyphColor then
    if st.listenerStatus == "error" then
      barWidget.setGlyphColor("error")
    elseif totalUnread > 0 then
      barWidget.setGlyphColor("primary")
    else
      barWidget.setGlyphColor("on_surface_variant")
    end
  end

  -- Keep tooltip free of sender names or message snippets for privacy.
  barWidget.setTooltip({
    { key = "Zapstash", value = statusLabel(st.listenerStatus) },
    { key = "Unread", value = tostring(totalUnread) },
    { key = "Threads", value = tostring(#threads) },
    { key = "Left Click", value = "Toggle Inbox" },
  })
end

function update()
  renderWidget()
end

function onClick()
  if noctalia and noctalia.togglePanel then
    noctalia.togglePanel(PANEL_ID)
  end
end

if noctalia and noctalia.state and noctalia.state.watch then
  noctalia.state.watch(STATE_KEY, function(val)
    currentState = val
    renderWidget()
  end)
end

currentState = noctalia and noctalia.state and noctalia.state.get(STATE_KEY)
renderWidget()
