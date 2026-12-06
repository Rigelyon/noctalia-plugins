--!nonstrict
-- recording_region.luau — Click-through [[layer]] dimming everything outside the recorded region.

local REGION_KEY = "screen_toolkit.region"
local DIM_COLOR = "#00000088"
local RING_COLOR = "error"
local BORDER_THICKNESS = 2
-- Push the ring 2 physical px outward so fractional ui_scale rounding never bleeds 1px into capture.
local SAFETY_OUTSET_PX = 2

local RTL_LANGS = " ar ckb dv fa he ps sd ug ur yi "
local RTL = false
for _, tag in ipairs({
  (noctalia.getSetting and noctalia.getSetting("shell.lang")) or "",
  (noctalia.getenv and noctalia.getenv("LC_ALL")) or "",
  (noctalia.getenv and noctalia.getenv("LC_MESSAGES")) or "",
  (noctalia.getenv and noctalia.getenv("LANG")) or "",
}) do
  if type(tag) == "string" and tag ~= "" then
    local sub = tag:lower():match("^([^%-%._]+)")
    RTL = sub ~= nil and RTL_LANGS:find(" " .. sub .. " ", 1, true) ~= nil
    break
  end
end

local function localRegion(geometry)
  if type(geometry) ~= "string" then
    return nil
  end

  local outputName = layer and layer.outputName and layer.outputName() or nil
  if not outputName then
    return nil
  end

  local ws, hs, xs, ys = geometry:match("^(%d+)x(%d+)%+(%-?%d+)%+(%-?%d+)$")
  local w, h, x, y = tonumber(ws), tonumber(hs), tonumber(xs), tonumber(ys)
  if not w or not h or not x or not y or w <= 0 or h <= 0 then
    return nil
  end

  local outputs = noctalia.outputs and noctalia.outputs() or {}
  for _, output in ipairs(outputs) do
    if output.name == outputName then
      local outW = tonumber(output.width) or 0
      local outH = tonumber(output.height) or 0
      local outX = tonumber(output.x) or 0
      local outY = tonumber(output.y) or 0
      local hx = math.max(x - outX - SAFETY_OUTSET_PX, 0)
      local hy = math.max(y - outY - SAFETY_OUTSET_PX, 0)
      local right = math.min(x + w - outX + SAFETY_OUTSET_PX, outW)
      local bottom = math.min(y + h - outY + SAFETY_OUTSET_PX, outH)
      local hw = right - hx
      local hh = bottom - hy
      if hw <= 0 or hh <= 0 then
        return nil
      end
      local rawScale = noctalia.getSetting and tonumber(noctalia.getSetting("accessibility.ui_scale")) or 1
      local s = math.max(rawScale or 1, 0.01)
      local x0 = math.floor(hx / s)
      local y0 = math.floor(hy / s)
      local x1 = math.ceil((hx + hw) / s)
      local y1 = math.ceil((hy + hh) / s)
      local uiOutW = math.ceil(outW / s)
      local uiOutH = math.ceil(outH / s)
      return x0, y0, x1 - x0, y1 - y0, uiOutW, uiOutH
    end
  end

  return nil
end

local function addBoxIfPositive(list, w, h, fill)
  if w > 0 and h > 0 then
    table.insert(list, ui.box({ width = w, height = h, fill = fill }))
  end
end

local function render()
  if not layer then
    return
  end

  local indicator = noctalia.state.get(REGION_KEY)
  local geometry = type(indicator) == "table" and indicator.geometry or nil
  local hx, hy, hw, hh, outputWidth, outputHeight = localRegion(geometry)
  if hx == nil then
    layer.render(ui.column({}))
    return
  end

  if RTL then
    hx = outputWidth - hx - hw
  end

  local top = math.min(BORDER_THICKNESS, hy)
  local bottom = math.max(0, math.min(BORDER_THICKNESS, outputHeight - hy - hh))
  local left = math.min(BORDER_THICKNESS, hx)
  local right = math.max(0, math.min(BORDER_THICKNESS, outputWidth - hx - hw))

  local leftBandW = math.max(0, hx - left)
  local rightBandW = math.max(0, outputWidth - hx - hw - right)
  local topBandH = math.max(0, hy - top)
  local bottomBandH = math.max(0, outputHeight - hy - hh - bottom)
  local ringTotalW = hw + left + right

  local function ringRow(rowHeight)
    local cells = {}
    addBoxIfPositive(cells, leftBandW, rowHeight, DIM_COLOR)
    addBoxIfPositive(cells, ringTotalW, rowHeight, RING_COLOR)
    addBoxIfPositive(cells, rightBandW, rowHeight, DIM_COLOR)
    return ui.row({ width = outputWidth, height = rowHeight }, cells)
  end

  local midCells = {}
  addBoxIfPositive(midCells, leftBandW, hh, DIM_COLOR)
  addBoxIfPositive(midCells, left, hh, RING_COLOR)
  addBoxIfPositive(midCells, hw, hh, "#00000000")
  addBoxIfPositive(midCells, right, hh, RING_COLOR)
  addBoxIfPositive(midCells, rightBandW, hh, DIM_COLOR)

  local rows = {}
  if topBandH > 0 then
    table.insert(rows, ui.box({ width = outputWidth, height = topBandH, fill = DIM_COLOR }))
  end
  if top > 0 then
    table.insert(rows, ringRow(top))
  end
  table.insert(rows, ui.row({ width = outputWidth, height = hh }, midCells))
  if bottom > 0 then
    table.insert(rows, ringRow(bottom))
  end
  if bottomBandH > 0 then
    table.insert(rows, ui.box({ width = outputWidth, height = bottomBandH, fill = DIM_COLOR }))
  end

  layer.render(ui.column({ width = outputWidth, height = outputHeight }, rows))
end

noctalia.state.watch(REGION_KEY, render)
render()
