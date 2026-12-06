--!nonstrict
-- components.luau — Reusable flat-design UI builders for Zapstash panel.

local components = {}

function components.formatTime(timestampMs)
  local ms = tonumber(timestampMs) or 0
  if ms <= 0 then
    return ""
  end
  local sec = math.floor(ms / 1000)
  if noctalia and noctalia.formatTime then
    local nowSec = math.floor((noctalia.nowMs() or (sec * 1000)) / 1000)
    local today = noctalia.formatTime("%Y-%m-%d", nowSec)
    local msgDay = noctalia.formatTime("%Y-%m-%d", sec)
    if today == msgDay then
      return noctalia.formatTime("%H:%M", sec)
    end
    return noctalia.formatTime("%d %b %H:%M", sec)
  end
  return os.date("%H:%M", sec)
end

function components.initialChar(title)
  local s = tostring(title or "?")
  local ch = string.sub(s, 1, 1)
  if ch == "" then
    return "?"
  end
  return string.upper(ch)
end

function components.statusBadge(status, onRestart)
  if status == "error" then
    return ui.button({
      key = "listener_retry",
      text = "Retry",
      glyph = "alert-circle",
      variant = "destructive",
      controlSize = "sm",
      tooltip = "Listener stopped — click to restart",
      onClick = onRestart,
    })
  elseif status == "listening" then
    return ui.row({
      key = "listener_ok",
      paddingH = 8,
      paddingV = 4,
      radius = 10,
      fill = "surface_container_high",
      align = "center",
      gap = 5,
    }, {
      ui.box({ width = 7, height = 7, radius = 4, fill = "primary" }),
      ui.label({
        text = "Live",
        fontSize = 11,
        fontWeight = "medium",
        color = "on_surface_variant",
        maxLines = 1,
      }),
    })
  end

  return ui.row({
    key = "listener_starting",
    paddingH = 8,
    paddingV = 4,
    radius = 10,
    fill = "surface_container_high",
    align = "center",
    gap = 5,
  }, {
    ui.box({ width = 7, height = 7, radius = 4, fill = "on_surface_variant" }),
    ui.label({
      text = "Starting",
      fontSize = 11,
      fontWeight = "medium",
      color = "on_surface_variant",
      maxLines = 1,
    }),
  })
end

function components.threadRow(thread, onSelect)
  local unread = math.max(0, math.floor(tonumber(thread.unreadCount) or 0))
  local hasUnread = unread > 0
  local rowFill = "surface_container"
  local borderCol = "outline_variant"
  if hasUnread then
    rowFill = "surface_container_high"
    borderCol = "primary"
  end

  local avatarFill = "surface_container_high"
  local avatarTextCol = "on_surface"
  if hasUnread then
    avatarFill = "primary"
    avatarTextCol = "on_primary"
  end

  local bottomRightChildren = {}
  if hasUnread then
    table.insert(
      bottomRightChildren,
      ui.row({
        key = "unread_pill_" .. tostring(thread.id),
        paddingH = 7,
        paddingV = 2,
        radius = 9,
        fill = "primary",
        align = "center",
      }, {
        ui.label({
          text = tostring(unread) .. " new",
          fontSize = 11,
          fontWeight = "bold",
          color = "on_primary",
          maxLines = 1,
        }),
      })
    )
  end

  return ui.row({
    key = "thread_" .. tostring(thread.id),
    padding = 10,
    gap = 10,
    radius = 10,
    fill = rowFill,
    border = borderCol,
    borderWidth = 1,
    align = "center",
    onClick = onSelect,
  }, {
    ui.row({
      width = 36,
      height = 36,
      radius = 18,
      fill = avatarFill,
      align = "center",
      justify = "center",
    }, {
      ui.label({
        text = components.initialChar(thread.title),
        fontSize = 14,
        fontWeight = "bold",
        color = avatarTextCol,
        maxLines = 1,
      }),
    }),
    ui.column({ flexGrow = 1, gap = 3 }, {
      ui.row({ justify = "space_between", align = "center", gap = 8 }, {
        ui.label({
          text = tostring(thread.title or thread.id),
          fontSize = 13,
          fontWeight = "semibold",
          color = "on_surface",
          maxLines = 1,
          flexGrow = 1,
        }),
        ui.label({
          text = components.formatTime(thread.lastMessageAtMs),
          fontSize = 11,
          color = "on_surface_variant",
          maxLines = 1,
        }),
      }),
      ui.row({ justify = "space_between", align = "center", gap = 8 }, {
        ui.label({
          text = tostring(thread.lastPreview or ""),
          fontSize = 12,
          color = "on_surface_variant",
          maxLines = 1,
          flexGrow = 1,
        }),
        ui.row({ align = "center" }, bottomRightChildren),
      }),
    }),
  })
end

function components.messageCard(msg, isCopied, onCopy, onDelete)
  local bodyText = tostring(msg.body or "")
  if bodyText == "" then
    bodyText = tostring(msg.summary or "")
  end

  local copyGlyph = "copy"
  local copyText = "Copy"
  local copyVariant = "ghost"
  if isCopied then
    copyGlyph = "check"
    copyText = "Copied"
    copyVariant = "secondary"
  end

  return ui.column({
    key = "msg_" .. tostring(msg.id),
    padding = 10,
    gap = 6,
    radius = 10,
    fill = "surface_container",
    border = "outline_variant",
    borderWidth = 1,
  }, {
    ui.row({ justify = "space_between", align = "center", gap = 6 }, {
      ui.label({
        text = components.formatTime(msg.timestampMs),
        fontSize = 11,
        color = "on_surface_variant",
        maxLines = 1,
        flexGrow = 1,
      }),
      ui.row({ gap = 4, align = "center" }, {
        ui.button({
          key = "copy_" .. tostring(msg.id),
          text = copyText,
          glyph = copyGlyph,
          variant = copyVariant,
          controlSize = "sm",
          fontSize = 11,
          glyphSize = 13,
          tooltip = "Copy message text",
          onClick = onCopy,
        }),
        ui.button({
          key = "del_" .. tostring(msg.id),
          glyph = "trash",
          variant = "ghost",
          controlSize = "sm",
          glyphSize = 13,
          tooltip = "Delete message",
          onClick = onDelete,
        }),
      }),
    }),
    ui.label({
      text = bodyText,
      fontSize = 13,
      color = "on_surface",
    }),
  })
end

function components.emptyState(glyphName, title, subtitle)
  return ui.column({
    flexGrow = 1,
    padding = 24,
    gap = 8,
    align = "center",
    justify = "center",
  }, {
    ui.glyph({
      name = glyphName,
      size = 34,
      color = "on_surface_variant",
    }),
    ui.label({
      text = title,
      fontSize = 14,
      fontWeight = "semibold",
      color = "on_surface",
      textAlign = "center",
    }),
    ui.label({
      text = subtitle,
      fontSize = 12,
      color = "on_surface_variant",
      textAlign = "center",
    }),
  })
end

return components
