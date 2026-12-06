--!nonstrict
-- panel.luau — Screen Toolkit panel with quick capture actions, recording controls, and activity history.

local state = require("./state.luau")

local STATE_KEY = "screen_toolkit.state"
local COMMAND_KEY = "screen_toolkit.command"

local isOpen = false
local activeFilter = "all" -- "all" | "screenshot" | "ocr" | "qr" | "recording"
local expandedIds = {}
local commandSeq = 0
local currentState = nil

local function tr(key, subst)
  if noctalia and noctalia.tr then
    return noctalia.tr(key, subst)
  end
  return key
end

local function sendCommand(action, extra)
  commandSeq = commandSeq + 1
  local now = (noctalia and noctalia.nowMs) and noctalia.nowMs() or 0
  local payload = {}
  if type(extra) == "table" then
    for k, v in pairs(extra) do
      payload[k] = v
    end
  end
  payload.action = action
  payload.seq = now + commandSeq
  noctalia.state.set(COMMAND_KEY, payload)
end

local function runCaptureAction(action)
  -- Close the panel before capturing or spawning an interactive picker so it stays out of frame.
  if panel and panel.close then
    panel.close()
  end
  sendCommand(action, { fromPanel = true })
end

local renderNow

local function filterMatches(item, filter)
  if filter == "all" then
    return true
  elseif filter == "recording" then
    return item.kind == "recording" or item.kind == "replay"
  end
  return item.kind == filter
end

local function kindMeta(kind)
  if kind == "screenshot" then
    return tr("panel.kind_screenshot"), "primary", "photo"
  elseif kind == "ocr" then
    return tr("panel.kind_ocr"), "secondary", "scan"
  elseif kind == "qr" then
    return tr("panel.kind_qr"), "tertiary", "qrcode"
  elseif kind == "replay" then
    return tr("panel.kind_replay"), "secondary", "repeat"
  end
  return tr("panel.kind_recording"), "error", "video"
end

local function buildQuickButton(keyName, label, glyphName, actionName)
  return ui.button({
    key = keyName,
    text = label,
    glyph = glyphName,
    glyphSize = 14,
    fontSize = 11,
    variant = "outline",
    controlSize = "sm",
    flexGrow = 1,
    onClick = function()
      runCaptureAction(actionName)
    end,
  })
end

local function buildRecordingBanner(s)
  local recState = s.recordState or "idle"
  if recState == "idle" then
    return nil
  end

  local modeLabel = tostring(s.recordMode or "fullscreen")
  local elapsedStr = state.formatDuration(tonumber(s.elapsedSec) or 0)
  local isMuted = s.isMicMuted == true

  local statusTitle = tr("panel.status_recording", { mode = modeLabel })
  local accent = "error"
  if recState == "replaying" then
    statusTitle = tr("panel.status_replaying", { mode = modeLabel })
    accent = "secondary"
  elseif recState == "pending" or recState == "replay_pending" then
    statusTitle = tr("panel.status_starting")
    accent = "primary"
  end

  local controls = {
    ui.button({
      key = "banner_mic",
      text = isMuted and tr("panel.mic_muted") or tr("panel.mic_live"),
      glyph = isMuted and "microphone-off" or "microphone",
      glyphSize = 13,
      fontSize = 11,
      variant = isMuted and "outline" or "primary",
      controlSize = "sm",
      onClick = function()
        sendCommand("mic_toggle")
      end,
    }),
  }

  if recState == "replaying" then
    table.insert(controls, ui.button({
      key = "banner_save_replay",
      text = tr("panel.save_replay_button"),
      glyph = "device-floppy",
      glyphSize = 13,
      fontSize = 11,
      variant = "secondary",
      controlSize = "sm",
      onClick = function()
        sendCommand("record_replay_save")
      end,
    }))
  end

  table.insert(controls, ui.button({
    key = "banner_stop",
    text = tr("panel.stop_button"),
    glyph = "player-stop",
    glyphSize = 13,
    fontSize = 11,
    variant = "destructive",
    controlSize = "sm",
    onClick = function()
      sendCommand("record_stop")
    end,
  }))

  return ui.column({
    key = "recording_banner",
    fill = accent .. "/0.12",
    border = accent .. "/0.45",
    borderWidth = 1,
    radius = 10,
    padding = 10,
    gap = 8,
  }, {
    ui.row({ align = "center", justify = "space_between", gap = 8 }, {
      ui.row({ align = "center", gap = 8 }, {
        ui.box({ width = 8, height = 8, radius = 4, fill = accent }),
        ui.label({ text = statusTitle, fontSize = 12, fontWeight = "bold", color = "on_surface" }),
      }),
      ui.label({ text = elapsedStr, fontSize = 13, fontWeight = "bold", color = accent }),
    }),
    ui.row({ gap = 6, align = "center" }, controls),
  })
end

local function buildHistoryCard(item)
  local labelText, accentColor, kindGlyph = kindMeta(item.kind)
  local itemId = tostring(item.id)
  local hasFile = type(item.path) == "string" and item.path ~= "" and noctalia.fileExists and noctalia.fileExists(item.path)

  local topLeft = {
    ui.row({
      fill = accentColor .. "/0.16",
      radius = 5,
      paddingH = 6,
      paddingV = 1,
      gap = 4,
      align = "center",
    }, {
      ui.glyph({ name = kindGlyph, size = 11, color = accentColor }),
      ui.label({ text = labelText, fontSize = 10, fontWeight = "semibold", color = accentColor }),
    }),
  }

  if item.kind == "screenshot" and not item.saved then
    table.insert(topLeft, ui.row({
      fill = "outline/0.16",
      radius = 5,
      paddingH = 5,
      paddingV = 1,
      align = "center",
    }, {
      ui.label({ text = tr("panel.unsaved_badge"), fontSize = 10, color = "on_surface_variant" }),
    }))
  end

  table.insert(topLeft, ui.label({
    text = tostring(item.timeDisplay or ""),
    fontSize = 10,
    color = "on_surface_variant",
  }))

  local actionButtons = {
    ui.button({
      key = "copy_" .. itemId,
      glyph = "copy",
      glyphSize = 13,
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.btn_copy"),
      onClick = function()
        sendCommand("copy_item", { id = itemId })
      end,
    }),
  }

  if item.kind == "screenshot" then
    if not item.saved and hasFile then
      table.insert(actionButtons, ui.button({
        key = "save_" .. itemId,
        glyph = "device-floppy",
        glyphSize = 13,
        variant = "primary",
        controlSize = "sm",
        tooltip = tr("panel.btn_save"),
        onClick = function()
          sendCommand("save_item", { id = itemId })
        end,
      }))
    end
    if hasFile then
      table.insert(actionButtons, ui.button({
        key = "annotate_" .. itemId,
        glyph = "pencil",
        glyphSize = 13,
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.btn_annotate"),
        onClick = function()
          sendCommand("annotate_item", { id = itemId })
        end,
      }))
    end
  end

  if (item.kind == "screenshot" or item.kind == "recording" or item.kind == "replay") and hasFile then
    table.insert(actionButtons, ui.button({
      key = "open_" .. itemId,
      glyph = "external-link",
      glyphSize = 13,
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.btn_open"),
      onClick = function()
        sendCommand("open_item", { id = itemId })
      end,
    }))
    table.insert(actionButtons, ui.button({
      key = "reveal_" .. itemId,
      glyph = "folder",
      glyphSize = 13,
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.btn_folder"),
      onClick = function()
        sendCommand("reveal_item", { id = itemId })
      end,
    }))
    if item.saved then
      table.insert(actionButtons, ui.button({
        key = "del_" .. itemId,
        glyph = "trash",
        glyphSize = 13,
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.btn_delete"),
        onClick = function()
          sendCommand("delete_item", { id = itemId })
        end,
      }))
    end
  elseif item.kind == "ocr" then
    table.insert(actionButtons, ui.button({
      key = "edit_" .. itemId,
      glyph = "edit",
      glyphSize = 13,
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.btn_editor"),
      onClick = function()
        sendCommand("open_editor_item", { id = itemId })
      end,
    }))
    if #(tostring(item.text or "")) > 80 or tostring(item.text or ""):find("\n", 1, true) ~= nil then
      local isExpanded = expandedIds[itemId] == true
      table.insert(actionButtons, ui.button({
        key = "exp_" .. itemId,
        glyph = isExpanded and "chevron-up" or "chevron-down",
        glyphSize = 13,
        variant = "ghost",
        controlSize = "sm",
        tooltip = isExpanded and tr("panel.btn_collapse") or tr("panel.btn_expand"),
        onClick = function()
          expandedIds[itemId] = not isExpanded
          renderNow()
        end,
      }))
    end
  elseif item.kind == "qr" and item.isUrl then
    table.insert(actionButtons, ui.button({
      key = "url_" .. itemId,
      glyph = "world",
      glyphSize = 13,
      variant = "primary",
      controlSize = "sm",
      tooltip = tr("panel.btn_url"),
      onClick = function()
        sendCommand("open_url_item", { id = itemId })
      end,
    }))
  end

  table.insert(actionButtons, ui.button({
    key = "rm_" .. itemId,
    glyph = "x",
    glyphSize = 12,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tr("panel.btn_remove"),
    onClick = function()
      sendCommand("remove_history_item", { id = itemId })
    end,
  }))

  local headerRow = ui.row({ align = "center", justify = "space_between", gap = 4 }, {
    ui.row({ align = "center", gap = 5 }, topLeft),
    ui.row({ align = "center", gap = 2 }, actionButtons),
  })

  local bodyNode
  if item.kind == "screenshot" and hasFile then
    bodyNode = ui.row({ gap = 8, align = "center" }, {
      ui.image({
        key = "thumb_" .. itemId,
        path = item.path,
        width = 48,
        height = 30,
        radius = 5,
        fit = "cover",
        border = "outline/0.25",
        borderWidth = 1,
      }),
      ui.label({
        text = tostring(item.title or "Screenshot"),
        flexGrow = 1,
        fontSize = 12,
        fontWeight = "medium",
        color = "on_surface",
        maxLines = 1,
      }),
    })
  elseif item.kind == "ocr" or item.kind == "qr" then
    local fullText = tostring(item.text or item.title or "")
    local isExpanded = expandedIds[itemId] == true
    local shownText = isExpanded and fullText or tostring(item.preview or state.truncatePreview(fullText, 2, 120))
    bodyNode = ui.label({
      text = shownText,
      fontSize = 11,
      color = "on_surface",
      maxLines = isExpanded and 8 or 2,
    })
  else
    bodyNode = ui.label({
      text = tostring(item.title or item.path or labelText),
      fontSize = 12,
      fontWeight = "medium",
      color = "on_surface",
      maxLines = 1,
    })
  end

  return ui.column({
    key = "card_" .. itemId,
    fill = "surface_container",
    border = "outline/0.22",
    borderWidth = 1,
    radius = 8,
    padding = 8,
    gap = 5,
  }, {
    headerRow,
    bodyNode,
  })
end

renderNow = function()
  if not panel then
    return
  end

  local s = type(currentState) == "table" and currentState or {}
  local historyList = type(s.history) == "table" and s.history or {}

  local children = {
    ui.row({ align = "center", justify = "space_between", gap = 8 }, {
      ui.row({ align = "center", gap = 8 }, {
        ui.row({
          width = 28,
          height = 28,
          radius = 8,
          fill = "primary/0.16",
          align = "center",
          justify = "center",
        }, {
          ui.glyph({ name = "camera", size = 16, color = "primary" }),
        }),
        ui.label({
          text = tr("panel.title"),
          fontSize = 15,
          fontWeight = "bold",
          color = "on_surface",
        }),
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
  }

  local recBanner = buildRecordingBanner(s)
  if recBanner then
    table.insert(children, recBanner)
  end

  table.insert(children, ui.column({ gap = 6 }, {
    ui.label({
      text = tr("panel.actions_heading"),
      fontSize = 11,
      fontWeight = "semibold",
      color = "on_surface_variant",
    }),
    ui.row({ gap = 6 }, {
      buildQuickButton("act_fs", tr("panel.action_fullscreen"), "maximize", "screenshot_fullscreen"),
      buildQuickButton("act_area", tr("panel.action_area"), "crop", "screenshot_area"),
      buildQuickButton("act_win", tr("panel.action_window"), "app-window", "screenshot_active"),
      buildQuickButton("act_ocr", tr("panel.action_ocr"), "scan", "ocr_scan"),
    }),
    ui.row({ gap = 6 }, {
      buildQuickButton("act_qr", tr("panel.action_qr"), "qrcode", "qr_scan"),
      buildQuickButton("act_rec_fs", tr("panel.action_rec_screen"), "video", "record_fullscreen"),
      buildQuickButton("act_rec_area", tr("panel.action_rec_area"), "frame", "record_area"),
      buildQuickButton("act_replay", tr("panel.action_replay"), "repeat", "record_replay_toggle"),
    }),
  }))

  table.insert(children, ui.separator({ spacing = 2 }))

  local histHeaderRight = {}
  if #historyList > 0 then
    table.insert(histHeaderRight, ui.button({
      key = "btn_clear_history",
      text = tr("panel.clear_history"),
      glyph = "trash",
      glyphSize = 12,
      fontSize = 11,
      variant = "ghost",
      controlSize = "sm",
      onClick = function()
        sendCommand("clear_history")
      end,
    }))
  end

  table.insert(children, ui.row({ align = "center", justify = "space_between", gap = 8 }, {
    ui.label({
      text = tr("panel.history_heading"),
      fontSize = 11,
      fontWeight = "semibold",
      color = "on_surface_variant",
    }),
    ui.row({ align = "center", gap = 4 }, histHeaderRight),
  }))

  local filters = {
    { id = "all", label = tr("panel.filter_all") },
    { id = "screenshot", label = tr("panel.filter_screenshot") },
    { id = "ocr", label = tr("panel.filter_ocr") },
    { id = "qr", label = tr("panel.filter_qr") },
    { id = "recording", label = tr("panel.filter_recording") },
  }
  local filterRowChildren = {}
  for _, f in ipairs(filters) do
    table.insert(filterRowChildren, ui.button({
      key = "flt_" .. f.id,
      text = f.label,
      fontSize = 11,
      variant = (activeFilter == f.id) and "primary" or "ghost",
      selected = activeFilter == f.id,
      controlSize = "sm",
      flexGrow = 1,
      onClick = function()
        activeFilter = f.id
        renderNow()
      end,
    }))
  end
  table.insert(children, ui.row({ gap = 4 }, filterRowChildren))

  local cards = {}
  for _, item in ipairs(historyList) do
    if filterMatches(item, activeFilter) then
      table.insert(cards, buildHistoryCard(item))
    end
  end

  if #cards == 0 then
    local emptyTitle = #historyList == 0 and tr("panel.empty_title") or tr("panel.empty_filter_title")
    local emptyBody = #historyList == 0 and tr("panel.empty_body") or tr("panel.empty_filter_body")
    table.insert(children, ui.column({
      key = "empty_box",
      flexGrow = 1,
      align = "center",
      justify = "center",
      padding = 24,
      gap = 6,
    }, {
      ui.glyph({ name = "camera", size = 28, color = "on_surface_variant" }),
      ui.label({ text = emptyTitle, fontSize = 13, fontWeight = "semibold", color = "on_surface" }),
      ui.label({ text = emptyBody, fontSize = 11, color = "on_surface_variant", textAlign = "center" }),
    }))
  else
    table.insert(children, ui.scroll({
      key = "history_scroll",
      flexGrow = 1,
      gap = 6,
    }, cards))
  end

  panel.render(ui.column({
    key = "panel_root",
    padding = 12,
    gap = 8,
    flexGrow = 1,
  }, children))
end

function onOpen(_)
  isOpen = true
  renderNow()
end

function onClose()
  isOpen = false
end

noctalia.state.watch(STATE_KEY, function(val)
  currentState = val
  if isOpen then
    renderNow()
  end
end)

currentState = noctalia.state.get(STATE_KEY)
renderNow()
