--!nonstrict
-- commands.luau — Pure shell command builders for Screen Toolkit subprocesses.

local commands = {}

local GSR_PROC_PATTERN = "^([^ ]*/)?(gpu-screen-recorder|com[.]dec05eba[.]gpu_screen_recorder)"

function commands.shellQuote(value)
  return "'" .. tostring(value or ""):gsub("'", "'\"'\"'") .. "'"
end

local function trim(value)
  if value == nil then
    return ""
  end
  return (tostring(value):gsub("^%s*(.-)%s*$", "%1"))
end

local function splitCommandFirstToken(cmd)
  local s = trim(cmd)
  local first = s:match("^([^%s]+)")
  return first or ""
end

local function basename(path)
  return tostring(path or ""):match("([^/]+)$") or ""
end

function commands.buildRegionPickerCommand(opts)
  local o = type(opts) == "table" and opts or {}
  local backend = o.backend or "quickshell"
  local selectorPath = trim(o.selectorPath)
  local useQuickshell = backend == "quickshell" and o.selectorExists ~= false and selectorPath ~= ""

  if useQuickshell then
    local outFile = trim(o.outFile)
    local logFile = trim(o.logFile)
    if logFile == "" then
      logFile = "/dev/null"
    end

    local envParts = {}
    if outFile ~= "" then
      table.insert(envParts, "REGION_OUT_FILE=" .. commands.shellQuote(outFile))
    end
    local modeLabel = trim(o.modeLabel)
    if modeLabel ~= "" then
      table.insert(envParts, "SELECTOR_MODE=" .. commands.shellQuote(modeLabel))
    end
    local freezeImage = trim(o.freezeImage)
    if freezeImage ~= "" then
      table.insert(envParts, "FREEZE_IMAGE=" .. commands.shellQuote(freezeImage))
    end

    local envPrefix = ""
    if #envParts > 0 then
      envPrefix = table.concat(envParts, " ") .. " "
    end

    local qOut = commands.shellQuote(outFile)
    local qSel = commands.shellQuote(selectorPath)
    local qLog = commands.shellQuote(logFile)

    local sleepSec = tonumber(o.sleepBeforeSec)
    local sleepPrefix = ""
    if sleepSec and sleepSec > 0 then
      sleepPrefix = string.format("sleep %.2f; ", sleepSec)
    end

    return table.concat({
      "rm -f " .. qOut,
      sleepPrefix .. envPrefix .. "quickshell --path " .. qSel .. " > " .. qLog .. " 2>&1",
      "rc=$?",
      'if [ "$rc" -eq 0 ] && [ -s ' .. qOut .. ' ]; then geom=$(cat ' .. qOut .. '); rm -f ' .. qOut .. '; [ -n "$geom" ] && printf \'%s\\n\' "$geom" && exit 0; fi',
      "rm -f " .. qOut,
      "exit 1",
    }, "\n")
  end

  local sleepSec = tonumber(o.sleepBeforeSec)
  if sleepSec and sleepSec > 0 then
    return string.format("sleep %.2f; slurp", sleepSec)
  end
  return "slurp"
end

function commands.buildFreezeCaptureCommand(freezePath, outputName, sleepBeforeSec)
  local parts = {}
  local sleepSec = tonumber(sleepBeforeSec)
  if sleepSec and sleepSec > 0 then
    table.insert(parts, string.format("sleep %.2f;", sleepSec))
  end
  local qFreeze = commands.shellQuote(freezePath)
  local out = trim(outputName)
  if out ~= "" then
    table.insert(parts, "grim -l 0 -o " .. commands.shellQuote(out) .. " " .. qFreeze)
  else
    table.insert(parts, "grim -l 0 " .. qFreeze)
  end
  return table.concat(parts, " ")
end

function commands.buildCropFreezeCommand(freezePath, outPath, cropRect)
  local qFreeze = commands.shellQuote(freezePath)
  local qOut = commands.shellQuote(outPath)
  local x = math.floor(tonumber(cropRect.x) or 0)
  local y = math.floor(tonumber(cropRect.y) or 0)
  local w = math.max(1, math.floor(tonumber(cropRect.w) or 1))
  local h = math.max(1, math.floor(tonumber(cropRect.h) or 1))
  local magickGeom = string.format("%dx%d+%d+%d", w, h, x, y)

  local pyCrop = "import sys; from PIL import Image; im = Image.open(sys.argv[1]); x, y, w, h = map(int, sys.argv[3:7]); im.crop((x, y, x + w, y + h)).save(sys.argv[2], compress_level=1)"

  return table.concat({
    "rc=1",
    "if command -v python3 >/dev/null 2>&1; then",
    string.format(
      "  python3 -c %s %s %s %d %d %d %d 2>/dev/null && rc=0",
      commands.shellQuote(pyCrop),
      qFreeze,
      qOut,
      x,
      y,
      w,
      h
    ),
    "fi",
    'if [ "$rc" -ne 0 ] && command -v magick >/dev/null 2>&1; then',
    "  magick " .. qFreeze .. " -crop " .. commands.shellQuote(magickGeom) .. " +repage " .. qOut .. " 2>/dev/null && rc=0",
    'elif [ "$rc" -ne 0 ] && command -v convert >/dev/null 2>&1; then',
    "  convert " .. qFreeze .. " -crop " .. commands.shellQuote(magickGeom) .. " +repage " .. qOut .. " 2>/dev/null && rc=0",
    "fi",
    "rm -f " .. qFreeze,
    'exit "$rc"',
  }, "\n")
end

function commands.buildGrimCaptureCommand(outPath, opts)
  local o = type(opts) == "table" and opts or {}
  local parts = {}
  local sleepSec = tonumber(o.sleepBeforeSec)
  if sleepSec and sleepSec > 0 then
    table.insert(parts, string.format("sleep %.2f;", sleepSec))
  end

  local grimParts = { "grim" }
  if o.compressionLevel ~= nil then
    table.insert(grimParts, "-l")
    table.insert(grimParts, tostring(math.floor(tonumber(o.compressionLevel) or 1)))
  end

  local geom = trim(o.geometry)
  local outputName = trim(o.outputName)
  if geom ~= "" then
    table.insert(grimParts, "-g")
    table.insert(grimParts, commands.shellQuote(geom))
  elseif outputName ~= "" then
    table.insert(grimParts, "-o")
    table.insert(grimParts, commands.shellQuote(outputName))
  end

  table.insert(grimParts, commands.shellQuote(outPath))
  table.insert(parts, table.concat(grimParts, " "))
  return table.concat(parts, " ")
end

function commands.buildClipboardImageCommand(imagePath)
  return "wl-copy --type image/png < " .. commands.shellQuote(imagePath)
end

function commands.buildAnnotatorCommand(editorCmd, inputPath, outputPath)
  local cmd = trim(editorCmd)
  if cmd == "" then
    cmd = "satty"
  end
  local exe = basename(splitCommandFirstToken(cmd))
  if exe == "satty" then
    return cmd .. " -f " .. commands.shellQuote(inputPath) .. " --output-filename " .. commands.shellQuote(outputPath)
  end
  return cmd .. " " .. commands.shellQuote(inputPath)
end

function commands.buildOpenTextEditorCommand(editorCmd, textPath)
  local cmd = trim(editorCmd)
  if cmd == "" then
    cmd = "kitty -e micro"
  end
  return cmd .. " " .. commands.shellQuote(textPath)
end

function commands.buildOcrPipelineCommand(opts)
  local o = type(opts) == "table" and opts or {}
  local qIn = commands.shellQuote(o.imagePath)
  local qProc = commands.shellQuote(o.processedPath)
  local langs = trim(o.languages)
  local preprocess = o.preprocess ~= false

  local lines = {
    "cleanup() { rm -f " .. qIn .. " " .. qProc .. "; }",
    "trap cleanup EXIT",
  }

  local tessSrc = qIn
  if preprocess then
    table.insert(lines, "if command -v magick >/dev/null 2>&1; then")
    table.insert(lines, "  magick " .. qIn .. " -colorspace gray -normalize -sharpen 0x1 " .. qProc .. " || exit 2")
    table.insert(lines, "elif command -v convert >/dev/null 2>&1; then")
    table.insert(lines, "  convert " .. qIn .. " -colorspace gray -normalize -sharpen 0x1 " .. qProc .. " || exit 2")
    table.insert(lines, "else")
    table.insert(lines, "  exit 127")
    table.insert(lines, "fi")
    tessSrc = qProc
  end

  if langs ~= "" then
    local qLangs = commands.shellQuote(langs)
    table.insert(
      lines,
      "tesseract " .. tessSrc .. " stdout -l " .. qLangs .. " 2>/dev/null || tesseract " .. tessSrc .. " stdout 2>/dev/null"
    )
  else
    table.insert(lines, "tesseract " .. tessSrc .. " stdout 2>/dev/null")
  end

  return table.concat(lines, "\n")
end

function commands.buildQrScanCommand(imagePath)
  local qIn = commands.shellQuote(imagePath)
  return table.concat({
    "zbarimg -q --raw " .. qIn .. " 2>/dev/null",
    "rc=$?",
    "rm -f " .. qIn,
    'exit "$rc"',
  }, "\n")
end

function commands.buildAudioFlags(audioSource, audioCodec)
  if audioSource == "none" then
    return ""
  end
  local codec = trim(audioCodec)
  if codec == "" then
    codec = "aac"
  end

  local target = "default_output|default_input"
  if audioSource == "default_output" then
    target = "default_output"
  elseif audioSource == "default_input" then
    target = "default_input"
  end

  return "-a " .. commands.shellQuote(target) .. " -ac " .. commands.shellQuote(codec)
end

function commands.buildGsrCommand(opts)
  local o = type(opts) == "table" and opts or {}
  local isReplay = o.isReplay == true
  local kind = isReplay and "replay" or "recording"
  local target = trim(o.captureTarget)
  if target == "" then
    target = "screen"
  end

  local regionGeom = trim(o.regionGeometry)
  local effectiveTarget = target
  if target == "region" and regionGeom ~= "" then
    effectiveTarget = regionGeom
  end

  local flags = {
    "-w",
    commands.shellQuote(effectiveTarget),
  }

  local fps = math.max(1, math.floor(tonumber(o.fps) or 60))
  local quality = trim(o.quality) ~= "" and trim(o.quality) or "very_high"
  local container = trim(o.container) ~= "" and trim(o.container) or "mp4"
  local codec = trim(o.videoCodec)
  local cursorVal = o.showCursor == false and "no" or "yes"

  table.insert(flags, "-f")
  table.insert(flags, tostring(fps))
  table.insert(flags, "-q")
  table.insert(flags, commands.shellQuote(quality))
  table.insert(flags, "-c")
  table.insert(flags, commands.shellQuote(container))

  if codec ~= "" and codec ~= "auto" then
    table.insert(flags, "-k")
    table.insert(flags, commands.shellQuote(codec))
  end

  local audioFlags = commands.buildAudioFlags(o.audioSource or "both", o.audioCodec or "aac")
  if audioFlags ~= "" then
    table.insert(flags, audioFlags)
  end

  table.insert(flags, "-cursor")
  table.insert(flags, cursorVal)
  table.insert(flags, "-v")
  table.insert(flags, "no")

  if isReplay then
    local duration = math.max(5, math.floor(tonumber(o.replayDuration) or 60))
    table.insert(flags, "-r")
    table.insert(flags, tostring(duration))
    table.insert(flags, "-o")
    table.insert(flags, commands.shellQuote(o.saveDir))
  else
    table.insert(flags, "-o")
    table.insert(flags, commands.shellQuote(o.outputPath))
  end

  local flagStr = table.concat(flags, " ")
  local qLog = commands.shellQuote(o.logFile or "/dev/null")

  return table.concat({
    "printf '=== screen-toolkit gsr " .. kind .. " %s ===\\n' \"$(date '+%Y-%m-%d %H:%M:%S')\" > " .. qLog,
    "if command -v gpu-screen-recorder >/dev/null 2>&1; then",
    "  exec gpu-screen-recorder " .. flagStr .. " >> " .. qLog .. " 2>&1",
    'elif command -v flatpak >/dev/null 2>&1 && flatpak list --app 2>/dev/null | grep -q "com.dec05eba.gpu_screen_recorder"; then',
    "  exec flatpak run --command=gpu-screen-recorder com.dec05eba.gpu_screen_recorder " .. flagStr .. " >> " .. qLog .. " 2>&1",
    "else",
    "  echo 'gpu-screen-recorder not found' >> " .. qLog,
    "  exit 127",
    "fi",
  }, "\n")
end

function commands.buildSignalGsrCommand(signal, replayOnly, forceKillDelaySec)
  local sig = trim(signal)
  if sig == "" then
    sig = "INT"
  end
  local pattern = GSR_PROC_PATTERN .. (replayOnly and " (.* )?-r " or "( |$)")
  local lines = {
    "pids=$(pgrep -f -- " .. commands.shellQuote(pattern) .. ") || exit 0",
    "kill -s " .. sig .. " $pids 2>/dev/null || true",
  }
  local delay = tonumber(forceKillDelaySec)
  if delay and delay > 0 then
    table.insert(lines, string.format("sleep %d", math.floor(delay)))
    table.insert(lines, "kill -s KILL $pids 2>/dev/null || true")
  end
  return table.concat(lines, "\n")
end

function commands.buildMicStatusCommand()
  return "wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null"
end

function commands.buildMicSetMuteCommand(muted)
  local flag = muted and "1" or "0"
  return "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ " .. flag .. " && wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null"
end

function commands.buildMicAutoMuteOnStartCommand()
  return table.concat({
    "vol=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null) || exit 1",
    'case "$vol" in',
    "  *'[MUTED]'*) printf 'WAS_MUTED\\n' ;;",
    "  *) wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1 && printf 'MUTED_NOW\\n' ;;",
    "esac",
  }, "\n")
end

function commands.buildMicToggleCommand()
  return "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle && wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null"
end

function commands.buildFindLatestReplayCommand(saveDir, container, sinceEpoch)
  local ext = trim(container) ~= "" and trim(container) or "mp4"
  local qDir = commands.shellQuote(saveDir)
  local ref = math.max(0, math.floor(tonumber(sinceEpoch) or 0) - 1)
  return string.format(
    "find %s -maxdepth 1 -type f -name '*.%s' -newermt '@%d' -printf '%%T@ %%p\\n' 2>/dev/null | sort -nr | head -n 1 | cut -d' ' -f2-",
    qDir,
    ext,
    ref
  )
end

return commands
