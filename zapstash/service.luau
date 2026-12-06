--!nonstrict
-- service.luau — Background D-Bus notification stream consumer, storage owner, and state publisher.

local storage = require("./storage.luau")

local STATE_KEY = "zapstash.state"
local COMMAND_KEY = "zapstash.command"
local UPDATE_INTERVAL_MS = 15000
local BACKOFF_STEPS_MS = { 2000, 5000, 15000, 30000 }

local function nowMs()
  if noctalia and noctalia.nowMs then
    return noctalia.nowMs()
  end
  return os.time() * 1000
end

local function trimStr(s)
  if type(s) ~= "string" then
    return ""
  end
  if noctalia and noctalia.string and noctalia.string.trim then
    return noctalia.string.trim(s)
  end
  return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function shellQuote(s)
  return "'" .. string.gsub(tostring(s or ""), "'", "'\\''") .. "'"
end

local function resolveDataPath()
  if not noctalia or not noctalia.pluginDataDir then
    return nil
  end
  local dir, err = noctalia.pluginDataDir()
  if not dir or dir == "" then
    if err and noctalia.log then
      noctalia.log("zapstash: pluginDataDir error: " .. tostring(err))
    end
    return nil
  end
  return dir .. "/inbox.json"
end

local function loadConfig()
  local rawFilter = noctalia and noctalia.getConfig and noctalia.getConfig("app_filter")
  local filter = trimStr(rawFilter)
  if filter == "" then
    filter = "zapfast"
  end

  local maxPer = 50
  if noctalia and noctalia.getConfig then
    local rawMax = tonumber(noctalia.getConfig("max_messages_per_thread"))
    if rawMax then
      maxPer = math.floor(rawMax)
    end
  end
  if maxPer < 10 then
    maxPer = 10
  elseif maxPer > 200 then
    maxPer = 200
  end

  return {
    appFilter = filter,
    maxMessagesPerThread = maxPer,
  }
end

local cfg = loadConfig()
local dataPath = resolveDataPath()
local inboxData = storage.load(dataPath)
local listenerStatus = "starting"
local lastError = nil
local lastStartMs = 0
local retryIndex = 0
local streamGeneration = 0
local streamLaunched = false
local lastHandledSeq = nil

local function publishState()
  if not noctalia or not noctalia.state then
    return
  end
  noctalia.state.set(STATE_KEY, {
    threads = inboxData.threads or {},
    ignored = inboxData.ignored or {},
    totalUnread = storage.totalUnread(inboxData),
    listenerStatus = listenerStatus,
    lastError = lastError,
    updatedAtMs = nowMs(),
  })
end

local function persistAndPublish()
  if dataPath then
    storage.save(dataPath, inboxData)
  end
  publishState()
end

local function buildListenerCommand()
  local pluginDir = (noctalia and noctalia.pluginDir and noctalia.pluginDir()) or "."
  local scriptPath = pluginDir .. "/dbus_listener.py"
  local quoted = shellQuote(scriptPath)
  -- Prefer system /usr/bin/python3 where PyGObject (gi) typically lives, then fallback to PATH python3.
  return "if [ -x /usr/bin/python3 ]; then exec /usr/bin/python3 -u "
    .. quoted
    .. " 2>&1; else exec python3 -u "
    .. quoted
    .. " 2>&1; fi"
end

local function handleStreamLine(gen, rawLine)
  if gen ~= streamGeneration then
    return
  end
  local line = trimStr(rawLine)
  if line == "" then
    return
  end

  local decoded = nil
  if noctalia and noctalia.json and noctalia.json.decode then
    decoded = noctalia.json.decode(line)
  end

  if type(decoded) == "table" then
    if decoded._status == "listening" then
      listenerStatus = "listening"
      lastError = nil
      retryIndex = 0
      publishState()
      return
    elseif decoded._status == "error" then
      listenerStatus = "error"
      lastError = tostring(decoded.error or "D-Bus listener error")
      publishState()
      return
    end

    if storage.matchesAppFilter(decoded, cfg.appFilter) then
      local _, added = storage.ingestNotification(inboxData, decoded, cfg.maxMessagesPerThread)
      if added then
        persistAndPublish()
      end
    end
    return
  end

  if string.find(line, "zapstash:", 1, true) or string.find(string.lower(line), "error", 1, true) then
    listenerStatus = "error"
    lastError = line
    if noctalia and noctalia.log then
      noctalia.log(line)
    end
    publishState()
  end
end

local function startListener(force)
  if streamLaunched and not force then
    return
  end
  if not noctalia or not noctalia.runStream then
    listenerStatus = "error"
    lastError = "noctalia.runStream unavailable"
    publishState()
    return
  end

  streamLaunched = true
  streamGeneration = streamGeneration + 1
  local myGen = streamGeneration
  lastStartMs = nowMs()
  listenerStatus = "starting"
  publishState()

  local ok = noctalia.runStream(buildListenerCommand(), function(line)
    handleStreamLine(myGen, line)
  end)

  if not ok then
    streamLaunched = false
    listenerStatus = "error"
    lastError = "Failed to start dbus_listener.py"
    publishState()
  end
end

local function handleCommand(cmd)
  if type(cmd) ~= "table" then
    return
  end
  if cmd.seq ~= nil and cmd.seq == lastHandledSeq then
    return
  end
  if cmd.seq ~= nil then
    lastHandledSeq = cmd.seq
  end

  local action = tostring(cmd.action or "")
  local changed = false

  if action == "mark_read" then
    changed = storage.markThreadRead(inboxData, tostring(cmd.threadId or ""))
  elseif action == "mark_unread" then
    changed = storage.markThreadUnread(inboxData, tostring(cmd.threadId or ""))
  elseif action == "mark_all_read" then
    changed = storage.markAllRead(inboxData)
  elseif action == "toggle_ignore" then
    changed = storage.toggleIgnoreThread(inboxData, tostring(cmd.threadId or ""), cmd.ignored)
  elseif action == "delete_message" then
    changed = storage.deleteMessage(
      inboxData,
      tostring(cmd.threadId or ""),
      tostring(cmd.messageId or "")
    )
  elseif action == "delete_thread" then
    changed = storage.deleteThread(inboxData, tostring(cmd.threadId or ""))
  elseif action == "clear_all" then
    changed = storage.clearAll(inboxData)
  elseif action == "restart_listener" then
    retryIndex = 0
    lastError = nil
    startListener(true)
    return
  end

  if changed then
    persistAndPublish()
  end
end

function update()
  if not noctalia or not noctalia.processMatches then
    return
  end
  noctalia.processMatches(function(matched)
    if matched then
      if listenerStatus == "starting" then
        listenerStatus = "listening"
        publishState()
      end
      return
    end

    local nextIdx = retryIndex + 1
    if nextIdx > #BACKOFF_STEPS_MS then
      nextIdx = #BACKOFF_STEPS_MS
    end
    local waitMs = BACKOFF_STEPS_MS[nextIdx]
    if (nowMs() - lastStartMs) >= waitMs then
      streamLaunched = false
      retryIndex = nextIdx
      startListener(true)
    end
  end, "zapstash", "dbus_listener.py")
end

function onConfigChanged()
  cfg = loadConfig()
  publishState()
end

function onEnable()
  startListener(false)
end

if noctalia and noctalia.setUpdateInterval then
  noctalia.setUpdateInterval(UPDATE_INTERVAL_MS)
end

if noctalia and noctalia.state and noctalia.state.watch then
  noctalia.state.watch(COMMAND_KEY, handleCommand)
end

publishState()
startListener()
