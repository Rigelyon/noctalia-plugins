import json
import os
import subprocess
import unittest
from datetime import datetime, timezone, timedelta

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PARSER_LUAU = os.path.join(REPO_ROOT, "ticktalia", "parser.luau")


def run_luajit_parser(lua_snippet: str):
    driver = f"""
local parser = dofile({json.dumps(PARSER_LUAU)})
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


class TestTicktaliaParser(unittest.TestCase):
    def test_parse_iso8601_utc_and_offsets(self):
        cases = [
            ("2026-11-28T03:00:00Z", int(datetime(2026, 11, 28, 3, 0, 0, tzinfo=timezone.utc).timestamp())),
            ("2026-11-28T03:00:00.000+0000", int(datetime(2026, 11, 28, 3, 0, 0, tzinfo=timezone.utc).timestamp())),
            ("2026-11-28T10:00:00+0700", int(datetime(2026, 11, 28, 3, 0, 0, tzinfo=timezone.utc).timestamp())),
            ("2026-11-28T10:00:00+07:00", int(datetime(2026, 11, 28, 3, 0, 0, tzinfo=timezone.utc).timestamp())),
            ("2026-11-27T22:00:00-0500", int(datetime(2026, 11, 28, 3, 0, 0, tzinfo=timezone.utc).timestamp())),
        ]
        for date_str, expected in cases:
            out = run_luajit_parser(f"print(tostring(parser.parseIso8601({json.dumps(date_str)})))")
            self.assertEqual(int(out), expected, f"Failed for {date_str}")

    def test_parse_iso8601_date_only_and_naive_uses_fallback_offset(self):
        # 2026-11-28T00:00:00 in UTC+7 == 2026-11-27T17:00:00Z
        expected_wib = int(datetime(2026, 11, 27, 17, 0, 0, tzinfo=timezone.utc).timestamp())
        out_date = run_luajit_parser('print(tostring(parser.parseIso8601("2026-11-28", 7 * 3600)))')
        self.assertEqual(int(out_date), expected_wib)

        out_naive = run_luajit_parser('print(tostring(parser.parseIso8601("2026-11-28T00:00:00", 7 * 3600)))')
        self.assertEqual(int(out_naive), expected_wib)

        out_invalid = run_luajit_parser('print(tostring(parser.parseIso8601("not-a-date")))')
        self.assertEqual(out_invalid, "nil")

    def test_parse_trigger_offset_variations(self):
        cases = [
            ("TRIGGER:PT0S", 0),
            ("TRIGGER:-PT15M", -15 * 60),
            ("TRIGGER:P0DT9H0M0S", 9 * 3600),
            ("TRIGGER:-P1D", -86400),
            ("TRIGGER:-P1W", -7 * 86400),
            ("TRIGGER;RELATED=START:-PT30M", -30 * 60),
            ("TRIGGER;VALUE=DURATION:PT1H30M", 5400),
            ("TRIGGER:+PT5M", 300),
            ("INVALID", None),
            ("TRIGGER:P", None),
        ]
        for trig, expected in cases:
            out = run_luajit_parser(f"print(tostring(parser.parseTriggerOffset({json.dumps(trig)})))")
            if expected is None:
                self.assertEqual(out, "nil", f"Expected nil for {trig}")
            else:
                self.assertEqual(int(out), expected, f"Failed for {trig}")

    def test_compute_task_triggers_with_reminders_and_allday(self):
        # Timed task with 2 reminders
        lua_code = """
local t1 = parser.normalizeTask({
    id = "t1",
    projectId = "p1",
    title = "Standup",
    dueDate = "2026-11-28T10:00:00+0700",
    isAllDay = false,
    reminders = { "TRIGGER:-PT15M", "TRIGGER:PT0S" },
    priority = 5,
    status = 0,
}, { name = "Work", color = "#ff0000" })
local tr1 = parser.computeTaskTriggers(t1)
print(#tr1, tr1[1].triggerTs, tr1[1].triggerKey, tr1[2].triggerTs, tr1[2].triggerKey)

-- Timed task without reminders -> defaults to dueDate (offset 0)
local t2 = parser.normalizeTask({
    id = "t2",
    projectId = "p1",
    title = "Send report",
    dueDate = "2026-11-28T17:00:00+0700",
    allDay = false,
    status = 0,
})
local tr2 = parser.computeTaskTriggers(t2)
print(#tr2, tr2[1].triggerTs, tr2[1].triggerKey)

-- All-day task with explicit 9am trigger (P0DT9H0M0S from local midnight)
local t3 = parser.normalizeTask({
    id = "t3",
    projectId = "inbox1",
    title = "Pay bills",
    dueDate = "2026-11-27T17:00:00.000+0000",
    isAllDay = true,
    reminders = { "TRIGGER:P0DT9H0M0S" },
    status = 0,
})
local tr3 = parser.computeTaskTriggers(t3)
print(#tr3, tr3[1].triggerTs, tr3[1].triggerKey)

-- All-day task WITHOUT reminders -> 0 triggers
local t4 = parser.normalizeTask({
    id = "t4",
    projectId = "inbox1",
    title = "Read book",
    dueDate = "2026-11-28T00:00:00+0700",
    isAllDay = true,
    reminders = {},
    status = 0,
})
local tr4 = parser.computeTaskTriggers(t4)
print(#tr4)
"""
        out_lines = run_luajit_parser(lua_code).splitlines()
        self.assertEqual(len(out_lines), 4)

        wib = timezone(timedelta(hours=7))
        t1_due = int(datetime(2026, 11, 28, 10, 0, 0, tzinfo=wib).timestamp())
        self.assertEqual(
            out_lines[0],
            f"2\t{t1_due - 900}\tt1:{t1_due - 900}\t{t1_due}\tt1:{t1_due}",
        )

        t2_due = int(datetime(2026, 11, 28, 17, 0, 0, tzinfo=wib).timestamp())
        self.assertEqual(out_lines[1], f"1\t{t2_due}\tt2:{t2_due}")

        t3_9am = int(datetime(2026, 11, 28, 9, 0, 0, tzinfo=wib).timestamp())
        self.assertEqual(out_lines[2], f"1\t{t3_9am}\tt3:{t3_9am}")

        self.assertEqual(out_lines[3], "0")

    def test_normalize_task_extracts_tags_subtasks_and_valid_color(self):
        lua_code = """
local t = parser.normalizeTask({
    id = "t5",
    projectId = "p2",
    title = "Release",
    tags = { "linux", "work" },
    items = {
        { id = "s1", title = "Tests", status = 1 },
        { id = "s2", title = "Docs", status = 0 },
    },
    status = 0,
}, { name = "Dev", color = "#0d9488" })
print(#t.tags, t.tags[1], t.subtaskDone, t.subtaskTotal, t.projectColor)
local bad = parser.normalizeTask({ id = "t6", title = "X" }, { color = "invalid" })
print(bad.projectColor == "" and "empty" or bad.projectColor)
"""
        lines = run_luajit_parser(lua_code).splitlines()
        self.assertEqual(lines[0], "2\tlinux\t1\t2\t#0d9488")
        self.assertEqual(lines[1], "empty")


if __name__ == "__main__":
    unittest.main()
