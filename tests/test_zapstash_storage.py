import json
import os
import subprocess
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
STORAGE_LUAU = os.path.join(REPO_ROOT, "zapstash", "storage.luau")


def run_lua(body: str):
    harness = f"""
local storage = dofile({json.dumps(STORAGE_LUAU)})
{body}
"""
    proc = subprocess.run(
        ["/usr/bin/luajit", "-e", harness],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise AssertionError(
            f"luajit exited with {proc.returncode}\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
        )
    return proc.stdout.strip()


class TestZapstashStorage(unittest.TestCase):
    def test_matches_app_filter_checks_name_icon_and_desktop_entry(self):
        out = run_lua("""
assert(storage.matchesAppFilter({ app_name = "ZapFast", app_icon = "", hints = {} }, "zapfast") == true)
assert(storage.matchesAppFilter({ app_name = "Other", app_icon = "zapfast", hints = {} }, "zapfast") == true)
assert(storage.matchesAppFilter({ app_name = "", app_icon = "", hints = { ["desktop-entry"] = "ZapFast" } }, "zapfast") == true)
assert(storage.matchesAppFilter({ app_name = "Slack", app_icon = "slack", hints = { ["desktop-entry"] = "slack" } }, "zapfast") == false)
print("OK")
""")
        self.assertEqual(out, "OK")

    def test_ingest_groups_threads_counts_unread_dedups_and_trims(self):
        out = run_lua("""
local d = storage.defaultData()
local _, added1 = storage.ingestNotification(d, {
    app_name = "ZapFast",
    summary = "Alice",
    body = "Hello\\nWorld",
    timestamp_ms = 1000,
    replaces_id = 0,
}, 2)
assert(added1 == true)

-- Duplicate within 2000ms with same summary+body is ignored
local _, dup = storage.ingestNotification(d, {
    app_name = "ZapFast",
    summary = "Alice",
    body = "Hello\\nWorld",
    timestamp_ms = 2500,
    replaces_id = 0,
}, 2)
assert(dup == false)

local _, added2 = storage.ingestNotification(d, {
    app_name = "ZapFast",
    summary = "Alice",
    body = "Second",
    timestamp_ms = 4000,
    replaces_id = 0,
}, 2)
assert(added2 == true)

local _, added3 = storage.ingestNotification(d, {
    app_name = "ZapFast",
    summary = "Alice",
    body = "Third",
    timestamp_ms = 7000,
    replaces_id = 0,
}, 2)
assert(added3 == true)

-- Newest thread comes first
local _, addedB = storage.ingestNotification(d, {
    app_name = "ZapFast",
    summary = "Bob",
    body = "Yo",
    timestamp_ms = 9000,
    replaces_id = 0,
}, 2)
assert(addedB == true)

assert(#d.threads == 2)
assert(d.threads[1].id == "Bob")
assert(d.threads[2].id == "Alice")
assert(#d.threads[2].messages == 2)
assert(d.threads[2].messages[1].body == "Second")
assert(d.threads[2].messages[2].body == "Third")
assert(d.threads[2].unreadCount == 3)
assert(storage.totalUnread(d) == 4)
print("OK")
""")
        self.assertEqual(out, "OK")

    def test_read_ignore_and_delete_operations(self):
        out = run_lua("""
local d = storage.defaultData()
storage.ingestNotification(d, { summary = "Group A", body = "m1", timestamp_ms = 1000 }, 50)
storage.ingestNotification(d, { summary = "Group A", body = "m2", timestamp_ms = 4000 }, 50)
storage.ingestNotification(d, { summary = "Carol", body = "hi", timestamp_ms = 8000 }, 50)

assert(storage.totalUnread(d) == 3)
assert(storage.markThreadRead(d, "Group A") == true)
assert(storage.totalUnread(d) == 1)
assert(storage.markThreadUnread(d, "Group A") == true)
assert(storage.totalUnread(d) == 2)

-- Ignore Group A: zeroes unread and blocks new notifications
assert(storage.toggleIgnoreThread(d, "Group A", true) == true)
assert(storage.totalUnread(d) == 1)
local _, addedIgnored = storage.ingestNotification(d, { summary = "Group A", body = "m3", timestamp_ms = 12000 }, 50)
assert(addedIgnored == false)

-- Unignore allows future messages again
assert(storage.toggleIgnoreThread(d, "Group A", false) == true)
local _, addedAgain = storage.ingestNotification(d, { summary = "Group A", body = "m4", timestamp_ms = 16000 }, 50)
assert(addedAgain == true)

-- Delete single message updates preview; deleting thread removes it
local msgId = d.threads[1].messages[1].id
assert(storage.deleteMessage(d, "Group A", msgId) == true)
assert(#d.threads[1].messages == 2)
assert(storage.deleteThread(d, "Group A") == true)
assert(#d.threads == 1)
assert(d.threads[1].id == "Carol")

-- Clear all removes threads but preserves ignored map
storage.toggleIgnoreThread(d, "Spam", true)
storage.clearAll(d)
assert(#d.threads == 0)
assert(d.ignored["Spam"] == true)
print("OK")
""")
        self.assertEqual(out, "OK")


if __name__ == "__main__":
    unittest.main()
