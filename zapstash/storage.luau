--!nonstrict
-- storage.luau — Pure data model, filtering, deduplication, and persistence for Zapstash.

local storage = {}

local DATA_VERSION = 1
local DEFAULT_MAX_PER_THREAD = 50
local DEDUP_WINDOW_MS = 2000

local msgSeq = 0

local function trimStr(s)
  if type(s) ~= "string" then
    return ""
  end
  if noctalia and noctalia.string and noctalia.string.trim then
    return noctalia.string.trim(s)
  end
  return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function singleLinePreview(text)
  local s = trimStr(text)
  s = string.gsub(s, "[\r\n]+", " ")
  s = string.gsub(s, "%s%s+", " ")
  if #s > 140 then
    s = string.sub(s, 1, 137) .. "..."
  end
  return s
end

local function clampMaxPerThread(val)
  local n = tonumber(val) or DEFAULT_MAX_PER_THREAD
  if n < 1 then
    n = 1
  elseif n > 200 then
    n = 200
  end
  return math.floor(n)
end

local function sortThreads(threads)
  table.sort(threads, function(a, b)
    local ta = tonumber(a.lastMessageAtMs) or 0
    local tb = tonumber(b.lastMessageAtMs) or 0
    if ta ~= tb then
      return ta > tb
    end
    return tostring(a.id or "") < tostring(b.id or "")
  end)
end

local function findThreadIndex(threads, threadId)
  for i = 1, #threads do
    if threads[i].id == threadId then
      return i
    end
  end
  return nil
end

local function refreshThreadMeta(thread)
  local msgs = thread.messages or {}
  local count = #msgs
  if count == 0 then
    thread.lastPreview = ""
    return
  end
  local last = msgs[count]
  thread.lastMessageAtMs = tonumber(last.timestampMs) or thread.lastMessageAtMs or 0
  local previewSrc = last.body
  if not previewSrc or trimStr(previewSrc) == "" then
    previewSrc = last.summary or thread.title or ""
  end
  thread.lastPreview = singleLinePreview(previewSrc)
  local unread = tonumber(thread.unreadCount) or 0
  if unread < 0 then
    unread = 0
  elseif unread > count and count > 0 then
    -- Preserve unread count up to count only if messages were deleted manually;
    -- trimming old messages keeps unreadCount bounded separately.
    thread.unreadCount = unread
  end
end

function storage.defaultData()
  return {
    version = DATA_VERSION,
    threads = {},
    ignored = {},
  }
end

function storage.normalizeData(raw)
  local data = storage.defaultData()
  if type(raw) ~= "table" then
    return data
  end

  if type(raw.ignored) == "table" then
    for k, v in pairs(raw.ignored) do
      if type(k) == "string" and k ~= "" and v == true then
        data.ignored[k] = true
      end
    end
  end

  if type(raw.threads) == "table" then
    for i = 1, #raw.threads do
      local t = raw.threads[i]
      if type(t) == "table" and type(t.id) == "string" and t.id ~= "" then
        local msgs = {}
        if type(t.messages) == "table" then
          for j = 1, #t.messages do
            local m = t.messages[j]
            if type(m) == "table" then
              table.insert(msgs, {
                id = tostring(m.id or ("msg_" .. tostring(j))),
                summary = tostring(m.summary or t.title or t.id),
                body = tostring(m.body or ""),
                timestampMs = tonumber(m.timestampMs) or 0,
                appName = tostring(m.appName or ""),
                replacesId = tonumber(m.replacesId) or 0,
              })
            end
          end
        end
        if #msgs > 0 then
          local thread = {
            id = t.id,
            title = tostring(t.title or t.id),
            unreadCount = math.max(0, math.floor(tonumber(t.unreadCount) or 0)),
            lastMessageAtMs = tonumber(t.lastMessageAtMs) or 0,
            lastPreview = tostring(t.lastPreview or ""),
            messages = msgs,
          }
          refreshThreadMeta(thread)
          table.insert(data.threads, thread)
        end
      end
    end
  end

  sortThreads(data.threads)
  return data
end

function storage.matchesAppFilter(payload, appFilter)
  if type(payload) ~= "table" then
    return false
  end
  local needle = string.lower(trimStr(appFilter))
  if needle == "" then
    return true
  end

  local appName = string.lower(tostring(payload.app_name or ""))
  if string.find(appName, needle, 1, true) then
    return true
  end

  local appIcon = string.lower(tostring(payload.app_icon or ""))
  if string.find(appIcon, needle, 1, true) then
    return true
  end

  local hints = payload.hints
  if type(hints) == "table" then
    local desktopEntry = string.lower(tostring(hints["desktop-entry"] or hints["desktop_entry"] or ""))
    if desktopEntry ~= "" and string.find(desktopEntry, needle, 1, true) then
      return true
    end
  end

  return false
end

function storage.ingestNotification(data, payload, maxPerThread)
  if type(data) ~= "table" then
    data = storage.defaultData()
  end
  if type(payload) ~= "table" then
    return data, false
  end

  local summary = trimStr(tostring(payload.summary or ""))
  local body = trimStr(tostring(payload.body or ""))
  if summary == "" and body == "" then
    return data, false
  end
  if summary == "" then
    summary = "Unknown"
  end

  local threadId = summary
  if data.ignored and data.ignored[threadId] == true then
    return data, false
  end

  local ts = tonumber(payload.timestamp_ms or payload.timestampMs)
  if not ts or ts <= 0 then
    if noctalia and noctalia.nowMs then
      ts = noctalia.nowMs()
    else
      ts = os.time() * 1000
    end
  end
  local replacesId = tonumber(payload.replaces_id or payload.replacesId) or 0
  local appName = tostring(payload.app_name or payload.appName or "")
  local limit = clampMaxPerThread(maxPerThread)

  local idx = findThreadIndex(data.threads, threadId)
  local thread
  if idx then
    thread = data.threads[idx]
  else
    thread = {
      id = threadId,
      title = summary,
      unreadCount = 0,
      lastMessageAtMs = ts,
      lastPreview = "",
      messages = {},
    }
    table.insert(data.threads, thread)
  end

  local msgs = thread.messages
  local count = #msgs
  if count > 0 then
    local last = msgs[count]
    if last.summary == summary and last.body == body then
      local sameReplaces = replacesId > 0 and last.replacesId == replacesId
      local closeInTime = math.abs(ts - (tonumber(last.timestampMs) or 0)) <= DEDUP_WINDOW_MS
      if sameReplaces or closeInTime then
        return data, false
      end
    end
  end

  msgSeq = msgSeq + 1
  local msg = {
    id = "msg_" .. tostring(math.floor(ts)) .. "_" .. tostring(msgSeq),
    summary = summary,
    body = body,
    timestampMs = ts,
    appName = appName,
    replacesId = replacesId,
  }
  table.insert(msgs, msg)

  while #msgs > limit do
    table.remove(msgs, 1)
  end

  thread.unreadCount = (tonumber(thread.unreadCount) or 0) + 1
  thread.lastMessageAtMs = ts
  local previewSrc = body
  if previewSrc == "" then
    previewSrc = summary
  end
  thread.lastPreview = singleLinePreview(previewSrc)

  sortThreads(data.threads)
  return data, true
end

function storage.markThreadRead(data, threadId)
  if type(data) ~= "table" or type(data.threads) ~= "table" then
    return false
  end
  local idx = findThreadIndex(data.threads, threadId)
  if not idx then
    return false
  end
  if (tonumber(data.threads[idx].unreadCount) or 0) == 0 then
    return false
  end
  data.threads[idx].unreadCount = 0
  return true
end

function storage.markThreadUnread(data, threadId)
  if type(data) ~= "table" or type(data.threads) ~= "table" then
    return false
  end
  local idx = findThreadIndex(data.threads, threadId)
  if not idx then
    return false
  end
  local cur = tonumber(data.threads[idx].unreadCount) or 0
  if cur > 0 then
    return false
  end
  data.threads[idx].unreadCount = 1
  return true
end

function storage.markAllRead(data)
  if type(data) ~= "table" or type(data.threads) ~= "table" then
    return false
  end
  local changed = false
  for i = 1, #data.threads do
    if (tonumber(data.threads[i].unreadCount) or 0) > 0 then
      data.threads[i].unreadCount = 0
      changed = true
    end
  end
  return changed
end

function storage.toggleIgnoreThread(data, threadId, forceState)
  if type(data) ~= "table" or type(threadId) ~= "string" or threadId == "" then
    return false
  end
  if type(data.ignored) ~= "table" then
    data.ignored = {}
  end

  local nextIgnored
  if forceState ~= nil then
    nextIgnored = (forceState == true)
  else
    nextIgnored = not (data.ignored[threadId] == true)
  end

  local changed = false
  if nextIgnored then
    if data.ignored[threadId] ~= true then
      data.ignored[threadId] = true
      changed = true
    end
    local idx = findThreadIndex(data.threads, threadId)
    if idx and (tonumber(data.threads[idx].unreadCount) or 0) > 0 then
      data.threads[idx].unreadCount = 0
      changed = true
    end
  else
    if data.ignored[threadId] ~= nil then
      data.ignored[threadId] = nil
      changed = true
    end
  end
  return changed
end

function storage.deleteMessage(data, threadId, messageId)
  if type(data) ~= "table" or type(data.threads) ~= "table" then
    return false
  end
  local idx = findThreadIndex(data.threads, threadId)
  if not idx then
    return false
  end
  local thread = data.threads[idx]
  local msgs = thread.messages or {}
  local removed = false
  for i = #msgs, 1, -1 do
    if msgs[i].id == messageId then
      table.remove(msgs, i)
      removed = true
      break
    end
  end
  if not removed then
    return false
  end
  if #msgs == 0 then
    table.remove(data.threads, idx)
  else
    if (tonumber(thread.unreadCount) or 0) > #msgs then
      thread.unreadCount = #msgs
    end
    refreshThreadMeta(thread)
    sortThreads(data.threads)
  end
  return true
end

function storage.deleteThread(data, threadId)
  if type(data) ~= "table" or type(data.threads) ~= "table" then
    return false
  end
  local idx = findThreadIndex(data.threads, threadId)
  if not idx then
    return false
  end
  table.remove(data.threads, idx)
  return true
end

function storage.clearAll(data)
  if type(data) ~= "table" then
    return false
  end
  local hadThreads = type(data.threads) == "table" and #data.threads > 0
  data.threads = {}
  return hadThreads
end

function storage.totalUnread(data)
  if type(data) ~= "table" or type(data.threads) ~= "table" then
    return 0
  end
  local sum = 0
  for i = 1, #data.threads do
    local t = data.threads[i]
    if not (data.ignored and data.ignored[t.id] == true) then
      sum = sum + math.max(0, math.floor(tonumber(t.unreadCount) or 0))
    end
  end
  return sum
end

function storage.load(path)
  if not path or not noctalia or not noctalia.readFile then
    return storage.defaultData()
  end
  if noctalia.fileExists and not noctalia.fileExists(path) then
    return storage.defaultData()
  end
  local raw, readErr = noctalia.readFile(path)
  if not raw or raw == "" then
    if readErr and noctalia.log then
      noctalia.log("zapstash: failed to read inbox: " .. tostring(readErr))
    end
    return storage.defaultData()
  end
  local decoded, decodeErr = noctalia.json.decode(raw)
  if not decoded then
    if noctalia.log then
      noctalia.log("zapstash: failed to decode inbox.json: " .. tostring(decodeErr))
    end
    return storage.defaultData()
  end
  return storage.normalizeData(decoded)
end

function storage.save(path, data)
  if not path or not noctalia or not noctalia.writeFile then
    return false
  end
  local dir = string.match(path, "^(.*)/[^/]+$")
  if dir and dir ~= "" and noctalia.mkdirAll then
    noctalia.mkdirAll(dir)
  end
  local encoded, encErr = noctalia.json.encode(data, false)
  if not encoded then
    if noctalia.log then
      noctalia.log("zapstash: failed to encode inbox.json: " .. tostring(encErr))
    end
    return false
  end
  local ok, writeErr = noctalia.writeFile(path, encoded)
  if not ok and noctalia.log then
    noctalia.log("zapstash: failed to write inbox.json: " .. tostring(writeErr))
  end
  return ok == true
end

return storage
