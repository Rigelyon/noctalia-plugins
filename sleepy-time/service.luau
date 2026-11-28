--!nonstrict
-- service.luau — Sleepy Time headless background timer & scheduler engine

noctalia.setUpdateInterval(1000)

-- ── Configuration Loader ─────────────────────────────────────────────────────

local function loadConfig()
    return {
        defaultAction     = noctalia.getConfig("default_action") or "lock",
        defaultDuration   = tonumber(noctalia.getConfig("default_duration")) or 30,
        inhibitIdle       = noctalia.getConfig("inhibit_idle") ~= false,
        warningEnabled    = noctalia.getConfig("warning_enabled") ~= false,
        warningSeconds    = tonumber(noctalia.getConfig("warning_seconds")) or 60,
        lockCommand       = noctalia.getConfig("lock_command") or "",
        screenOffCommand  = noctalia.getConfig("screen_off_command") or "",
        mediaPauseCommand = noctalia.getConfig("media_pause_command") or "",
        mediaStopCommand  = noctalia.getConfig("media_stop_command") or "",
        suspendCommand    = noctalia.getConfig("suspend_command") or "",
        shutdownCommand   = noctalia.getConfig("shutdown_command") or "",
        rebootCommand     = noctalia.getConfig("reboot_command") or "",
        logoutCommand     = noctalia.getConfig("logout_command") or "",
        customCommand     = noctalia.getConfig("custom_command") or "",
        quickTimersStr    = noctalia.getConfig("quick_timers") or "5,10,15,30,60,90,120",
    }
end

local config = loadConfig()

-- ── State Management ─────────────────────────────────────────────────────────

local WAKE_JUMP_THRESHOLD_SECS = 10

local timerState = {
    status          = "IDLE",       -- "IDLE" | "RUNNING" | "PAUSED" | "WARNING"
    mode            = "countdown",  -- "countdown" | "scheduled"
    remaining       = 0,
    duration        = 0,
    targetEndTime   = 0,
    lastTickTime    = 0,
    action          = config.defaultAction,
    actionTarget    = "",
    targetTimeStr   = "",
    warningActive   = false,
    warningNotified = { early = false, mid = false, final = false },
}

local caffeineEnabled = false

local function enableIdleInhibit()
    if not config.inhibitIdle or caffeineEnabled then return end
    caffeineEnabled = true
    pcall(function()
        noctalia.runAsync({ "noctalia", "msg", "caffeine-enable" })
    end)
end

local function disableIdleInhibit()
    if not caffeineEnabled then return end
    caffeineEnabled = false
    pcall(function()
        noctalia.runAsync({ "noctalia", "msg", "caffeine-disable" })
    end)
end

local function formatTime(seconds: number): string
    local s = math.max(0, math.floor(seconds))
    local h = math.floor(s / 3600)
    local m = math.floor((s % 3600) / 60)
    local sec = s % 60
    if h > 0 then
        return string.format("%d:%02d:%02d", h, m, sec)
    else
        return string.format("%02d:%02d", m, sec)
    end
end

local function parseQuickPresets(presetsStr: string)
    local list = {}
    for item in string.gmatch(presetsStr, "([^,]+)") do
        local num = tonumber(noctalia.string.trim(item))
        if num and num > 0 then
            local label = if num >= 60 then (num % 60 == 0 and (num // 60 .. "h") or (num .. "m")) else (num .. "m")
            table.insert(list, { minutes = num, label = label })
        end
    end
    return list
end

local function parseCommaList(str: string): { string }
    local items = {}
    if not str or str == "" then return items end
    for item in string.gmatch(str, "([^,]+)") do
        local clean = noctalia.string.trim(item)
        if clean ~= "" then
            table.insert(items, clean)
        end
    end
    return items
end

local function publishState()
    pcall(function()
        noctalia.state.set("sleepy.state", {
            status        = timerState.status,
            mode          = timerState.mode,
            remaining     = timerState.remaining,
            duration      = timerState.duration,
            targetEndTime = timerState.targetEndTime,
            formattedTime = formatTime(timerState.remaining),
            action        = timerState.action,
            actionTarget  = timerState.actionTarget,
            targetTimeStr = timerState.targetTimeStr,
            warningActive = timerState.warningActive,
        })
    end)
end

local function resetTimerState()
    timerState.status          = "IDLE"
    timerState.remaining       = 0
    timerState.duration        = 0
    timerState.targetEndTime   = 0
    timerState.lastTickTime    = 0
    timerState.actionTarget    = ""
    timerState.targetTimeStr   = ""
    timerState.warningActive   = false
    timerState.warningNotified = { early = false, mid = false, final = false }
    disableIdleInhibit()
end

-- ── Running Process Scanner ──────────────────────────────────────────────────

local ignoredProcesses = {
    ps = true, sh = true, bash = true, zsh = true, fish = true,
    sed = true, grep = true, systemd = true, awk = true, sleep = true,
    cat = true, cut = true, tr = true, uniq = true, sort = true,
    head = true, tail = true, which = true, find = true, dbus = true,
    ["dbus-broker"] = true, ["dbus-broker-lau"] = true, ["dbus-daemon"] = true,
    ["pipewire"] = true, ["wireplumber"] = true, ["pipewire-pulse"] = true,
    ["noctalia"] = true, ["xdg-desktop-por"] = true, ["xdg-document-po"] = true,
    ["xdg-permission-"] = true, ["at-spi-bus-laun"] = true, ["at-spi2-registr"] = true,
    ["dconf-service"] = true, ["gnome-keyring-d"] = true, ["goa-daemon"] = true,
    ["goa-identity-se"] = true, ["p11-kit-server"] = true, ["mpris-proxy"] = true,
    ["conmon"] = true, ["catatonit"] = true, ["(sd-pam)"] = true, ["sd_dummy"] = true,
    ["sd_espeak-ng"] = true, ["speech-dispatch"] = true, ["srt-bwrap"] = true,
    ["srt-logger"] = true, ["socat"] = true, ["wsdd"] = true, ["wl-copy"] = true,
    ["gdm-wayland-ses"] = true, ["flatpak-session"] = true, ["pv-adverb"] = true,
    ["language_server"] = true, ["AppRun"] = true, ["server"] = true, ["python3"] = true,
    ["tombi"] = true, ["chrome_crashpad"] = true, ["helium_crashpad"] = true,
    ["steam-runtime-l"] = true, ["steamwebhelper"] = true, ["bazzite-steam"] = true,
    ["Hyprland"] = true, ["start-hyprland"] = true, ["Xwayland"] = true, ["exe"] = true,
}

local iconCache: { [string]: string } = {}

local function resolveIcon(comm: string): string
    if iconCache[comm] ~= nil then
        return iconCache[comm]
    end
    local icon = ""
    local ok, iconRes = pcall(function()
        return noctalia.appIconPath(comm, 20)
    end)
    if ok and iconRes and type(iconRes) == "string" then
        icon = iconRes
    end
    iconCache[comm] = icon
    return icon
end

local function fetchRunningProcesses()
    local cmd = "ps -u $(whoami) -o comm= --sort=comm | uniq"
    noctalia.runAsync(cmd, function(result)
        local processes = {}
        local seen = {}
        if result and result.stdout and result.stdout ~= "" then
            for comm in string.gmatch(result.stdout, "[^\r\n]+") do
                comm = noctalia.string.trim(comm)
                if comm ~= ""
                   and not seen[comm]
                   and not ignoredProcesses[comm]
                   and not string.match(comm, "^%[.*%]$")
                   and not string.match(comm, "^%(.*%)$")
                   and not string.match(comm, "^gvfs")
                   and not string.match(comm, "crashpad")
                   and not string.match(comm, "^sd_")
                   and not string.match(comm, "%.sh$") then
                    seen[comm] = true
                    table.insert(processes, {
                        name = comm,
                        iconPath = resolveIcon(comm),
                    })
                    if #processes >= 40 then
                        break
                    end
                end
            end
        end
        pcall(function()
            noctalia.state.set("sleepy.processesLoaded", true)
            noctalia.state.set("sleepy.processes", processes)
        end)
    end)
end

-- Initialize state channels
pcall(function()
    noctalia.state.set("sleepy.presets", parseQuickPresets(config.quickTimersStr))
    noctalia.state.set("sleepy.processes", {})
    noctalia.state.set("sleepy.processesLoaded", false)
    publishState()
    fetchRunningProcesses()
end)

-- ── Time & Scheduler Helpers ─────────────────────────────────────────────────

local function calculateSecondsUntil(targetHHMM: string): number
    if not targetHHMM or targetHHMM == "" then return 0 end
    local clean = string.gsub(targetHHMM, "%s+", "")

    local h, m = string.match(clean, "^(%d+)[%.:](%d+)$")
    if not h or not m then
        local d4_h, d4_m = string.match(clean, "^(%d%d)(%d%d)$")
        if d4_h and d4_m then
            h, m = d4_h, d4_m
        else
            local single = string.match(clean, "^(%d+)$")
            if single then
                local sNum = tonumber(single) or 0
                if sNum <= 24 then
                    h, m = single, "0"
                end
            end
        end
    end

    if not h or not m then return 0 end
    local targetH = tonumber(h) or 0
    local targetM = tonumber(m) or 0
    if targetH > 24 or targetM >= 60 then return 0 end
    if targetH == 24 then targetH = 0 end

    local now = os.date("*t")
    local currentSecs = (now.hour * 3600) + (now.min * 60) + now.sec
    local targetSecs = (targetH * 3600) + (targetM * 60)

    local diff = targetSecs - currentSecs
    if diff <= 0 then
        -- Target time has already passed today, schedule for tomorrow
        diff = diff + 86400
    end
    return diff
end

local function getActionLabel(act: string, target: string?): string
    if act == "lock" then return noctalia.tr("action.lock")
    elseif act == "screen-off" then return noctalia.tr("action.screen-off")
    elseif act == "media-control" then
        if target == "stop" then
            return noctalia.tr("action.media-stop")
        end
        return noctalia.tr("action.media-pause")
    elseif act == "suspend" then return noctalia.tr("action.suspend")
    elseif act == "shutdown" then return noctalia.tr("action.shutdown")
    elseif act == "reboot" then return noctalia.tr("action.reboot")
    elseif act == "logout" then return noctalia.tr("action.logout")
    elseif act == "kill-process" then
        local base = noctalia.tr("action.kill-process")
        local targets = parseCommaList(target or "")
        if #targets == 1 then
            return base .. " (" .. targets[1] .. ")"
        elseif #targets == 2 then
            return base .. " (" .. targets[1] .. ", " .. targets[2] .. ")"
        elseif #targets > 2 then
            return base .. " (" .. targets[1] .. ", " .. targets[2] .. ", +" .. (#targets - 2) .. " more)"
        end
        return base
    elseif act == "custom-command" then return noctalia.tr("action.custom-command")
    end
    return act
end

-- ── Action Execution ─────────────────────────────────────────────────────────

local function executeKillTargets(targets: { string })
    for _, t in ipairs(targets) do
        if string.match(t, "^%d+$") then
            noctalia.runAsync({
                "sh",
                "-c",
                'kill -15 "$1" 2>/dev/null; sleep 0.3; kill -9 "$1" 2>/dev/null',
                "_",
                t,
            })
        else
            noctalia.runAsync({
                "sh",
                "-c",
                '(pkill -15 -x "$1" 2>/dev/null || killall -15 "$1" 2>/dev/null || flatpak kill "$1" 2>/dev/null); sleep 0.3; (pkill -9 -x "$1" 2>/dev/null || killall -9 "$1" 2>/dev/null)',
                "_",
                t,
            })
        end
    end
end

local function executeAction(act: string, target: string)
    local cmd = ""

    if act == "lock" then
        cmd = if config.lockCommand ~= "" then config.lockCommand
              else "noctalia msg session lock 2>/dev/null || loginctl lock-session 2>/dev/null || hyprlock 2>/dev/null || swaylock 2>/dev/null || waylock 2>/dev/null"
    elseif act == "screen-off" then
        cmd = if config.screenOffCommand ~= "" then config.screenOffCommand
              else "noctalia msg dpms-off 2>/dev/null || hyprctl eval \"hl.dispatch(hl.dsp.dpms('off'))\" 2>/dev/null || hyprctl dispatch dpms off 2>/dev/null || niri msg action power-off-monitors 2>/dev/null || swaymsg \"output * power off\" 2>/dev/null"
    elseif act == "media-control" then
        if target == "stop" then
            cmd = if config.mediaStopCommand ~= "" then config.mediaStopCommand
                  else "playerctl -a stop 2>/dev/null || noctalia msg media stop 2>/dev/null"
        else
            cmd = if config.mediaPauseCommand ~= "" then config.mediaPauseCommand
                  else "playerctl -a pause 2>/dev/null || noctalia msg media pause 2>/dev/null"
        end
    elseif act == "suspend" then
        cmd = if config.suspendCommand ~= "" then config.suspendCommand
              else "noctalia msg session suspend 2>/dev/null || systemctl suspend || loginctl suspend"
    elseif act == "shutdown" then
        cmd = if config.shutdownCommand ~= "" then config.shutdownCommand
              else "noctalia msg session shutdown 2>/dev/null || systemctl poweroff || loginctl poweroff"
    elseif act == "reboot" then
        cmd = if config.rebootCommand ~= "" then config.rebootCommand
              else "noctalia msg session reboot 2>/dev/null || systemctl reboot || loginctl reboot"
    elseif act == "logout" then
        if config.logoutCommand ~= "" then
            cmd = config.logoutCommand
        else
            cmd = 'noctalia msg session logout 2>/dev/null || loginctl terminate-session "${XDG_SESSION_ID:-self}" 2>/dev/null || niri msg action quit --skip-confirmation 2>/dev/null || hyprctl dispatch exit 2>/dev/null || swaymsg exit 2>/dev/null'
        end
    elseif act == "kill-process" then
        local targets = parseCommaList(target)
        if #targets > 0 then
            noctalia.log("Sleepy Time: executing kill-process on targets: " .. table.concat(targets, ", "))
            executeKillTargets(targets)
            noctalia.notify("Sleepy Time", noctalia.tr("notification.executed", { action = getActionLabel(act, target) }))
        else
            noctalia.log("Sleepy Time: no valid process targets for kill-process")
        end
        return
    elseif act == "custom-command" then
        cmd = if target ~= "" then target else config.customCommand
    end

    if cmd ~= "" then
        noctalia.log("Sleepy Time: executing action '" .. act .. "' command: " .. cmd)
        noctalia.runAsync(cmd)
        noctalia.notify("Sleepy Time", noctalia.tr("notification.executed", { action = getActionLabel(act, target) }))
    else
        noctalia.log("Sleepy Time: no valid command found for action '" .. act .. "'")
    end
end

-- ── Timer Control Primitives ─────────────────────────────────────────────────

local function startTimer(mode: string, action: string, target: string, totalSecs: number, targetTimeStr: string)
    if totalSecs <= 0 then return end
    local now = os.time()
    timerState.status          = "RUNNING"
    timerState.mode            = mode
    timerState.remaining       = totalSecs
    timerState.duration        = totalSecs
    timerState.targetEndTime   = now + totalSecs
    timerState.lastTickTime    = now
    timerState.action          = action
    timerState.actionTarget    = target
    timerState.targetTimeStr   = targetTimeStr
    timerState.warningActive   = false
    timerState.warningNotified = { early = false, mid = false, final = false }
    enableIdleInhibit()
    publishState()
    noctalia.log("Sleepy Time: timer started (" .. totalSecs .. "s, action=" .. action .. ")")
end

local function pauseTimer()
    if timerState.status == "RUNNING" or timerState.status == "WARNING" then
        timerState.remaining     = math.max(1, timerState.targetEndTime - os.time())
        timerState.targetEndTime = 0
        timerState.lastTickTime  = 0
        timerState.status        = "PAUSED"
        disableIdleInhibit()
        publishState()
    end
end

local function resumeTimer()
    if timerState.status == "PAUSED" then
        local now = os.time()
        timerState.targetEndTime = now + timerState.remaining
        timerState.lastTickTime  = now
        timerState.status        = if timerState.warningActive then "WARNING" else "RUNNING"
        enableIdleInhibit()
        publishState()
    end
end

local function cancelTimer()
    if timerState.status ~= "IDLE" then
        resetTimerState()
        publishState()
        noctalia.notify("Sleepy Time", noctalia.tr("notification.cancelled"))
    end
end

local function addTimeToTimer(deltaSeconds: number)
    if timerState.status == "IDLE" then return end

    if timerState.status == "PAUSED" then
        timerState.remaining = math.max(1, timerState.remaining + deltaSeconds)
    else
        local now = os.time()
        timerState.targetEndTime = math.max(now + 1, timerState.targetEndTime + deltaSeconds)
        timerState.lastTickTime  = now
        timerState.remaining     = math.max(1, timerState.targetEndTime - now)
    end

    timerState.duration = math.max(timerState.duration, timerState.remaining)

    if timerState.remaining > config.warningSeconds then
        timerState.warningActive = false
        timerState.warningNotified = { early = false, mid = false, final = false }
        if timerState.status == "WARNING" then
            timerState.status = "RUNNING"
        end
    elseif config.warningEnabled then
        timerState.warningActive = true
        if timerState.status == "RUNNING" then
            timerState.status = "WARNING"
        end
    end

    publishState()
end

-- ── Command Channel Watcher ──────────────────────────────────────────────────

noctalia.state.watch("sleepy.cmd", function(cmd)
    if type(cmd) ~= "table" or not cmd.action then return end

    if cmd.action == "start" then
        local mode = cmd.mode or "countdown"
        local action = cmd.targetAction or config.defaultAction
        local target = cmd.targetParam or ""
        local totalSecs = 0
        local targetTimeStr = ""

        if mode == "scheduled" and cmd.targetTime then
            totalSecs = calculateSecondsUntil(cmd.targetTime)
            targetTimeStr = cmd.targetTime
        else
            totalSecs = tonumber(cmd.seconds) or (config.defaultDuration * 60)
        end

        startTimer(mode, action, target, totalSecs, targetTimeStr)

    elseif cmd.action == "pause" then
        pauseTimer()

    elseif cmd.action == "resume" then
        resumeTimer()

    elseif cmd.action == "cancel" or cmd.action == "reset" then
        cancelTimer()

    elseif cmd.action == "addTime" then
        addTimeToTimer(tonumber(cmd.seconds) or 300)

    elseif cmd.action == "fetchProcesses" then
        fetchRunningProcesses()
    end
end)

-- ── IPC Entrypoint ───────────────────────────────────────────────────────────

function onIpc(event: string, payload: string?)
    pcall(function()
        local cleanPayload = if payload then noctalia.string.trim(payload) else ""

        if event == "start" then
            local mode = "countdown"
            local action = config.defaultAction
            local target = ""
            local totalSecs = config.defaultDuration * 60
            local targetTimeStr = ""

            if cleanPayload ~= "" then
                local tokens = {}
                for tok in string.gmatch(cleanPayload, "%S+") do
                    table.insert(tokens, tok)
                end

                local first = tokens[1]
                if first then
                    if string.find(first, "[:%.]") then
                        local secs = calculateSecondsUntil(first)
                        if secs > 0 then
                            mode = "scheduled"
                            totalSecs = secs
                            targetTimeStr = first
                        end
                    else
                        local numStr, unit = string.match(first, "^(%d+)([smSM]?)$")
                        local num = tonumber(numStr)
                        if num and num > 0 then
                            totalSecs = if string.lower(unit or "") == "s" then num else (num * 60)
                        end
                    end
                end

                if tokens[2] and tokens[2] ~= "" then
                    action = tokens[2]
                end
                if #tokens >= 3 then
                    target = table.concat(tokens, " ", 3)
                end
            end

            startTimer(mode, action, target, totalSecs, targetTimeStr)

        elseif event == "pause" then
            pauseTimer()

        elseif event == "resume" then
            resumeTimer()

        elseif event == "toggle-pause" then
            if timerState.status == "PAUSED" then
                resumeTimer()
            elseif timerState.status == "RUNNING" or timerState.status == "WARNING" then
                pauseTimer()
            end

        elseif event == "cancel" or event == "stop" then
            cancelTimer()

        elseif event == "add-time" then
            local delta = 300
            if cleanPayload ~= "" then
                local numStr, unit = string.match(cleanPayload, "^([+-]?%d+)([smSM]?)$")
                local num = tonumber(numStr)
                if num then
                    delta = if string.lower(unit or "") == "m" then (num * 60) else num
                end
            end
            addTimeToTimer(delta)

        elseif event == "fetch-processes" then
            fetchRunningProcesses()
        end
    end)
end

-- ── Main Loop Tick ───────────────────────────────────────────────────────────

function update()
    pcall(function()
        if timerState.status ~= "RUNNING" and timerState.status ~= "WARNING" then
            return
        end

        local now = os.time()
        local elapsedSinceTick = if timerState.lastTickTime > 0 then (now - timerState.lastTickTime) else 0
        timerState.lastTickTime = now
        timerState.remaining = math.max(0, timerState.targetEndTime - now)

        -- Cancel safely with notification if a sleep/clock jump caused the deadline to pass
        if elapsedSinceTick > WAKE_JUMP_THRESHOLD_SECS and timerState.remaining <= 0 then
            local missedAction = timerState.action
            local missedTarget = timerState.actionTarget
            resetTimerState()
            publishState()

            local actLabel = getActionLabel(missedAction, missedTarget)
            noctalia.log("Sleepy Time: timer missed during sleep/clock jump (" .. elapsedSinceTick .. "s), cancelling '" .. missedAction .. "'")
            noctalia.notify("Sleepy Time", noctalia.tr("notification.missed-sleep", { action = actLabel }))
            return
        end

        -- Warning handling
        if config.warningEnabled and timerState.remaining <= config.warningSeconds and timerState.remaining > 0 then
            timerState.warningActive = true
            timerState.status = "WARNING"

            local actLabel = getActionLabel(timerState.action, timerState.actionTarget)
            local timeStr = formatTime(timerState.remaining)

            if timerState.remaining <= 10 and not timerState.warningNotified.final then
                timerState.warningNotified.early = true
                timerState.warningNotified.mid = true
                timerState.warningNotified.final = true
                noctalia.notify("Sleepy Time", noctalia.tr("notification.warning-final", { action = actLabel, time = timeStr }))
            elseif timerState.remaining <= 30 and not timerState.warningNotified.mid then
                timerState.warningNotified.early = true
                timerState.warningNotified.mid = true
                noctalia.notify("Sleepy Time", noctalia.tr("notification.warning-mid", { action = actLabel, time = timeStr }))
            elseif not timerState.warningNotified.early then
                timerState.warningNotified.early = true
                noctalia.notify("Sleepy Time", noctalia.tr("notification.warning-early", { action = actLabel, time = timeStr }))
            end
        end

        -- Timer Completion
        if timerState.remaining <= 0 then
            local completedAction = timerState.action
            local completedTarget = timerState.actionTarget
            resetTimerState()
            publishState()

            executeAction(completedAction, completedTarget)
        else
            publishState()
        end
    end)
end

function onConfigChanged()
    config = loadConfig()
    noctalia.state.set("sleepy.presets", parseQuickPresets(config.quickTimersStr))
    if not config.inhibitIdle then
        disableIdleInhibit()
    elseif timerState.status == "RUNNING" or timerState.status == "WARNING" then
        enableIdleInhibit()
    end
    noctalia.log("Sleepy Time: service configuration reloaded")
end

function onEnable()
    fetchRunningProcesses()
end

function onExit(_signal, _reason)
    resetTimerState()
    publishState()
end
