import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
COMMANDS_LUAU = os.path.join(REPO_ROOT, "screen-toolkit", "commands.luau")


def run_commands_luajit(lua_body: str):
    harness = f"""
local commands = dofile({json.dumps(COMMANDS_LUAU)})
{lua_body}
"""
    proc = subprocess.run(
        ["/usr/bin/luajit", "-e", harness],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(f"luajit failed ({proc.returncode}):\n{proc.stdout}\n{proc.stderr}")
    return proc.stdout.strip()


class TestScreenToolkitCommands(unittest.TestCase):
    def test_region_picker_quickshell_and_slurp_fallback(self):
        out = run_commands_luajit(
            """
local qsCmd = commands.buildRegionPickerCommand({
    backend = "quickshell",
    selectorPath = "/home/u/.config/quickshell/region-selector.qml",
    selectorExists = true,
    outFile = "/tmp/st_region_1.txt",
    modeLabel = "Screenshot",
    freezeImage = "/tmp/st_freeze_1.png",
    logFile = "/tmp/picker.log",
})
assert(qsCmd:find("REGION_OUT_FILE='/tmp/st_region_1.txt'", 1, true) ~= nil)
assert(qsCmd:find("SELECTOR_MODE='Screenshot'", 1, true) ~= nil)
assert(qsCmd:find("FREEZE_IMAGE='/tmp/st_freeze_1.png'", 1, true) ~= nil)
assert(qsCmd:find("quickshell --path '/home/u/.config/quickshell/region-selector.qml'", 1, true) ~= nil)
assert(qsCmd:find("/tmp/recording_region.txt", 1, true) == nil)

local slurpFallback = commands.buildRegionPickerCommand({
    backend = "quickshell",
    selectorPath = "/missing.qml",
    selectorExists = false,
})
assert(slurpFallback == "slurp")

local slurpExplicit = commands.buildRegionPickerCommand({ backend = "slurp" })
assert(slurpExplicit == "slurp")
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_screenshot_ocr_qr_and_annotator_builders(self):
        out = run_commands_luajit(
            """
local fc = commands.buildFreezeCaptureCommand("/tmp/f.png", "eDP-1")
assert(fc == "grim -l 0 -o 'eDP-1' '/tmp/f.png'")

local crop = commands.buildCropFreezeCommand("/tmp/f.png", "/tmp/out.png", { x = 10, y = 20, w = 300, h = 200 })
assert(crop:find("PIL", 1, true) ~= nil)
assert(crop:find("300x200+10+20", 1, true) ~= nil)
assert(crop:find("rm -f '/tmp/f.png'", 1, true) ~= nil)

local grimArea = commands.buildGrimCaptureCommand("/tmp/shot.png", { geometry = "10,20 300x200", compressionLevel = 1, sleepBeforeSec = 0.08 })
assert(grimArea:find("sleep 0.08; grim -l 1 -g '10,20 300x200' '/tmp/shot.png'", 1, true) ~= nil)

local clip = commands.buildClipboardImageCommand("/tmp/shot.png")
assert(clip == "wl-copy --type image/png < '/tmp/shot.png'")

local satty = commands.buildAnnotatorCommand("satty", "/tmp/in.png", "/tmp/saved.png")
assert(satty == "satty -f '/tmp/in.png' --output-filename '/tmp/saved.png'")

local otherEd = commands.buildAnnotatorCommand("swappy -f", "/tmp/in.png", "/tmp/saved.png")
assert(otherEd == "swappy -f '/tmp/in.png'")

local ocr = commands.buildOcrPipelineCommand({
    imagePath = "/tmp/o.png",
    processedPath = "/tmp/o_p.png",
    languages = "eng+ind",
    preprocess = true,
})
assert(ocr:find("magick '/tmp/o.png' -colorspace gray -normalize -sharpen 0x1 '/tmp/o_p.png'", 1, true) ~= nil)
assert(ocr:find("tesseract '/tmp/o_p.png' stdout -l 'eng+ind'", 1, true) ~= nil)
assert(ocr:find("trap cleanup EXIT", 1, true) ~= nil)

local qr = commands.buildQrScanCommand("/tmp/q.png")
assert(qr:find("zbarimg -q --raw '/tmp/q.png'", 1, true) ~= nil)
assert(qr:find("rm -f '/tmp/q.png'", 1, true) ~= nil)
print("OK")
"""
        )
        self.assertEqual(out, "OK")

    def test_gsr_signal_and_mic_builders(self):
        out = run_commands_luajit(
            """
local gsrAuto = commands.buildGsrCommand({
    mode = "area",
    captureTarget = "region",
    regionGeometry = "640x480+100+200",
    outputPath = "/home/u/Videos/rec.mp4",
    isReplay = false,
    fps = 60,
    videoCodec = "auto",
    quality = "very_high",
    container = "mp4",
    audioSource = "both",
    audioCodec = "aac",
    showCursor = true,
    logFile = "/tmp/gsr.log",
})
assert(gsrAuto:find("-w '640x480+100+200'", 1, true) ~= nil)
assert(gsrAuto:find("-region ", 1, true) == nil)
assert(gsrAuto:find("-k ", 1, true) == nil)
assert(gsrAuto:find("-a 'default_output|default_input' -ac 'aac'", 1, true) ~= nil)
assert(gsrAuto:find("-o '/home/u/Videos/rec.mp4'", 1, true) ~= nil)

local gsrReplay = commands.buildGsrCommand({
    mode = "fullscreen",
    captureTarget = "eDP-1",
    saveDir = "/home/u/Videos",
    isReplay = true,
    replayDuration = 90,
    fps = 120,
    videoCodec = "hevc",
    quality = "ultra",
    container = "mkv",
    audioSource = "none",
    showCursor = false,
    logFile = "/tmp/gsr.log",
})
assert(gsrReplay:find("-w 'eDP-1'", 1, true) ~= nil)
assert(gsrReplay:find("-k 'hevc'", 1, true) ~= nil)
assert(gsrReplay:find("-r 90 -o '/home/u/Videos'", 1, true) ~= nil)
assert(gsrReplay:find("-cursor no", 1, true) ~= nil)
assert(gsrReplay:find("-a ", 1, true) == nil)

local delayedFreeze = commands.buildFreezeCaptureCommand("/tmp/f.png", "eDP-1", 0.22)
assert(delayedFreeze == "sleep 0.22; grim -l 0 -o 'eDP-1' '/tmp/f.png'")

local delayedPicker = commands.buildRegionPickerCommand({ backend = "slurp", sleepBeforeSec = 0.22 })
assert(delayedPicker == "sleep 0.22; slurp")

local sig = commands.buildSignalGsrCommand("INT", false, 3)
assert(sig:find("kill -s INT", 1, true) ~= nil)
assert(sig:find("sleep 3", 1, true) ~= nil)
assert(sig:find("kill -s KILL", 1, true) ~= nil)

assert(commands.buildMicStatusCommand():find("wpctl get-volume", 1, true) ~= nil)
assert(commands.buildMicSetMuteCommand(true):find("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1", 1, true) ~= nil)
assert(commands.buildMicSetMuteCommand(false):find("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0", 1, true) ~= nil)
local autoMute = commands.buildMicAutoMuteOnStartCommand()
assert(autoMute:find("WAS_MUTED", 1, true) ~= nil and autoMute:find("MUTED_NOW", 1, true) ~= nil)
assert(autoMute:find("toggle", 1, true) == nil)
assert(commands.buildMicToggleCommand():find("wpctl set-mute", 1, true) ~= nil)
print("OK")
"""
        )
        self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
