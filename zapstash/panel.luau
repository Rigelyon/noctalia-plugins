--!nonstrict
-- panel.luau — Read-only inbox & thread reader popover for Zapstash.

local components = require("./components.luau")

local STATE_KEY = "zapstash.state"
local COMMAND_KEY = "zapstash.command"

local currentState = nil
local view = "inbox" -- "inbox" | "thread" | "ignored"
local selectedThreadId = nil
local unreadOnly = false
local searchQuery = ""
local copiedMessageId = nil
local confirmClearAll = false
local cmdSeq = 0

local function sendCommand(payload)
  if not noctalia or not noctalia.state then
    return
  end
  cmdSeq = cmdSeq + 1
  payload.seq = tostring(noctalia.nowMs and noctalia.nowMs() or os.time()) .. "_" .. tostring(cmdSeq)
  noctalia.state.set(COMMAND_KEY, payload)
end

local function findThread(threads, threadId)
  for i = 1, #threads do
    if threads[i].id == threadId then
      return threads[i]
    end
  end
  return nil
end

local function countIgnored(ignoredMap)
  local count = 0
  if type(ignoredMap) ~= "table" then
    return 0
  end
  for _, v in pairs(ignoredMap) do
    if v == true then
      count = count + 1
    end
  end
  return count
end

local function sortedIgnoredIds(ignoredMap)
  local ids = {}
  if type(ignoredMap) ~= "table" then
    return ids
  end
  for k, v in pairs(ignoredMap) do
    if v == true then
      table.insert(ids, tostring(k))
    end
  end
  table.sort(ids)
  return ids
end

local function threadMatchesQuery(thread, qLower)
  if qLower == "" then
    return true
  end
  local title = string.lower(tostring(thread.title or ""))
  if string.find(title, qLower, 1, true) then
    return true
  end
  local msgs = thread.messages or {}
  for i = 1, #msgs do
    local body = string.lower(tostring(msgs[i].body or ""))
    if string.find(body, qLower, 1, true) then
      return true
    end
  end
  return false
end

local renderPanel

local function renderInboxView(st)
  local threads = st.threads or {}
  local ignored = st.ignored or {}
  local totalUnread = math.max(0, math.floor(tonumber(st.totalUnread) or 0))
  local ignoredCount = countIgnored(ignored)
  local qLower = string.lower(tostring(searchQuery or ""))

  local filtered = {}
  for i = 1, #threads do
    local t = threads[i]
    local unread = math.max(0, math.floor(tonumber(t.unreadCount) or 0))
    local passUnread = (not unreadOnly) or (unread > 0)
    if passUnread and threadMatchesQuery(t, qLower) then
      table.insert(filtered, t)
    end
  end

  local unreadVariant = "ghost"
  if unreadOnly then
    unreadVariant = "primary"
  end

  local clearText = "Clear"
  local clearVariant = "ghost"
  if confirmClearAll then
    clearText = "Confirm?"
    clearVariant = "destructive"
  end

  local headerActions = {
    components.statusBadge(st.listenerStatus, function()
      sendCommand({ action = "restart_listener" })
    end),
    ui.button({
      key = "btn_unread_filter",
      text = "Unread",
      variant = unreadVariant,
      controlSize = "sm",
      fontSize = 11,
      tooltip = "Show unread threads only",
      onClick = function()
        unreadOnly = not unreadOnly
        confirmClearAll = false
        renderPanel()
      end,
    }),
    ui.button({
      key = "btn_ignored_view",
      text = "Ignored (" .. tostring(ignoredCount) .. ")",
      variant = "ghost",
      controlSize = "sm",
      fontSize = 11,
      tooltip = "Manage ignored threads",
      onClick = function()
        confirmClearAll = false
        view = "ignored"
        renderPanel()
      end,
    }),
  }

  local subBarButtons = {}
  if totalUnread > 0 then
    table.insert(
      subBarButtons,
      ui.button({
        key = "btn_mark_all_read",
        text = "Mark all read",
        glyph = "checks",
        variant = "secondary",
        controlSize = "sm",
        fontSize = 11,
        glyphSize = 14,
        onClick = function()
          confirmClearAll = false
          sendCommand({ action = "mark_all_read" })
        end,
      })
    )
  end
  if #threads > 0 then
    table.insert(
      subBarButtons,
      ui.button({
        key = "btn_clear_all",
        text = clearText,
        glyph = "trash",
        variant = clearVariant,
        controlSize = "sm",
        fontSize = 11,
        glyphSize = 14,
        tooltip = "Delete all stored threads",
        onClick = function()
          if not confirmClearAll then
            confirmClearAll = true
            renderPanel()
          else
            confirmClearAll = false
            sendCommand({ action = "clear_all" })
          end
        end,
      })
    )
  end

  local bodyNode
  if #filtered == 0 then
    if #threads == 0 then
      bodyNode = components.emptyState(
        "message-circle",
        "No messages captured yet",
        "Incoming ZapFast desktop notifications will appear here without opening WhatsApp or sending read receipts."
      )
    else
      bodyNode = components.emptyState(
        "search",
        "No matching threads",
        "Adjust your search query or turn off the Unread filter."
      )
    end
  else
    local rows = {}
    for i = 1, #filtered do
      local t = filtered[i]
      table.insert(
        rows,
        components.threadRow(t, function()
          confirmClearAll = false
          copiedMessageId = nil
          selectedThreadId = t.id
          view = "thread"
          sendCommand({ action = "mark_read", threadId = t.id })
          renderPanel()
        end)
      )
    end
    bodyNode = ui.scroll({
      key = "inbox_scroll",
      flexGrow = 1,
      gap = 6,
    }, rows)
  end

  local children = {
    ui.row({ justify = "space_between", align = "center", gap = 8 }, {
      ui.row({ gap = 6, align = "center" }, {
        ui.glyph({ name = "message-circle", size = 18, color = "primary" }),
        ui.label({
          text = "Zapstash",
          fontSize = 15,
          fontWeight = "bold",
          color = "on_surface",
          maxLines = 1,
        }),
      }),
      ui.row({ gap = 4, align = "center" }, headerActions),
    }),
  }

  if st.listenerStatus == "error" and st.lastError and st.lastError ~= "" then
    table.insert(
      children,
      ui.row({
        padding = 8,
        radius = 8,
        fill = "error_container",
        align = "center",
        gap = 6,
      }, {
        ui.glyph({ name = "alert-circle", size = 15, color = "on_error_container" }),
        ui.label({
          text = tostring(st.lastError),
          fontSize = 11,
          color = "on_error_container",
          flexGrow = 1,
          maxLines = 2,
        }),
      })
    )
  end

  table.insert(
    children,
    ui.row({ gap = 6, align = "center" }, {
      ui.input({
        key = "inbox_search",
        value = searchQuery,
        placeholder = "Search sender or message...",
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(val)
          searchQuery = tostring(val or "")
          renderPanel()
        end,
      }),
    })
  )

  if #subBarButtons > 0 then
    table.insert(
      children,
      ui.row({ justify = "space_between", align = "center", gap = 6 }, {
        ui.label({
          text = tostring(#filtered) .. " threads",
          fontSize = 11,
          color = "on_surface_variant",
          maxLines = 1,
        }),
        ui.row({ gap = 4, align = "center" }, subBarButtons),
      })
    )
  end

  table.insert(children, ui.separator({}))
  table.insert(children, bodyNode)

  return ui.column({
    key = "root_inbox",
    padding = 12,
    gap = 8,
    flexGrow = 1,
  }, children)
end

local function renderThreadView(st)
  local threads = st.threads or {}
  local ignored = st.ignored or {}
  local thread = findThread(threads, selectedThreadId)

  if not thread then
    view = "inbox"
    selectedThreadId = nil
    return renderInboxView(st)
  end

  local isIgnored = ignored[thread.id] == true
  local ignoreLabel = "Ignore"
  local ignoreGlyph = "eye-off"
  if isIgnored then
    ignoreLabel = "Unignore"
    ignoreGlyph = "eye"
  end

  local msgs = thread.messages or {}
  local msgNodes = {}
  for i = 1, #msgs do
    local m = msgs[i]
    local textToCopy = tostring(m.body or "")
    if textToCopy == "" then
      textToCopy = tostring(m.summary or "")
    end
    table.insert(
      msgNodes,
      components.messageCard(
        m,
        copiedMessageId == m.id,
        function()
          if noctalia and noctalia.copyToClipboard then
            noctalia.copyToClipboard(textToCopy, "text/plain")
            copiedMessageId = m.id
            renderPanel()
          end
        end,
        function()
          sendCommand({
            action = "delete_message",
            threadId = thread.id,
            messageId = m.id,
          })
        end
      )
    )
  end

  local bodyNode
  if #msgNodes == 0 then
    bodyNode = components.emptyState("message-circle", "No messages", "This thread has no stored messages.")
  else
    bodyNode = ui.scroll({
      key = "thread_scroll_" .. tostring(thread.id),
      flexGrow = 1,
      gap = 8,
      stickToBottom = true,
    }, msgNodes)
  end

  return ui.column({
    key = "root_thread",
    padding = 12,
    gap = 8,
    flexGrow = 1,
  }, {
    ui.row({ justify = "space_between", align = "center", gap = 6 }, {
      ui.button({
        key = "btn_back_inbox",
        glyph = "arrow-left",
        variant = "ghost",
        controlSize = "sm",
        tooltip = "Back to inbox",
        onClick = function()
          view = "inbox"
          selectedThreadId = nil
          copiedMessageId = nil
          renderPanel()
        end,
      }),
      ui.label({
        text = tostring(thread.title or thread.id),
        fontSize = 14,
        fontWeight = "bold",
        color = "on_surface",
        maxLines = 1,
        flexGrow = 1,
      }),
      ui.button({
        key = "btn_mark_unread",
        text = "Unread",
        glyph = "mail",
        variant = "ghost",
        controlSize = "sm",
        fontSize = 11,
        glyphSize = 13,
        tooltip = "Mark thread unread locally",
        onClick = function()
          sendCommand({ action = "mark_unread", threadId = thread.id })
          view = "inbox"
          selectedThreadId = nil
          renderPanel()
        end,
      }),
      ui.button({
        key = "btn_ignore_thread",
        text = ignoreLabel,
        glyph = ignoreGlyph,
        variant = "ghost",
        controlSize = "sm",
        fontSize = 11,
        glyphSize = 13,
        tooltip = "Ignore future notifications from this thread",
        onClick = function()
          sendCommand({
            action = "toggle_ignore",
            threadId = thread.id,
            ignored = not isIgnored,
          })
        end,
      }),
      ui.button({
        key = "btn_delete_thread",
        glyph = "trash",
        variant = "ghost",
        controlSize = "sm",
        glyphSize = 13,
        tooltip = "Delete this thread",
        onClick = function()
          sendCommand({ action = "delete_thread", threadId = thread.id })
          view = "inbox"
          selectedThreadId = nil
          renderPanel()
        end,
      }),
    }),
    ui.separator({}),
    bodyNode,
    ui.label({
      text = "Read-only archive — viewing here never sends a WhatsApp read receipt.",
      fontSize = 11,
      color = "on_surface_variant",
      maxLines = 1,
      textAlign = "center",
    }),
  })
end

local function renderIgnoredView(st)
  local ids = sortedIgnoredIds(st.ignored)
  local rows = {}
  for i = 1, #ids do
    local id = ids[i]
    table.insert(
      rows,
      ui.row({
        key = "ignored_" .. id,
        padding = 10,
        radius = 10,
        fill = "surface_container",
        border = "outline_variant",
        borderWidth = 1,
        justify = "space_between",
        align = "center",
        gap = 8,
      }, {
        ui.label({
          text = id,
          fontSize = 13,
          color = "on_surface",
          maxLines = 1,
          flexGrow = 1,
        }),
        ui.button({
          key = "unignore_" .. id,
          text = "Restore",
          glyph = "eye",
          variant = "secondary",
          controlSize = "sm",
          fontSize = 11,
          glyphSize = 13,
          onClick = function()
            sendCommand({ action = "toggle_ignore", threadId = id, ignored = false })
          end,
        }),
      })
    )
  end

  local bodyNode
  if #rows == 0 then
    bodyNode = components.emptyState(
      "eye-off",
      "No ignored threads",
      "Ignored senders or groups will appear here so you can restore them anytime."
    )
  else
    bodyNode = ui.scroll({
      key = "ignored_scroll",
      flexGrow = 1,
      gap = 6,
    }, rows)
  end

  return ui.column({
    key = "root_ignored",
    padding = 12,
    gap = 8,
    flexGrow = 1,
  }, {
    ui.row({ align = "center", gap = 8 }, {
      ui.button({
        key = "btn_back_from_ignored",
        glyph = "arrow-left",
        variant = "ghost",
        controlSize = "sm",
        tooltip = "Back to inbox",
        onClick = function()
          view = "inbox"
          renderPanel()
        end,
      }),
      ui.label({
        text = "Ignored Threads",
        fontSize = 14,
        fontWeight = "bold",
        color = "on_surface",
        flexGrow = 1,
      }),
    }),
    ui.separator({}),
    bodyNode,
  })
end

renderPanel = function()
  if not panel or not panel.render then
    return
  end
  local st = currentState or (noctalia and noctalia.state and noctalia.state.get(STATE_KEY)) or {}
  if view == "thread" then
    panel.render(renderThreadView(st))
  elseif view == "ignored" then
    panel.render(renderIgnoredView(st))
  else
    panel.render(renderInboxView(st))
  end
end

function onOpen()
  confirmClearAll = false
  copiedMessageId = nil
  currentState = noctalia and noctalia.state and noctalia.state.get(STATE_KEY)
  renderPanel()
end

function onClose()
  confirmClearAll = false
  copiedMessageId = nil
end

if noctalia and noctalia.state and noctalia.state.watch then
  noctalia.state.watch(STATE_KEY, function(val)
    currentState = val
    renderPanel()
  end)
end

currentState = noctalia and noctalia.state and noctalia.state.get(STATE_KEY)
renderPanel()
