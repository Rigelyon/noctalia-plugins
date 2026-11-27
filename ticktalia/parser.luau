--!nonstrict
-- parser.luau — Pure date, timezone, and iCalendar TRIGGER parser for TickTick tasks.

local M = {}

local function daysFromCivil(y, m, d)
  if m <= 2 then
    y = y - 1
  end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local mAdj = m + (m > 2 and -3 or 9)
  local doy = math.floor((153 * mAdj + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

function M.localUtcOffsetSeconds(unixSec)
  local ref = unixSec or os.time()
  local localTbl = os.date("*t", ref)
  local utcTbl = os.date("!*t", ref)
  local localAsUtc = daysFromCivil(localTbl.year, localTbl.month, localTbl.day) * 86400
    + localTbl.hour * 3600 + localTbl.min * 60 + localTbl.sec
  local utcAsUtc = daysFromCivil(utcTbl.year, utcTbl.month, utcTbl.day) * 86400
    + utcTbl.hour * 3600 + utcTbl.min * 60 + utcTbl.sec
  return localAsUtc - utcAsUtc
end

function M.parseIso8601(dateStr, fallbackOffsetSec)
  if type(dateStr) ~= "string" or dateStr == "" then
    return nil
  end

  local yStr, mStr, dStr, hStr, minStr, sStr, rest =
    string.match(dateStr, "^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)(.*)$")

  if not yStr then
    yStr, mStr, dStr = string.match(dateStr, "^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not yStr then
      return nil
    end
    hStr, minStr, sStr, rest = "0", "0", "0", ""
  end

  local y = tonumber(yStr)
  local m = tonumber(mStr)
  local d = tonumber(dStr)
  local h = tonumber(hStr)
  local min = tonumber(minStr)
  local s = tonumber(sStr)

  if not y or not m or not d or not h or not min or not s then
    return nil
  end
  if m < 1 or m > 12 or d < 1 or d > 31 or h > 23 or min > 59 or s > 60 then
    return nil
  end

  -- Strip optional fractional seconds (.000)
  rest = string.gsub(rest or "", "^%.%d+", "")

  local offsetSec = nil
  if rest == "Z" or rest == "z" then
    offsetSec = 0
  elseif rest ~= "" then
    local signChar, offHStr, offMStr = string.match(rest, "^([%+%-])(%d%d):?(%d%d)$")
    if not signChar then
      return nil
    end
    local offH = tonumber(offHStr) or 0
    local offM = tonumber(offMStr) or 0
    local absOffset = offH * 3600 + offM * 60
    offsetSec = (signChar == "-") and -absOffset or absOffset
  end

  local civilUtc = daysFromCivil(y, m, d) * 86400 + h * 3600 + min * 60 + s
  if offsetSec == nil then
    offsetSec = fallbackOffsetSec ~= nil and fallbackOffsetSec or M.localUtcOffsetSeconds(civilUtc)
  end

  return civilUtc - offsetSec
end

function M.parseTriggerOffset(triggerStr)
  if type(triggerStr) ~= "string" or triggerStr == "" then
    return nil
  end

  local upper = string.upper(triggerStr)
  local colonPos = string.find(upper, ":", 1, true)
  local value = colonPos and string.sub(upper, colonPos + 1) or upper
  value = string.match(value, "^%s*(.-)%s*$") or ""
  if value == "" then
    return nil
  end

  local sign = 1
  local first = string.sub(value, 1, 1)
  if first == "-" then
    sign = -1
    value = string.sub(value, 2)
  elseif first == "+" then
    value = string.sub(value, 2)
  end

  if string.sub(value, 1, 1) ~= "P" then
    return nil
  end

  local body = string.sub(value, 2)
  if body == "" then
    return nil
  end

  local datePart, timePart = string.match(body, "^([^T]*)T(.*)$")
  if not datePart then
    datePart = body
    timePart = ""
  end

  local total = 0
  local hasUnit = false

  if datePart ~= "" then
    local restDate = datePart
    local weeks = string.match(restDate, "^(%d+)W")
    if weeks then
      total = total + (tonumber(weeks) or 0) * 7 * 86400
      restDate = string.gsub(restDate, "^%d+W", "", 1)
      hasUnit = true
    end
    local days = string.match(restDate, "^(%d+)D")
    if days then
      total = total + (tonumber(days) or 0) * 86400
      restDate = string.gsub(restDate, "^%d+D", "", 1)
      hasUnit = true
    end
    if restDate ~= "" then
      return nil
    end
  end

  if timePart ~= "" then
    local restTime = timePart
    local hours = string.match(restTime, "^(%d+)H")
    if hours then
      total = total + (tonumber(hours) or 0) * 3600
      restTime = string.gsub(restTime, "^%d+H", "", 1)
      hasUnit = true
    end
    local mins = string.match(restTime, "^(%d+)M")
    if mins then
      total = total + (tonumber(mins) or 0) * 60
      restTime = string.gsub(restTime, "^%d+M", "", 1)
      hasUnit = true
    end
    local secs = string.match(restTime, "^(%d+)S")
    if secs then
      total = total + (tonumber(secs) or 0)
      restTime = string.gsub(restTime, "^%d+S", "", 1)
      hasUnit = true
    end
    if restTime ~= "" then
      return nil
    end
  end

  if not hasUnit then
    return nil
  end

  return sign * total
end

function M.normalizeTask(rawTask, projectMeta)
  local task = type(rawTask) == "table" and rawTask or {}
  local proj = type(projectMeta) == "table" and projectMeta or {}
  local isAllDay = (task.isAllDay == true) or (task.allDay == true)
  local note = ""
  if type(task.content) == "string" and task.content ~= "" then
    note = task.content
  elseif type(task.desc) == "string" and task.desc ~= "" then
    note = task.desc
  end

  local reminders = {}
  if type(task.reminders) == "table" then
    for _, r in ipairs(task.reminders) do
      if type(r) == "string" and r ~= "" then
        table.insert(reminders, r)
      end
    end
  end

  local dueTs = M.parseIso8601(task.dueDate)
  local startTs = M.parseIso8601(task.startDate)
  local anchorTs = dueTs or startTs

  local tags = {}
  if type(task.tags) == "table" then
    for _, tag in ipairs(task.tags) do
      if type(tag) == "string" and tag ~= "" then
        table.insert(tags, tag)
      end
    end
  end

  local items = {}
  local subtaskDone = 0
  local subtaskTotal = 0
  if type(task.items) == "table" then
    for _, item in ipairs(task.items) do
      if type(item) == "table" and type(item.title) == "string" and item.title ~= "" then
        local completed = (tonumber(item.status) or 0) ~= 0
        subtaskTotal = subtaskTotal + 1
        if completed then
          subtaskDone = subtaskDone + 1
        end
        table.insert(items, {
          id = tostring(item.id or subtaskTotal),
          title = item.title,
          completed = completed,
        })
      end
    end
  end

  local rawColor = tostring(proj.color or "")
  local projectColor = string.match(rawColor, "^#%x%x%x%x%x%x$") and rawColor or ""

  return {
    id = tostring(task.id or ""),
    projectId = tostring(task.projectId or proj.id or "inbox"),
    projectName = tostring(proj.name or "Inbox"),
    projectColor = projectColor,
    title = tostring(task.title or ""),
    note = note,
    startDate = task.startDate,
    dueDate = task.dueDate,
    startTs = startTs,
    dueTs = dueTs,
    anchorTs = anchorTs,
    isAllDay = isAllDay,
    timeZone = type(task.timeZone) == "string" and task.timeZone or "",
    reminders = reminders,
    tags = tags,
    items = items,
    subtaskDone = subtaskDone,
    subtaskTotal = subtaskTotal,
    priority = tonumber(task.priority) or 0,
    status = tonumber(task.status) or 0,
  }
end

function M.computeTaskTriggers(task)
  if type(task) ~= "table" or task.id == "" then
    return {}
  end

  local anchorTs = task.anchorTs or task.dueTs or task.startTs
  if not anchorTs then
    return {}
  end

  local triggers = {}
  local seenTs = {}

  local function addTrigger(ts)
    if not seenTs[ts] then
      seenTs[ts] = true
      table.insert(triggers, {
        triggerTs = ts,
        triggerKey = task.id .. ":" .. tostring(ts),
      })
    end
  end

  if type(task.reminders) == "table" and #task.reminders > 0 then
    for _, rem in ipairs(task.reminders) do
      local offset = M.parseTriggerOffset(rem)
      if offset ~= nil then
        addTrigger(anchorTs + offset)
      end
    end
  elseif not task.isAllDay then
    addTrigger(anchorTs)
  end

  table.sort(triggers, function(a, b)
    return a.triggerTs < b.triggerTs
  end)

  return triggers
end

return M
