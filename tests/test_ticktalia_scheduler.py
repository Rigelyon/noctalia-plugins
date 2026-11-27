import json
import os
import subprocess
import unittest
from datetime import datetime, timezone, timedelta

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PARSER_LUAU = os.path.join(REPO_ROOT, "ticktalia", "parser.luau")
SCHEDULER_LUAU = os.path.join(REPO_ROOT, "ticktalia", "scheduler.luau")


def run_luajit_scheduler(lua_snippet: str):
    driver = f"""
package.preload["./parser.luau"] = function()
    return dofile({json.dumps(PARSER_LUAU)})
end
local parser = require("./parser.luau")
local scheduler = dofile({json.dumps(SCHEDULER_LUAU)})
{lua_snippet}
"""
    proc = subprocess.run(
        ["/usr/bin/luajit", "-e", driver],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(
            f"luajit exited with {proc.returncode}:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc.stdout.strip()


class TestTicktaliaScheduler(unittest.TestCase):
    def test_classify_task_buckets(self):
        wib = timezone(timedelta(hours=7))
        now_sec = int(datetime(2026, 11, 28, 12, 0, 0, tzinfo=wib).timestamp())

        lua_code = f"""
local nowSec = {now_sec}
local localYmd = function(ts)
    return os.date("!%Y-%m-%d", ts + 7 * 3600)
end
local todayYmd = localYmd(nowSec)

local overdueTimed = parser.normalizeTask({{ id = "1", title = "A", dueDate = "2026-11-28T11:00:00+0700", isAllDay = false }})
local todayTimed = parser.normalizeTask({{ id = "2", title = "B", dueDate = "2026-11-28T15:00:00+0700", isAllDay = false }})
local todayAllDay = parser.normalizeTask({{ id = "3", title = "C", dueDate = "2026-11-28T00:00:00+0700", isAllDay = true }})
local overdueAllDay = parser.normalizeTask({{ id = "4", title = "D", dueDate = "2026-11-27T00:00:00+0700", isAllDay = true }})
local upcoming = parser.normalizeTask({{ id = "5", title = "E", dueDate = "2026-11-29T09:00:00+0700", isAllDay = false }})
local nodate = parser.normalizeTask({{ id = "6", title = "F" }})

print(scheduler.classifyTask(overdueTimed, nowSec, todayYmd, localYmd))
print(scheduler.classifyTask(todayTimed, nowSec, todayYmd, localYmd))
print(scheduler.classifyTask(todayAllDay, nowSec, todayYmd, localYmd))
print(scheduler.classifyTask(overdueAllDay, nowSec, todayYmd, localYmd))
print(scheduler.classifyTask(upcoming, nowSec, todayYmd, localYmd))
print(scheduler.classifyTask(nodate, nowSec, todayYmd, localYmd))
"""
        lines = run_luajit_scheduler(lua_code).splitlines()
        self.assertEqual(lines, ["overdue", "today", "today", "overdue", "upcoming", "nodate"])

    def test_startup_overdue_suppression_vs_notify_and_dedup(self):
        wib = timezone(timedelta(hours=7))
        now_sec = int(datetime(2026, 11, 28, 12, 0, 0, tzinfo=wib).timestamp())

        lua_code = f"""
local nowSec = {now_sec}
local tPast = parser.normalizeTask({{
    id = "past1", title = "Missed", dueDate = "2026-11-28T10:00:00+0700", isAllDay = false, status = 0
}})
local tFuture = parser.normalizeTask({{
    id = "fut1", title = "Soon", dueDate = "2026-11-28T12:05:00+0700", isAllDay = false, status = 0
}})

-- Startup with notifyOverdueOnStartup = false: past1 is silently marked seen
local notified1 = {{}}
local res1 = scheduler.evaluateReminders({{ tPast, tFuture }}, nowSec, notified1, {{
    isFirstEval = true,
    notifyOverdueOnStartup = false,
    maxPerBatch = 5,
}})
print(#res1.toNotify, res1.suppressedCount, res1.dirty and "dirty" or "clean")

-- Next tick at 12:05 -> only fut1 fires
local res2 = scheduler.evaluateReminders({{ tPast, tFuture }}, nowSec + 300, notified1, {{
    isFirstEval = false,
    notifyOverdueOnStartup = false,
    maxPerBatch = 5,
}})
print(#res2.toNotify, res2.toNotify[1].task.id, res2.overflowCount)

-- Repeat tick at 12:06 -> deduplicated, nothing fires
local res3 = scheduler.evaluateReminders({{ tPast, tFuture }}, nowSec + 360, notified1, {{
    isFirstEval = false,
    notifyOverdueOnStartup = false,
    maxPerBatch = 5,
}})
print(#res3.toNotify, res3.dirty and "dirty" or "clean")

-- Startup with notifyOverdueOnStartup = true and 7 overdue tasks -> cap 5 + overflow 2
local many = {{}}
for i = 1, 7 do
    table.insert(many, parser.normalizeTask({{
        id = "m" .. i, title = "Task " .. i, dueDate = "2026-11-28T09:00:00+0700", isAllDay = false, status = 0
    }}))
end
local notified2 = {{}}
local res4 = scheduler.evaluateReminders(many, nowSec, notified2, {{
    isFirstEval = true,
    notifyOverdueOnStartup = true,
    maxPerBatch = 5,
}})
print(#res4.toNotify, res4.overflowCount)
-- Next tick: all 7 were marked seen, so 0 fire
local res5 = scheduler.evaluateReminders(many, nowSec + 60, notified2, {{
    isFirstEval = false,
    notifyOverdueOnStartup = true,
    maxPerBatch = 5,
}})
print(#res5.toNotify)
"""
        lines = run_luajit_scheduler(lua_code).splitlines()
        self.assertEqual(lines[0], "0\t1\tdirty")
        self.assertEqual(lines[1], "1\tfut1\t0")
        self.assertEqual(lines[2], "0\tclean")
        self.assertEqual(lines[3], "5\t2")
        self.assertEqual(lines[4], "0")

    def test_prune_notified_older_than_7_days(self):
        lua_code = """
local nowSec = 1800000000
local map = {
    ["old:1"] = nowSec - (7 * 86400 + 1),
    ["keep:2"] = nowSec - (7 * 86400 - 10),
}
local pruned, changed = scheduler.pruneNotified(map, nowSec, 7 * 86400)
print(tostring(pruned["old:1"]), tostring(pruned["keep:2"] ~= nil), tostring(changed))
"""
        out = run_luajit_scheduler(lua_code)
        self.assertEqual(out, "nil\ttrue\ttrue")

    def test_focus_window_includes_overdue_today_and_7_days(self):
        wib = timezone(timedelta(hours=7))
        now_sec = int(datetime(2026, 11, 28, 12, 0, 0, tzinfo=wib).timestamp())
        lua_code = f"""
local nowSec = {now_sec}
local localYmd = function(ts) return os.date("!%Y-%m-%d", ts + 7 * 3600) end
local todayYmd = localYmd(nowSec)
local overdue = parser.normalizeTask({{ id = "1", title = "A", dueDate = "2026-11-27T10:00:00+0700" }})
local within3d = parser.normalizeTask({{ id = "2", title = "B", dueDate = "2026-12-01T10:00:00+0700" }})
local beyond10d = parser.normalizeTask({{ id = "3", title = "C", dueDate = "2026-12-10T10:00:00+0700" }})
local nodate = parser.normalizeTask({{ id = "4", title = "D" }})
print(
    tostring(scheduler.isWithinFocusWindow(overdue, nowSec, 7, todayYmd, localYmd)),
    tostring(scheduler.isWithinFocusWindow(within3d, nowSec, 7, todayYmd, localYmd)),
    tostring(scheduler.isWithinFocusWindow(beyond10d, nowSec, 7, todayYmd, localYmd)),
    tostring(scheduler.isWithinFocusWindow(nodate, nowSec, 7, todayYmd, localYmd))
)
"""
        out = run_luajit_scheduler(lua_code)
        self.assertEqual(out, "true\ttrue\tfalse\tfalse")


if __name__ == "__main__":
    unittest.main()
