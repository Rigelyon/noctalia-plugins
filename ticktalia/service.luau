--!nonstrict
-- service.luau — Headless TickTick Open API v1 sync, reminder scheduler, and completion handler.

local parser = require("./parser.luau")
local scheduler = require("./scheduler.luau")

local BASE_URL = "https://api.ticktick.com/open/v1"
local PANEL_ID = "rigelyon/ticktalia:panel"
local STATE_KEY = "ticktalia.state"
local COMMAND_KEY = "ticktalia.command"
local NOTIFIED_MAX_AGE_SEC = 7 * 86400
local LOCAL_TICK_MS = 5000

noctalia.setUpdateInterval(LOCAL_TICK_MS)

local function tr(key, subst)
  if noctalia and noctalia.tr then
    return noctalia.tr(key, subst)
  end
  return key
end

local function nowSeconds()
  if noctalia and noctalia.nowMs then
    return math.floor(noctalia.nowMs() / 1000)
  end
  return os.time()
end

local function localYmd(ts)
  if noctalia and noctalia.formatTime then
    return noctalia.formatTime("%Y-%m-%d", ts)
  end
  return os.date("%Y-%m-%d", ts)
end

local function loadConfig()
  local poll = tonumber(noctalia.getConfig("poll_interval_seconds")) or 300
  if poll < 30 then
    poll = 30
  elseif poll > 3600 then
    poll = 3600
  end
  return {
    apiToken = noctalia.string.trim(tostring(noctalia.getConfig("api_token") or "")),
    pollIntervalSeconds = poll,
    includeInbox = noctalia.getConfig("include_inbox") ~= false,
    inboxProjectId = noctalia.string.trim(tostring(noctalia.getConfig("inbox_project_id") or "")),
    notifyOverdueOnStartup = noctalia.getConfig("notify_overdue_on_startup") == true,
    showCountInBar = noctalia.getConfig("show_count_in_bar") == true,
  }
end

local cfg = loadConfig()
local configGeneration = 1
local syncInFlight = false
local isFirstEval = true
local authErrorNotified = false
local backoffSeconds = 0
local nextRetryAt = 0
local lastSyncAt = nil
local lastSyncTriggerAt = 0
local lastHandledCommandSeq = -1

local currentStatus = "unconfigured"
local currentErrorMessage = nil
local currentInboxWarning = nil
local activeTasks = {}
local notifiedMap = {}
local notifiedFilePath = nil

local function resolveNotifiedFilePath()
  if notifiedFilePath then
    return notifiedFilePath
  end
  if noctalia.pluginDataDir then
    local dir, _ = noctalia.pluginDataDir()
    if type(dir) == "string" and dir ~= "" then
      notifiedFilePath = dir .. "/notified.json"
    end
  end
  return notifiedFilePath
end

local function loadNotifiedMap()
  local path = resolveNotifiedFilePath()
  if not path or not noctalia.readFile then
    return
  end
  local raw, _ = noctalia.readFile(path)
  if type(raw) ~= "string" or raw == "" then
    return
  end
  local decoded, _ = noctalia.json.decode(raw)
  if type(decoded) == "table" and type(decoded.keys) == "table" then
    local pruned, changed = scheduler.pruneNotified(decoded.keys, nowSeconds(), NOTIFIED_MAX_AGE_SEC)
    notifiedMap = pruned
    if changed and noctalia.writeFile then
      local encoded, _ = noctalia.json.encode({ version = 1, keys = notifiedMap })
      if encoded then
        noctalia.writeFile(path, encoded)
      end
    end
  end
end

local function saveNotifiedMap()
  local path = resolveNotifiedFilePath()
  if not path or not noctalia.writeFile then
    return
  end
  local pruned, _ = scheduler.pruneNotified(notifiedMap, nowSeconds(), NOTIFIED_MAX_AGE_SEC)
  notifiedMap = pruned
  local encoded, _ = noctalia.json.encode({ version = 1, keys = notifiedMap })
  if encoded then
    noctalia.writeFile(path, encoded)
  end
end

local function formatDueDisplay(task, todayYmd)
  if not task.anchorTs then
    return ""
  end
  local dueDay = localYmd(task.anchorTs)
  if task.isAllDay then
    if dueDay == todayYmd then
      return tr("panel.all_day")
    end
    return noctalia.formatTime("%b %d", task.anchorTs)
  end
  if dueDay == todayYmd then
    return noctalia.formatTime("%H:%M", task.anchorTs)
  end
  return noctalia.formatTime("%b %d %H:%M", task.anchorTs)
end

local function formatNotifyBody(task, bucket)
  local parts = {}
  if task.projectName and task.projectName ~= "" then
    table.insert(parts, task.projectName)
  end
  if task.anchorTs then
    if task.isAllDay then
      table.insert(parts, tr("notify.all_day"))
    else
      local timeStr = noctalia.formatTime("%H:%M", task.anchorTs)
      table.insert(parts, tr("notify.due_now", { time = timeStr }))
    end
  end
  local header = table.concat(parts, " • ")
  if task.note and task.note ~= "" then
    local cleanNote = noctalia.string.trim(string.gsub(task.note, "%s+", " "))
    if #cleanNote > 100 then
      cleanNote = string.sub(cleanNote, 1, 97) .. "..."
    end
    if header ~= "" then
      return header .. "\n" .. cleanNote
    end
    return cleanNote
  end
  if bucket == "overdue" and header ~= "" then
    return header
  end
  return header
end

local function publishState()
  local nowSec = nowSeconds()
  local todayYmd = localYmd(nowSec)
  local sorted = scheduler.sortTasks(activeTasks, nowSec, todayYmd, localYmd)

  local counts = {
    focus = 0,
    overdue = 0,
    today = 0,
    upcoming = 0,
    nodate = 0,
    total = #sorted,
  }

  local projectMap = {}
  local uiTasks = {}
  for _, t in ipairs(sorted) do
    counts[t.bucket] = (counts[t.bucket] or 0) + 1
    local inFocus = scheduler.isWithinFocusWindow(t, nowSec, 7, todayYmd, localYmd)
    if inFocus then
      counts.focus = counts.focus + 1
    end

    local pid = tostring(t.projectId or "inbox")
    local pname = tostring(t.projectName or "Inbox")
    if not projectMap[pid] then
      projectMap[pid] = {
        id = pid,
        name = pname,
        color = t.projectColor or "",
        count = 0,
      }
    end
    projectMap[pid].count = projectMap[pid].count + 1

    local fullNote = ""
    local notePreview = ""
    if type(t.note) == "string" and t.note ~= "" then
      fullNote = noctalia.string.trim(t.note)
      if #fullNote > 800 then
        fullNote = string.sub(fullNote, 1, 797) .. "..."
      end
      notePreview = noctalia.string.trim(string.gsub(t.note, "%s+", " "))
      if #notePreview > 95 then
        notePreview = string.sub(notePreview, 1, 92) .. "..."
      end
    end

    table.insert(uiTasks, {
      id = t.id,
      projectId = pid,
      projectName = pname,
      projectColor = t.projectColor or "",
      title = t.title,
      note = fullNote,
      notePreview = notePreview,
      dueTs = t.anchorTs,
      dueDisplay = formatDueDisplay(t, todayYmd),
      isAllDay = t.isAllDay,
      hasReminders = type(t.reminders) == "table" and #t.reminders > 0,
      tags = t.tags or {},
      items = t.items or {},
      subtaskDone = t.subtaskDone or 0,
      subtaskTotal = t.subtaskTotal or 0,
      priority = t.priority,
      bucket = t.bucket,
      inFocus = inFocus,
    })
  end

  local projects = {}
  for _, p in pairs(projectMap) do
    table.insert(projects, p)
  end
  table.sort(projects, function(a, b)
    local aInbox = string.lower(a.name) == "inbox"
    local bInbox = string.lower(b.name) == "inbox"
    if aInbox ~= bInbox then
      return aInbox
    end
    return string.lower(a.name) < string.lower(b.name)
  end)

  noctalia.state.set(STATE_KEY, {
    status = currentStatus,
    showCountInBar = cfg.showCountInBar,
    lastSyncAt = lastSyncAt,
    lastSyncDisplay = lastSyncAt and noctalia.formatTime("%H:%M", lastSyncAt) or nil,
    errorMessage = currentErrorMessage,
    inboxWarning = currentInboxWarning,
    counts = counts,
    projects = projects,
    tasks = uiTasks,
  })
end

local function evaluateAndNotify()
  if cfg.apiToken == "" or currentStatus == "unconfigured" or currentStatus == "auth_error" then
    return
  end

  local nowSec = nowSeconds()
  local eval = scheduler.evaluateReminders(activeTasks, nowSec, notifiedMap, {
    isFirstEval = isFirstEval,
    notifyOverdueOnStartup = cfg.notifyOverdueOnStartup,
    maxPerBatch = 5,
  })
  isFirstEval = false

  if eval.dirty then
    saveNotifiedMap()
  end

  for _, item in ipairs(eval.toNotify) do
    local t = item.task
    local bucket = scheduler.classifyTask(t, nowSec, localYmd(nowSec), localYmd)
    local title = t.title ~= "" and t.title or "TickTick Task"
    if bucket == "overdue" then
      title = tr("notify.overdue_prefix", { title = title })
    end
    local body = formatNotifyBody(t, bucket)
    local ctx = tostring(t.projectId or "inbox") .. "\t" .. tostring(t.id)
    noctalia.notify(title, body, {
      actions = {
        { id = "complete", label = tr("notify.action_complete") },
      },
      onAction = "onNotifyAction",
      context = ctx,
    })
  end

  if eval.overflowCount > 0 then
    noctalia.notify(
      tr("notify.missed_summary_title"),
      tr("notify.missed_summary_body", { count = eval.overflowCount }),
      {
        actions = {},
        onAction = "onNotifyAction",
        context = "summary",
      }
    )
  end
end

local function handleAuthError()
  currentStatus = "auth_error"
  currentErrorMessage = tr("notify.auth_error_body")
  if not authErrorNotified then
    authErrorNotified = true
    noctalia.notifyError(tr("notify.auth_error_title"), tr("notify.auth_error_body"))
  end
  publishState()
end

local function handleBackoff(reasonMsg)
  local maxBackoff = math.max(300, cfg.pollIntervalSeconds)
  backoffSeconds = (backoffSeconds == 0) and 30 or math.min(maxBackoff, backoffSeconds * 2)
  nextRetryAt = nowSeconds() + backoffSeconds
  currentStatus = "backoff"
  currentErrorMessage = reasonMsg
  publishState()
end

local function authHeaders()
  return {
    "Authorization: Bearer " .. cfg.apiToken,
    "Accept: application/json",
  }
end

local function syncFromTickTick(force)
  if syncInFlight then
    return
  end
  if cfg.apiToken == "" then
    currentStatus = "unconfigured"
    currentErrorMessage = nil
    currentInboxWarning = nil
    activeTasks = {}
    publishState()
    return
  end
  if not force and currentStatus == "auth_error" then
    return
  end

  local nowSec = nowSeconds()
  if not force and backoffSeconds > 0 and nowSec < nextRetryAt then
    return
  end

  syncInFlight = true
  lastSyncTriggerAt = nowSec
  local gen = configGeneration

  if #activeTasks == 0 then
    currentStatus = "syncing"
    currentErrorMessage = nil
    publishState()
  end

  noctalia.http({
    url = BASE_URL .. "/project",
    method = "GET",
    headers = authHeaders(),
  }, function(projRes)
    if gen ~= configGeneration then
      syncInFlight = false
      return
    end

    if not projRes or not projRes.ok then
      syncInFlight = false
      handleBackoff("Network error contacting TickTick API")
      return
    end
    if projRes.status == 401 then
      syncInFlight = false
      handleAuthError()
      return
    end
    if projRes.status == 429 or projRes.status >= 500 or projRes.status < 200 or projRes.status >= 300 then
      syncInFlight = false
      handleBackoff("HTTP " .. tostring(projRes.status))
      return
    end

    local decodedProjects, _ = noctalia.json.decode(projRes.body or "[]")
    if type(decodedProjects) ~= "table" then
      syncInFlight = false
      handleBackoff("Invalid JSON from /project")
      return
    end

    local targets = {}
    local seenProjectIds = {}
    for _, p in ipairs(decodedProjects) do
      if type(p) == "table" and p.closed ~= true and p.id and tostring(p.id) ~= "" then
        local pid = tostring(p.id)
        seenProjectIds[pid] = true
        table.insert(targets, {
          id = pid,
          name = tostring(p.name or "Project"),
          color = tostring(p.color or ""),
          isInbox = false,
          allowGracefulFail = false,
        })
      end
    end

    if cfg.includeInbox then
      if cfg.inboxProjectId ~= "" then
        if not seenProjectIds[cfg.inboxProjectId] then
          table.insert(targets, {
            id = cfg.inboxProjectId,
            name = "Inbox",
            color = "",
            isInbox = true,
            allowGracefulFail = false,
          })
        end
      else
        table.insert(targets, {
          id = "inbox",
          name = "Inbox",
          color = "",
          isInbox = true,
          allowGracefulFail = true,
        })
      end
    end

    if #targets == 0 then
      syncInFlight = false
      authErrorNotified = false
      backoffSeconds = 0
      nextRetryAt = 0
      lastSyncAt = nowSeconds()
      currentStatus = "ready"
      currentErrorMessage = nil
      currentInboxWarning = nil
      activeTasks = {}
      publishState()
      evaluateAndNotify()
      return
    end

    local pending = #targets
    local collectedById = {}
    local fatalAuth = false
    local fatalBackoffMsg = nil
    local inboxWarn = nil

    for _, target in ipairs(targets) do
      local encodedId = noctalia.string.urlEncode(target.id)
      noctalia.http({
        url = BASE_URL .. "/project/" .. encodedId .. "/data",
        method = "GET",
        headers = authHeaders(),
      }, function(dataRes)
        if gen ~= configGeneration then
          pending = pending - 1
          if pending <= 0 then
            syncInFlight = false
          end
          return
        end

        if not dataRes or not dataRes.ok then
          if target.allowGracefulFail then
            inboxWarn = "Inbox sync failed (network)"
          else
            fatalBackoffMsg = "Network error fetching project " .. target.name
          end
        elseif dataRes.status == 401 then
          fatalAuth = true
        elseif dataRes.status == 429 or dataRes.status >= 500 then
          if target.allowGracefulFail and dataRes.status >= 500 then
            inboxWarn = "Inbox unavailable (HTTP " .. tostring(dataRes.status) .. ")"
          else
            fatalBackoffMsg = "HTTP " .. tostring(dataRes.status)
          end
        elseif dataRes.status < 200 or dataRes.status >= 300 then
          if target.allowGracefulFail then
            inboxWarn = "Inbox unavailable (HTTP " .. tostring(dataRes.status) .. ")"
            noctalia.log("ticktalia: " .. inboxWarn)
          else
            fatalBackoffMsg = "HTTP " .. tostring(dataRes.status)
          end
        else
          local decodedData, _ = noctalia.json.decode(dataRes.body or "{}")
          if type(decodedData) == "table" then
            local projMeta = {
              id = (type(decodedData.project) == "table" and decodedData.project.id) or target.id,
              name = (type(decodedData.project) == "table" and decodedData.project.name) or target.name,
              color = (type(decodedData.project) == "table" and decodedData.project.color) or target.color,
            }
            if type(decodedData.tasks) == "table" then
              for _, rawTask in ipairs(decodedData.tasks) do
                if type(rawTask) == "table" and (tonumber(rawTask.status) or 0) == 0 then
                  local norm = parser.normalizeTask(rawTask, projMeta)
                  if norm.id ~= "" then
                    collectedById[norm.id] = norm
                  end
                end
              end
            end
          end
        end

        pending = pending - 1
        if pending <= 0 then
          syncInFlight = false
          if fatalAuth then
            handleAuthError()
          elseif fatalBackoffMsg then
            handleBackoff(fatalBackoffMsg)
          else
            local merged = {}
            for _, t in pairs(collectedById) do
              table.insert(merged, t)
            end
            activeTasks = merged
            authErrorNotified = false
            backoffSeconds = 0
            nextRetryAt = 0
            lastSyncAt = nowSeconds()
            currentStatus = "ready"
            currentErrorMessage = nil
            currentInboxWarning = inboxWarn
            publishState()
            evaluateAndNotify()
          end
        end
      end)
    end
  end)
end

local function completeTask(projectId, taskId)
  if cfg.apiToken == "" or type(taskId) ~= "string" or taskId == "" then
    return
  end
  local pid = (type(projectId) == "string" and projectId ~= "") and projectId or "inbox"
  local url = BASE_URL .. "/project/" .. noctalia.string.urlEncode(pid) .. "/task/" .. noctalia.string.urlEncode(taskId) .. "/complete"

  noctalia.http({
    url = url,
    method = "POST",
    headers = {
      "Authorization: Bearer " .. cfg.apiToken,
      "Content-Type: application/json",
    },
    body = "{}",
  }, function(res)
    if not res or not res.ok then
      noctalia.notifyError(tr("notify.complete_error_title"), tr("notify.complete_error_body", { status = 0 }))
      return
    end
    if res.status == 401 then
      handleAuthError()
      return
    end
    if res.status < 200 or res.status >= 300 then
      noctalia.notifyError(tr("notify.complete_error_title"), tr("notify.complete_error_body", { status = res.status }))
      return
    end

    local remaining = {}
    for _, t in ipairs(activeTasks) do
      if t.id ~= taskId then
        table.insert(remaining, t)
      end
    end
    activeTasks = remaining
    publishState()
  end)
end

local function handleCommand(cmd)
  if type(cmd) ~= "table" then
    return
  end
  local seq = tonumber(cmd.seq) or 0
  if seq > 0 and seq <= lastHandledCommandSeq then
    return
  end
  if seq > 0 then
    lastHandledCommandSeq = seq
  end

  if cmd.action == "sync" then
    backoffSeconds = 0
    nextRetryAt = 0
    syncFromTickTick(true)
  elseif cmd.action == "complete" then
    completeTask(cmd.projectId, cmd.taskId)
  end
end

function onNotifyAction(actionId, context)
  if actionId == "default" then
    if noctalia.togglePanel then
      noctalia.togglePanel(PANEL_ID)
    end
    return
  end
  if actionId == "complete" and type(context) == "string" then
    local pid, tid = string.match(context, "^([^\t]*)\t(.+)$")
    if tid and tid ~= "" then
      completeTask(pid, tid)
    end
  end
end

function onConfigChanged()
  local oldToken = cfg.apiToken
  local newCfg = loadConfig()
  cfg = newCfg
  configGeneration = configGeneration + 1
  syncInFlight = false

  if cfg.apiToken ~= oldToken then
    authErrorNotified = false
    backoffSeconds = 0
    nextRetryAt = 0
  end

  syncFromTickTick(true)
end

function onEnable()
  syncFromTickTick(true)
end

function onIpc(event, payload)
  if event == "sync" then
    backoffSeconds = 0
    nextRetryAt = 0
    syncFromTickTick(true)
  elseif event == "complete" and type(payload) == "string" then
    local pid, tid = string.match(payload, "^([^\t]*)\t(.+)$")
    if tid and tid ~= "" then
      completeTask(pid, tid)
    end
  end
end

function update()
  evaluateAndNotify()
  local nowSec = nowSeconds()
  if cfg.apiToken ~= "" and not syncInFlight then
    if currentStatus == "backoff" then
      if nowSec >= nextRetryAt then
        syncFromTickTick(false)
      end
    elseif currentStatus ~= "auth_error" then
      if (nowSec - lastSyncTriggerAt) >= cfg.pollIntervalSeconds then
        syncFromTickTick(false)
      end
    end
  end
end

noctalia.state.watch(COMMAND_KEY, handleCommand)
loadNotifiedMap()
publishState()
syncFromTickTick(true)
