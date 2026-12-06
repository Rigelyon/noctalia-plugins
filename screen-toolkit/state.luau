--!nonstrict
-- state.luau — Pure config normalization, geometry math, pill placement, and history helpers.

local state = {}

state.DEFAULTS = {
  region_backend = "quickshell",
  quickshell_selector_path = "",
  screenshot_freeze = true,
  screenshot_dir = "~/Pictures/Screenshots",
  screenshot_filename_pattern = "Screenshot_%Y-%m-%d_%H-%M-%S",
  screenshot_auto_save = true,
  screenshot_area_auto_save = false,
  screenshot_editor = "satty",
  ocr_languages = "eng+ind",
  ocr_preprocess = true,
  ocr_auto_copy = true,
  ocr_open_result = "none",
  ocr_editor_command = "kitty -e micro",
  qr_auto_copy = true,
  qr_open_url = "notify",
  record_dir = "~/Videos/Recordings",
  record_filename_pattern = "Recording_%Y-%m-%d_%H-%M-%S",
  record_fps = 60,
  record_video_codec = "auto",
  record_quality = "very_high",
  record_container = "mp4",
  record_audio_source = "both",
  record_audio_codec = "aac",
  record_mute_mic_on_start = true,
  record_show_cursor = true,
  record_copy_to_clipboard = true,
  record_replay_duration = 60,
  record_overlay_enabled = true,
  record_pill_position = "bottom_right",
  hide_widget_when_idle = false,
  toast_style = "custom",
  toast_position = "auto",
  toast_duration_seconds = 3,
  toast_enable_screenshot = true,
  toast_enable_ocr = true,
  toast_enable_qr = true,
  toast_enable_recording = true,
  toast_enable_replay = true,
  history_limit = 20,
}

local VALID_TOAST_STYLES = { custom = true, system = true, both = true }
local VALID_TOAST_POSITIONS = { auto = true, top_right = true, top_center = true, bottom_right = true, bottom_left = true }

local VALID_REGION_BACKENDS = { quickshell = true, slurp = true }
local VALID_OCR_OPEN = { none = true, panel = true, editor = true }
local VALID_QR_OPEN = { notify = true, auto = true, panel = true }
local VALID_VIDEO_CODECS = { auto = true, h264 = true, hevc = true, av1 = true, vp8 = true, vp9 = true }
local VALID_QUALITIES = { medium = true, high = true, very_high = true, ultra = true }
local VALID_CONTAINERS = { mp4 = true, mkv = true }
local VALID_AUDIO_SOURCES = { both = true, default_output = true, default_input = true, none = true }
local VALID_AUDIO_CODECS = { aac = true, opus = true, flac = true }
local VALID_PILL_POSITIONS = { bottom_right = true, bottom_left = true, top_left = true, top_right = true, top_center = true }

local PILL_EST_WIDTH = 280
local PILL_EST_HEIGHT = 48
-- 18px clears the 2px recording border plus up to 16px GPU macroblock alignment padding.
local PILL_GAP = 18
local PILL_EDGE_PAD = 8
local CORNER_MARGIN = 14

local function trimString(value)
  if value == nil then
    return ""
  end
  return (tostring(value):gsub("^%s*(.-)%s*$", "%1"))
end

local function clampInt(value, fallback, minVal, maxVal)
  local n = tonumber(value)
  if n == nil then
    return fallback
  end
  n = math.floor(n + 0.5)
  if n < minVal then
    return minVal
  elseif n > maxVal then
    return maxVal
  end
  return n
end

local function pickEnum(value, validSet, fallback)
  local s = trimString(value)
  if s ~= "" and validSet[s] then
    return s
  end
  return fallback
end

local function pickNonEmptyString(value, fallback)
  local s = trimString(value)
  if s ~= "" then
    return s
  end
  return fallback
end

local function pickBool(value, fallback)
  if value == nil then
    return fallback
  end
  return value == true
end

function state.clamp(val, minVal, maxVal)
  if val < minVal then
    return minVal
  elseif val > maxVal then
    return maxVal
  end
  return val
end

function state.normalizeConfig(raw)
  local src = type(raw) == "table" and raw or {}
  local d = state.DEFAULTS
  return {
    region_backend = pickEnum(src.region_backend, VALID_REGION_BACKENDS, d.region_backend),
    quickshell_selector_path = pickNonEmptyString(src.quickshell_selector_path, d.quickshell_selector_path),
    screenshot_freeze = pickBool(src.screenshot_freeze, d.screenshot_freeze),
    screenshot_dir = pickNonEmptyString(src.screenshot_dir, d.screenshot_dir),
    screenshot_filename_pattern = pickNonEmptyString(src.screenshot_filename_pattern, d.screenshot_filename_pattern),
    screenshot_auto_save = pickBool(src.screenshot_auto_save, d.screenshot_auto_save),
    screenshot_area_auto_save = pickBool(src.screenshot_area_auto_save, d.screenshot_area_auto_save),
    screenshot_editor = pickNonEmptyString(src.screenshot_editor, d.screenshot_editor),
    ocr_languages = pickNonEmptyString(src.ocr_languages, d.ocr_languages),
    ocr_preprocess = pickBool(src.ocr_preprocess, d.ocr_preprocess),
    ocr_auto_copy = pickBool(src.ocr_auto_copy, d.ocr_auto_copy),
    ocr_open_result = pickEnum(src.ocr_open_result, VALID_OCR_OPEN, d.ocr_open_result),
    ocr_editor_command = pickNonEmptyString(src.ocr_editor_command, d.ocr_editor_command),
    qr_auto_copy = pickBool(src.qr_auto_copy, d.qr_auto_copy),
    qr_open_url = pickEnum(src.qr_open_url, VALID_QR_OPEN, d.qr_open_url),
    record_dir = pickNonEmptyString(src.record_dir, d.record_dir),
    record_filename_pattern = pickNonEmptyString(src.record_filename_pattern, d.record_filename_pattern),
    record_fps = clampInt(src.record_fps, d.record_fps, 1, 240),
    record_video_codec = pickEnum(src.record_video_codec, VALID_VIDEO_CODECS, d.record_video_codec),
    record_quality = pickEnum(src.record_quality, VALID_QUALITIES, d.record_quality),
    record_container = pickEnum(src.record_container, VALID_CONTAINERS, d.record_container),
    record_audio_source = pickEnum(src.record_audio_source, VALID_AUDIO_SOURCES, d.record_audio_source),
    record_audio_codec = pickEnum(src.record_audio_codec, VALID_AUDIO_CODECS, d.record_audio_codec),
    record_mute_mic_on_start = pickBool(src.record_mute_mic_on_start, d.record_mute_mic_on_start),
    record_show_cursor = pickBool(src.record_show_cursor, d.record_show_cursor),
    record_copy_to_clipboard = pickBool(src.record_copy_to_clipboard, d.record_copy_to_clipboard),
    record_replay_duration = clampInt(src.record_replay_duration, d.record_replay_duration, 5, 3600),
    record_overlay_enabled = pickBool(src.record_overlay_enabled, d.record_overlay_enabled),
    record_pill_position = pickEnum(src.record_pill_position, VALID_PILL_POSITIONS, d.record_pill_position),
    hide_widget_when_idle = pickBool(src.hide_widget_when_idle, d.hide_widget_when_idle),
    toast_style = pickEnum(src.toast_style, VALID_TOAST_STYLES, d.toast_style),
    toast_position = pickEnum(src.toast_position, VALID_TOAST_POSITIONS, d.toast_position),
    toast_duration_seconds = clampInt(src.toast_duration_seconds, d.toast_duration_seconds, 0, 30),
    toast_enable_screenshot = pickBool(src.toast_enable_screenshot, d.toast_enable_screenshot),
    toast_enable_ocr = pickBool(src.toast_enable_ocr, d.toast_enable_ocr),
    toast_enable_qr = pickBool(src.toast_enable_qr, d.toast_enable_qr),
    toast_enable_recording = pickBool(src.toast_enable_recording, d.toast_enable_recording),
    toast_enable_replay = pickBool(src.toast_enable_replay, d.toast_enable_replay),
    history_limit = clampInt(src.history_limit, d.history_limit, 5, 100),
  }
end

function state.loadConfig(getConfigFn)
  local raw = {}
  if type(getConfigFn) == "function" then
    for k, _ in pairs(state.DEFAULTS) do
      raw[k] = getConfigFn(k)
    end
  end
  return state.normalizeConfig(raw)
end

-- Parse either grim/slurp ("x,y WxH") or GSR ("WxH+x+y") geometry strings.
function state.parseGeometry(str)
  if type(str) ~= "string" then
    return nil
  end
  local trimmed = trimString(str)
  if trimmed == "" then
    return nil
  end

  local xs, ys, ws, hs = trimmed:match("^(%-?%d+)%s*,%s*(%-?%d+)%s+(%d+)x(%d+)$")
  if xs ~= nil then
    local x, y, w, h = tonumber(xs), tonumber(ys), tonumber(ws), tonumber(hs)
    if w and h and w > 0 and h > 0 then
      return { x = x, y = y, w = w, h = h }
    end
    return nil
  end

  local w2, h2, x2, y2 = trimmed:match("^(%d+)x(%d+)%+(%-?%d+)%+(%-?%d+)$")
  if w2 ~= nil then
    local w, h, x, y = tonumber(w2), tonumber(h2), tonumber(x2), tonumber(y2)
    if w and h and w > 0 and h > 0 then
      return { x = x, y = y, w = w, h = h }
    end
    return nil
  end

  local w3, h3, sx, sy = trimmed:match("^(%d+)x(%d+)([%+%-]%d+)([%+%-]%d+)$")
  if w3 ~= nil then
    local w, h, x, y = tonumber(w3), tonumber(h3), tonumber(sx), tonumber(sy)
    if w and h and w > 0 and h > 0 then
      return { x = x, y = y, w = w, h = h }
    end
  end

  return nil
end

function state.formatGrimGeometry(rect)
  return string.format("%d,%d %dx%d", math.floor(rect.x + 0.5), math.floor(rect.y + 0.5), math.floor(rect.w + 0.5), math.floor(rect.h + 0.5))
end

function state.formatGsrRegion(rect)
  return string.format("%dx%d+%d+%d", math.floor(rect.w + 0.5), math.floor(rect.h + 0.5), math.floor(rect.x + 0.5), math.floor(rect.y + 0.5))
end

function state.offsetGeometry(rect, output)
  local ox = output and tonumber(output.x) or 0
  local oy = output and tonumber(output.y) or 0
  return {
    x = rect.x + ox,
    y = rect.y + oy,
    w = rect.w,
    h = rect.h,
  }
end

-- Convert output-local logical selection coordinates to physical pixel crop coordinates for grim freeze frames.
function state.scaleCropRect(rect, output)
  local scale = output and tonumber(output.scale) or 1
  if scale <= 0 then
    scale = 1
  end
  local x = math.max(0, math.floor(rect.x * scale + 0.5))
  local y = math.max(0, math.floor(rect.y * scale + 0.5))
  local w = math.max(1, math.floor(rect.w * scale + 0.5))
  local h = math.max(1, math.floor(rect.h * scale + 0.5))
  return { x = x, y = y, w = w, h = h }
end

-- Clamp width/height to 16px-aligned multiples (>= 16) so VAAPI/yuv420 macroblocks never pad chroma edges.
function state.ensureEvenRect(rect)
  if type(rect) ~= "table" then
    return nil
  end
  local rawW = math.floor(tonumber(rect.w) or 0)
  local rawH = math.floor(tonumber(rect.h) or 0)
  local w = rawW >= 16 and (rawW - (rawW % 16)) or 16
  local h = rawH >= 16 and (rawH - (rawH % 16)) or 16
  return {
    x = math.floor(tonumber(rect.x) or 0),
    y = math.floor(tonumber(rect.y) or 0),
    w = w,
    h = h,
  }
end

function state.isHttpUrl(text)
  if type(text) ~= "string" then
    return false
  end
  local trimmed = trimString(text)
  if trimmed == "" or trimmed:match("%s") ~= nil then
    return false
  end
  local lower = string.lower(trimmed)
  return lower:match("^https?://.+") ~= nil
end

function state.truncatePreview(text, maxLines, maxChars)
  local raw = trimString(text)
  if raw == "" then
    return ""
  end
  local lineCap = maxLines or 4
  local charCap = maxChars or 160

  local kept = {}
  local truncatedByLines = false
  for line in (raw .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    if #kept < lineCap then
      table.insert(kept, line)
    elseif line ~= "" then
      truncatedByLines = true
      break
    end
  end

  local joined = table.concat(kept, "\n")
  if #joined > charCap then
    return joined:sub(1, charCap) .. "..."
  end
  if truncatedByLines then
    return joined .. "\n..."
  end
  return joined
end

function state.formatDuration(seconds)
  local total = math.max(0, math.floor(tonumber(seconds) or 0))
  local hours = math.floor(total / 3600)
  local mins = math.floor((total % 3600) / 60)
  local secs = total % 60
  if hours > 0 then
    return string.format("%d:%02d:%02d", hours, mins, secs)
  end
  return string.format("%02d:%02d", mins, secs)
end

local function cornerPlacement(preferredCorner)
  local corner = pickEnum(preferredCorner, VALID_PILL_POSITIONS, "bottom_right")
  if corner == "bottom_left" then
    return { anchors = { "bottom", "left" }, margins = { bottom = CORNER_MARGIN, left = CORNER_MARGIN } }
  elseif corner == "top_left" then
    return { anchors = { "top", "left" }, margins = { top = CORNER_MARGIN + 42, left = CORNER_MARGIN } }
  elseif corner == "top_right" then
    return { anchors = { "top", "right" }, margins = { top = CORNER_MARGIN + 42, right = CORNER_MARGIN } }
  elseif corner == "top_center" then
    return { anchors = { "top" }, margins = { top = CORNER_MARGIN + 42 } }
  end
  return { anchors = { "bottom", "right" }, margins = { bottom = CORNER_MARGIN, right = CORNER_MARGIN } }
end

function state.computePillPlacement(mode, rect, output, preferredCorner, uiScale, forceCorner)
  if forceCorner or mode == "fullscreen" or type(rect) ~= "table" or type(output) ~= "table" then
    return cornerPlacement(preferredCorner)
  end

  local s = math.max(tonumber(uiScale) or 1, 0.01)
  local ox = tonumber(output.x) or 0
  local oy = tonumber(output.y) or 0
  local ow = math.floor(tonumber(output.width) or 0)
  local oh = math.floor(tonumber(output.height) or 0)
  if ow <= 0 or oh <= 0 then
    return cornerPlacement(preferredCorner)
  end

  -- Layer configure margins are in Wayland logical screen coordinates (not divided by ui_scale),
  -- while the rendered pill box size scales with accessibility.ui_scale.
  local pillW = math.ceil(PILL_EST_WIDTH * s)
  local pillH = math.ceil(PILL_EST_HEIGHT * s)

  local lx = math.floor(rect.x - ox)
  local ly = math.floor(rect.y - oy)
  local lw = math.ceil(rect.w)
  local lh = math.ceil(rect.h)

  local spaceBelow = oh - (ly + lh)
  local spaceAbove = ly
  local spaceRight = ow - (lx + lw)
  local spaceLeft = lx

  local maxLeft = math.max(PILL_EDGE_PAD, ow - pillW - PILL_EDGE_PAD)
  local maxTop = math.max(PILL_EDGE_PAD, oh - pillH - PILL_EDGE_PAD)

  if spaceBelow >= pillH + PILL_GAP + PILL_EDGE_PAD then
    local left = state.clamp(math.floor(lx + (lw - pillW) / 2), PILL_EDGE_PAD, maxLeft)
    return {
      anchors = { "top", "left" },
      margins = { top = ly + lh + PILL_GAP, left = left },
    }
  elseif spaceAbove >= pillH + PILL_GAP + PILL_EDGE_PAD then
    local left = state.clamp(math.floor(lx + (lw - pillW) / 2), PILL_EDGE_PAD, maxLeft)
    return {
      anchors = { "top", "left" },
      margins = { top = ly - pillH - PILL_GAP, left = left },
    }
  elseif spaceRight >= pillW + PILL_GAP + PILL_EDGE_PAD then
    local top = state.clamp(math.floor(ly + (lh - pillH) / 2), PILL_EDGE_PAD, maxTop)
    return {
      anchors = { "top", "left" },
      margins = { top = top, left = lx + lw + PILL_GAP },
    }
  elseif spaceLeft >= pillW + PILL_GAP + PILL_EDGE_PAD then
    local top = state.clamp(math.floor(ly + (lh - pillH) / 2), PILL_EDGE_PAD, maxTop)
    return {
      anchors = { "top", "left" },
      margins = { top = top, left = lx - pillW - PILL_GAP },
    }
  end

  return cornerPlacement(preferredCorner)
end

function state.pushHistoryItem(list, item, limit)
  local cap = clampInt(limit, 20, 5, 100)
  local nextList = { item }
  if type(list) == "table" then
    for _, existing in ipairs(list) do
      if #nextList >= cap then
        break
      end
      if type(existing) == "table" and existing.id ~= item.id then
        table.insert(nextList, existing)
      end
    end
  end
  return nextList
end

function state.removeHistoryItem(list, id)
  local nextList = {}
  if type(list) == "table" then
    for _, existing in ipairs(list) do
      if type(existing) == "table" and existing.id ~= id then
        table.insert(nextList, existing)
      end
    end
  end
  return nextList
end

function state.encodeFileUri(path)
  local encoded = tostring(path or ""):gsub("([^%w%-%_%.~/])", function(ch)
    return string.format("%%%02X", string.byte(ch))
  end)
  return "file://" .. encoded
end

return state
