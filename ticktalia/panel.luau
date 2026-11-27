--!nonstrict
-- panel.luau — Ticktalia grouped task panel with KPI filter cards and quick-complete actions.

local STATE_KEY = "ticktalia.state"
local COMMAND_KEY = "ticktalia.command"

local isOpen = false
local activeFilter = "all" -- "all" | "overdue" | "today" | "upcoming"
local commandSeq = 0
local currentState = nil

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

local renderNow

local function setFilter(bucket)
  if activeFilter == bucket then
    activeFilter = "all"
  else
    activeFilter = bucket
  end
  renderNow()
end

local function priorityMeta(priority)
  local p = tonumber(priority) or 0
  if p >= 5 then
    return tr("panel.priority_high"), "error"
  elseif p >= 3 then
    return tr("panel.priority_medium"), "#f59e0b"
  elseif p >= 1 then
    return tr("panel.priority_low"), "primary"
  end
  return nil, "outline/0.45"
end

local function buildKpiCard(keyName, label, count, accentColor, isSelected, onPress)
  local hasCount = (count or 0) > 0
  local bg = "surface_container"
  if isSelected then
    bg = accentColor .. "/0.14"
  elseif hasCount and keyName == "overdue" then
    bg = "error/0.08"
  end

  local borderCol = isSelected and accentColor or "outline/0.3"
  local borderW = isSelected and 2 or 1

  return ui.column({
    key = "kpi_" .. keyName,
    flexGrow = 1,
    fill = bg,
    border = borderCol,
    borderWidth = borderW,
    radius = 10,
    paddingH = 10,
    paddingV = 8,
    gap = 2,
    onClick = onPress,
  }, {
    ui.row({
      gap = 6,
      align = "center",
      justify = "space_between",
    }, {
      ui.label({
        text = label,
        fontSize = 10,
        fontWeight = "semibold",
        color = isSelected and accentColor or "on_surface_variant",
      }),
      ui.box({
        width = 7,
        height = 7,
        radius = 4,
        fill = hasCount and accentColor or "outline/0.4",
      }),
    }),
    ui.label({
      text = tostring(count or 0),
      fontSize = 18,
      fontWeight = "bold",
      color = (hasCount and (keyName == "overdue" or isSelected)) and accentColor or "on_surface",
    }),
  })
end

local function buildStatusBanner(status, errorMessage, inboxWarning)
  if status == "auth_error" then
    return ui.row({
      key = "banner_auth",
      fill = "error/0.12",
      border = "error/0.5",
      borderWidth = 1,
      radius = 10,
      padding = 10,
      gap = 10,
      align = "center",
    }, {
      ui.glyph({ name = "alert-triangle", size = 18, color = "error" }),
      ui.column({ flexGrow = 1, gap = 2 }, {
        ui.label({ text = tr("panel.auth_error_title"), fontSize = 12, fontWeight = "bold", color = "error" }),
        ui.label({ text = tr("panel.auth_error_body"), fontSize = 11, color = "on_surface_variant", maxLines = 3 }),
      }),
      ui.button({
        key = "btn_banner_settings",
        text = tr("panel.open_settings"),
        variant = "outline",
        controlSize = "sm",
        onClick = function()
          if noctalia and noctalia.openSettings then
            noctalia.openSettings()
          end
        end,
      }),
    })
  end

  if status == "backoff" then
    return ui.row({
      key = "banner_backoff",
      fill = "#f59e0b/0.12",
      border = "#f59e0b/0.5",
      borderWidth = 1,
      radius = 10,
      padding = 10,
      gap = 10,
      align = "center",
    }, {
      ui.glyph({ name = "alert-circle", size = 18, color = "#f59e0b" }),
      ui.column({ flexGrow = 1, gap = 2 }, {
        ui.label({ text = tr("panel.backoff_title"), fontSize = 12, fontWeight = "bold", color = "#f59e0b" }),
        ui.label({ text = tostring(errorMessage or ""), fontSize = 11, color = "on_surface_variant", maxLines = 2 }),
      }),
      ui.button({
        key = "btn_retry",
        text = tr("panel.retry_now"),
        variant = "outline",
        controlSize = "sm",
        onClick = function()
          sendCommand({ action = "sync" })
        end,
      }),
    })
  end

  if type(inboxWarning) == "string" and inboxWarning ~= "" then
    return ui.row({
      key = "banner_inbox_warn",
      fill = "surface_container",
      border = "outline/0.35",
      borderWidth = 1,
      radius = 8,
      paddingH = 10,
      paddingV = 6,
      gap = 8,
      align = "center",
    }, {
      ui.glyph({ name = "info-circle", size = 14, color = "on_surface_variant" }),
      ui.label({ text = inboxWarning, fontSize = 11, color = "on_surface_variant", flexGrow = 1, maxLines = 2 }),
    })
  end

  return nil
end

local function buildTaskCard(task)
  local prioLabel, prioColor = priorityMeta(task.priority)
  local isOverdue = task.bucket == "overdue"
  local stripeColor = isOverdue and "error" or prioColor
  local isInbox = string.lower(tostring(task.projectName or "")) == "inbox"

  local metaChildren = {
    ui.row({
      gap = 4,
      align = "center",
    }, {
      ui.glyph({
        name = isInbox and "inbox" or "folder",
        size = 11,
        color = "on_surface_variant",
      }),
      ui.label({
        text = tostring(task.projectName or "Inbox"),
        fontSize = 11,
        color = "on_surface_variant",
        maxLines = 1,
      }),
    }),
  }

  if type(task.dueDisplay) == "string" and task.dueDisplay ~= "" then
    table.insert(metaChildren, ui.row({
      gap = 3,
      align = "center",
    }, {
      ui.glyph({
        name = task.isAllDay and "calendar" or "clock",
        size = 11,
        color = isOverdue and "error" or "on_surface_variant",
      }),
      ui.label({
        text = task.dueDisplay,
        fontSize = 11,
        fontWeight = isOverdue and "semibold" or "normal",
        color = isOverdue and "error" or "on_surface_variant",
      }),
    }))
  end

  if prioLabel then
    table.insert(metaChildren, ui.row({
      fill = prioColor .. "/0.14",
      radius = 4,
      paddingH = 5,
      paddingV = 1,
      align = "center",
    }, {
      ui.label({
        text = prioLabel,
        fontSize = 10,
        fontWeight = "semibold",
        color = prioColor,
      }),
    }))
  end

  if task.hasReminders then
    table.insert(metaChildren, ui.glyph({
      name = "bell",
      size = 11,
      color = "primary",
    }))
  end

  local bodyChildren = {
    ui.label({
      text = tostring(task.title or ""),
      fontSize = 13,
      fontWeight = "semibold",
      color = "on_surface",
      maxLines = 2,
    }),
  }

  if type(task.note) == "string" and task.note ~= "" then
    table.insert(bodyChildren, ui.label({
      text = task.note,
      fontSize = 11,
      color = "on_surface_variant",
      maxLines = 1,
    }))
  end

  table.insert(bodyChildren, ui.row({
    gap = 8,
    align = "center",
  }, metaChildren))

  return ui.row({
    key = "task_" .. tostring(task.id),
    fill = "surface_container",
    border = isOverdue and "error/0.35" or "outline/0.25",
    borderWidth = 1,
    radius = 10,
    paddingH = 10,
    paddingV = 9,
    gap = 10,
    align = "center",
  }, {
    ui.box({
      width = 4,
      height = 34,
      radius = 2,
      fill = stripeColor,
    }),
    ui.column({
      flexGrow = 1,
      gap = 4,
    }, bodyChildren),
    ui.button({
      key = "done_" .. tostring(task.id),
      glyph = "check",
      glyphSize = 14,
      variant = "outline",
      controlSize = "sm",
      tooltip = tr("panel.complete_tooltip"),
      onClick = function()
        sendCommand({
          action = "complete",
          projectId = tostring(task.projectId or "inbox"),
          taskId = tostring(task.id),
        })
      end,
    }),
  })
end

local function buildEmptyState(status)
  if status == "unconfigured" then
    return ui.column({
      key = "empty_unconfigured",
      fill = "surface_container",
      border = "outline/0.25",
      borderWidth = 1,
      radius = 12,
      padding = 20,
      gap = 10,
      align = "center",
    }, {
      ui.row({
        width = 42,
        height = 42,
        radius = 12,
        fill = "primary/0.14",
        align = "center",
        justify = "center",
      }, {
        ui.glyph({ name = "key", size = 20, color = "primary" }),
      }),
      ui.label({
        text = tr("panel.unconfigured_title"),
        fontSize = 14,
        fontWeight = "bold",
        color = "on_surface",
        textAlign = "center",
      }),
      ui.label({
        text = tr("panel.unconfigured_body"),
        fontSize = 12,
        color = "on_surface_variant",
        textAlign = "center",
        maxLines = 4,
      }),
      ui.button({
        key = "btn_setup_settings",
        text = tr("panel.open_settings"),
        glyph = "settings",
        variant = "primary",
        controlSize = "md",
        onClick = function()
          if noctalia and noctalia.openSettings then
            noctalia.openSettings()
          end
        end,
      }),
    })
  end

  local isFiltered = activeFilter ~= "all"
  return ui.column({
    key = "empty_caught_up",
    fill = "surface_container",
    border = "outline/0.2",
    borderWidth = 1,
    radius = 12,
    padding = 24,
    gap = 8,
    align = "center",
  }, {
    ui.row({
      width = 42,
      height = 42,
      radius = 21,
      fill = "primary/0.12",
      align = "center",
      justify = "center",
    }, {
      ui.glyph({ name = "circle-check", size = 22, color = "primary" }),
    }),
    ui.label({
      text = isFiltered and tr("panel.empty_filter_title") or tr("panel.empty_title"),
      fontSize = 14,
      fontWeight = "bold",
      color = "on_surface",
      textAlign = "center",
    }),
    ui.label({
      text = isFiltered and tr("panel.empty_filter_body") or tr("panel.empty_body"),
      fontSize = 12,
      color = "on_surface_variant",
      textAlign = "center",
      maxLines = 3,
    }),
    ui.button({
      key = "btn_empty_action",
      text = isFiltered and tr("panel.filter_all") or tr("panel.retry_now"),
      variant = "outline",
      controlSize = "sm",
      onClick = function()
        if isFiltered then
          activeFilter = "all"
          renderNow()
        else
          sendCommand({ action = "sync" })
        end
      end,
    }),
  })
end

renderNow = function()
  if not isOpen or not panel then
    return
  end

  local st = type(currentState) == "table" and currentState or {}
  local status = st.status or "unconfigured"
  local counts = type(st.counts) == "table" and st.counts or {}
  local tasks = type(st.tasks) == "table" and st.tasks or {}

  local subtitle = tr("panel.not_synced")
  if status == "syncing" then
    subtitle = tr("panel.syncing")
  elseif st.lastSyncDisplay then
    subtitle = tr("panel.synced_at", { time = st.lastSyncDisplay })
  elseif status == "unconfigured" then
    subtitle = tr("widget.status_unconfigured")
  end

  local headerRow = ui.row({
    gap = 10,
    align = "center",
    justify = "space_between",
  }, {
    ui.row({
      gap = 10,
      align = "center",
      flexGrow = 1,
    }, {
      ui.row({
        width = 36,
        height = 36,
        radius = 10,
        fill = "primary/0.14",
        border = "primary/0.3",
        borderWidth = 1,
        align = "center",
        justify = "center",
      }, {
        ui.glyph({ name = "checkbox", size = 18, color = "primary" }),
      }),
      ui.column({ gap = 1, flexGrow = 1 }, {
        ui.label({ text = tr("panel.title"), fontSize = 15, fontWeight = "bold", color = "on_surface" }),
        ui.label({ text = subtitle, fontSize = 11, color = "on_surface_variant" }),
      }),
    }),
    ui.row({ gap = 4, align = "center" }, {
      ui.button({
        key = "btn_refresh",
        glyph = "rotate",
        glyphSize = 15,
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.refresh_tooltip"),
        onClick = function()
          sendCommand({ action = "sync" })
        end,
      }),
      ui.button({
        key = "btn_settings",
        glyph = "settings",
        glyphSize = 15,
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.settings_tooltip"),
        onClick = function()
          if noctalia and noctalia.openSettings then
            noctalia.openSettings()
          end
        end,
      }),
    }),
  })

  local kpiRow = ui.row({ gap = 8, align = "stretch" }, {
    buildKpiCard("overdue", tr("panel.filter_overdue"), counts.overdue, "error", activeFilter == "overdue", function()
      setFilter("overdue")
    end),
    buildKpiCard("today", tr("panel.filter_today"), counts.today, "primary", activeFilter == "today", function()
      setFilter("today")
    end),
    buildKpiCard("upcoming", tr("panel.filter_upcoming"), counts.upcoming, "tertiary", activeFilter == "upcoming", function()
      setFilter("upcoming")
    end),
  })

  local sectionsOrder = {
    { bucket = "overdue", title = tr("panel.section_overdue"), color = "error" },
    { bucket = "today", title = tr("panel.section_today"), color = "primary" },
    { bucket = "upcoming", title = tr("panel.section_upcoming"), color = "on_surface_variant" },
    { bucket = "nodate", title = tr("panel.section_nodate"), color = "on_surface_variant" },
  }

  local byBucket = { overdue = {}, today = {}, upcoming = {}, nodate = {} }
  for _, t in ipairs(tasks) do
    local b = t.bucket or "nodate"
    if activeFilter == "all" or activeFilter == b then
      if not byBucket[b] then
        byBucket[b] = {}
      end
      table.insert(byBucket[b], t)
    end
  end

  local scrollChildren = {}
  for _, sec in ipairs(sectionsOrder) do
    local items = byBucket[sec.bucket]
    if items and #items > 0 then
      table.insert(scrollChildren, ui.row({
        key = "sec_" .. sec.bucket,
        gap = 6,
        paddingV = 2,
        align = "center",
        justify = "space_between",
      }, {
        ui.label({
          text = sec.title,
          fontSize = 10,
          fontWeight = "bold",
          color = sec.color,
        }),
        ui.label({
          text = tostring(#items),
          fontSize = 10,
          fontWeight = "semibold",
          color = "on_surface_variant",
        }),
      }))
      for _, task in ipairs(items) do
        table.insert(scrollChildren, buildTaskCard(task))
      end
    end
  end

  if #scrollChildren == 0 then
    table.insert(scrollChildren, buildEmptyState(status))
  end

  local rootChildren = {
    headerRow,
    kpiRow,
  }

  local banner = buildStatusBanner(status, st.errorMessage, st.inboxWarning)
  if banner then
    table.insert(rootChildren, banner)
  end

  table.insert(rootChildren, ui.scroll({
    key = "task_scroll",
    flexGrow = 1,
    gap = 6,
  }, scrollChildren))

  panel.render(ui.column({
    padding = 14,
    gap = 10,
    flexGrow = 1,
  }, rootChildren))
end

function onOpen()
  isOpen = true
  currentState = noctalia.state.get(STATE_KEY)
  renderNow()
end

function onClose()
  isOpen = false
end

noctalia.state.watch(STATE_KEY, function(val)
  currentState = val
  renderNow()
end)

currentState = noctalia.state.get(STATE_KEY)
