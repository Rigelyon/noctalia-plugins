--!nonstrict
-- scheduler.luau — Pure bucket classification, sorting, deduplication, and reminder evaluation.

local parser = require("./parser.luau")

local M = {}

local BUCKET_ORDER = {
  overdue = 1,
  today = 2,
  upcoming = 3,
  nodate = 4,
}

local function defaultLocalYmd(ts)
  return os.date("%Y-%m-%d", ts)
end

function M.classifyTask(task, nowSec, todayYmd, localYmdFn)
  if type(task) ~= "table" or not task.anchorTs then
    return "nodate"
  end

  local ymdFn = localYmdFn or defaultLocalYmd
  local today = todayYmd or ymdFn(nowSec)
  local dueDay = ymdFn(task.anchorTs)

  if task.isAllDay then
    if dueDay < today then
      return "overdue"
    elseif dueDay == today then
      return "today"
    else
      return "upcoming"
    end
  end

  if task.anchorTs < nowSec then
    return "overdue"
  elseif dueDay == today then
    return "today"
  else
    return "upcoming"
  end
end

function M.isWithinFocusWindow(task, nowSec, days, todayYmd, localYmdFn)
  local bucket = M.classifyTask(task, nowSec, todayYmd, localYmdFn)
  if bucket == "overdue" or bucket == "today" then
    return true
  end
  if bucket == "upcoming" and task and task.anchorTs then
    local horizonSec = (days or 7) * 86400
    return task.anchorTs <= (nowSec + horizonSec)
  end
  return false
end

function M.sortTasks(tasks, nowSec, todayYmd, localYmdFn)
  local list = {}
  for _, t in ipairs(tasks or {}) do
    local bucket = M.classifyTask(t, nowSec, todayYmd, localYmdFn)
    local copy = {}
    for k, v in pairs(t) do
      copy[k] = v
    end
    copy.bucket = bucket
    table.insert(list, copy)
  end

  table.sort(list, function(a, b)
    local ba = BUCKET_ORDER[a.bucket] or 9
    local bb = BUCKET_ORDER[b.bucket] or 9
    if ba ~= bb then
      return ba < bb
    end
    local ta = a.anchorTs or math.huge
    local tb = b.anchorTs or math.huge
    if ta ~= tb then
      return ta < tb
    end
    local pa = a.priority or 0
    local pb = b.priority or 0
    if pa ~= pb then
      return pa > pb
    end
    return (a.title or "") < (b.title or "")
  end)

  return list
end

function M.pruneNotified(notifiedMap, nowSec, maxAgeSec)
  local maxAge = maxAgeSec or (7 * 86400)
  local result = {}
  local changed = false
  for key, recordedAt in pairs(notifiedMap or {}) do
    if type(recordedAt) == "number" and (nowSec - recordedAt) <= maxAge then
      result[key] = recordedAt
    else
      changed = true
    end
  end
  return result, changed
end

function M.evaluateReminders(tasks, nowSec, notifiedMap, options)
  local opts = options or {}
  local isFirstEval = opts.isFirstEval == true
  local notifyOverdueOnStartup = opts.notifyOverdueOnStartup == true
  local maxPerBatch = opts.maxPerBatch or 5

  local dueItems = {}
  for _, task in ipairs(tasks or {}) do
    if (task.status or 0) == 0 then
      local triggers = parser.computeTaskTriggers(task)
      for _, trig in ipairs(triggers) do
        if trig.triggerTs <= nowSec and notifiedMap[trig.triggerKey] == nil then
          table.insert(dueItems, {
            task = task,
            triggerTs = trig.triggerTs,
            triggerKey = trig.triggerKey,
          })
        end
      end
    end
  end

  table.sort(dueItems, function(a, b)
    if a.triggerTs ~= b.triggerTs then
      return a.triggerTs < b.triggerTs
    end
    return (a.task.priority or 0) > (b.task.priority or 0)
  end)

  local toNotify = {}
  local suppressedCount = 0
  local overflowCount = 0
  local dirty = false

  local suppressAll = isFirstEval and (not notifyOverdueOnStartup)

  for _, item in ipairs(dueItems) do
    notifiedMap[item.triggerKey] = nowSec
    dirty = true
    if suppressAll then
      suppressedCount = suppressedCount + 1
    elseif #toNotify < maxPerBatch then
      table.insert(toNotify, item)
    else
      overflowCount = overflowCount + 1
    end
  end

  return {
    toNotify = toNotify,
    suppressedCount = suppressedCount,
    overflowCount = overflowCount,
    dirty = dirty,
  }
end

return M
