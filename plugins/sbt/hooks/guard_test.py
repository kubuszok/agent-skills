#!/usr/bin/env python3
"""Cases for guard.py: `python3 plugins/sbt/hooks/guard_test.py`."""
import os
import sys
import tempfile

os.environ["SBT_AGENT_MIN_FREE_MB"] = "0"  # memory gate tested separately below
sys.path.insert(0, os.path.dirname(__file__))
import guard  # noqa: E402

CWD = "/tmp"

BLOCK = [
    "sbt compile",
    "sbt test",
    "cd ../core && sbt 'core/test'",
    "sbt -batch 'core/test'",
    "sbt --batch compile",
    "sbt --server testFull",
    "JAVA_HOME=/x sbt --server=false test",
    "timeout 600 sbt testFull",
    "/opt/homebrew/bin/sbt compile",
    'sbt --client "compile" "test"',
    "sbt --client compile test",
    "pkill -f sbt-launch",
    "pkill java",
    "killall -9 java",
    "pgrep -f sbt | xargs kill -9",
    "kill -9 $(pgrep -f sbt-launch)",
    "rm -rf ~/Library/Caches/sbt",
    "rm -rf ~/Library/Caches/sbt/v2/cas",
    "rm -rf $HOME/.cache/sbt/v2",
    "rm -rf ~/.ivy2",
    "rm -rf ~/Library/Caches/Coursier",
    "find ~/Library/Caches/sbt/v2/cas -type f -mtime +7 -delete",
    "until grep -q 'Passed' sbt.log; do sleep 10; done",
    "while ! grep -q '[success]' out.log; do sleep 5; done",
    "tail -f build.log | grep -m1 success",
]

PASS = [
    'sbt --client "compile; test"',
    "sbt --client compile",
    "sbt --client 'core/testOnly *FooSpec'",
    "sbt --client shutdown",
    "cd ../core && sbt --client 'reload; publishLocal'",
    "sbt --client \"compile; test\" 2>&1 | tee /tmp/sbt.log | tail -20",
    "sbt --version",
    "sbt --script-version",
    "sbt new scala/scala3.g8",
    "sbtn compile",
    "echo 'run sbt compile later'",
    "git commit -m 'sbt test is cached, use testFull'",
    "cat <<'EOF' > notes.md\nsbt compile\npkill java\nEOF",
    "# sbt compile\nls",
    "grep -n sbt build.sbt",
    "kill 12345",
    "mv ~/Library/Caches/sbt/v2/ac ~/Library/Caches/sbt/v2/ac.stale-2026-12-05",
    "rm -rf target/out project/target",
    "rm -rf /tmp/scratch/sbt-cache-test",
    "ps -axo pid,rss,command | grep sbt-launch",
    "lsof -a -p 123 -d cwd",
    "for f in *.log; do grep -c error $f; done",
]

fail = 0
for c in BLOCK:
    if not guard.check_bash(c, CWD):
        print(f"SHOULD BLOCK: {c!r}")
        fail += 1
for c in PASS:
    r = guard.check_bash(c, CWD)
    if r:
        print(f"SHOULD PASS: {c!r}\n  -> {r[:120]}")
        fail += 1

# Monitor tool payloads are checked for polling loops too.
if not guard.check_polling('{"command": "until grep -q DONE sbt.log; do sleep 20; done"}'):
    print("SHOULD BLOCK: Monitor polling loop")
    fail += 1

# Memory gate: only when a NEW server would start in a build directory.
with tempfile.TemporaryDirectory() as d:
    os.makedirs(os.path.join(d, "project", "target"))
    open(os.path.join(d, "project", "build.properties"), "w").write("sbt.version=2.1.2\n")
    guard.available_mb = lambda: 100
    os.environ["SBT_AGENT_MIN_FREE_MB"] = "3072"
    if not guard.check_bash("sbt --client compile", d):
        print("SHOULD BLOCK: new server with 100 MB available")
        fail += 1
    if guard.check_bash("sbt --client shutdown", d):
        print("SHOULD PASS: shutdown is always allowed")
        fail += 1
    open(os.path.join(d, "project", "target", "active.json"), "w").write("{}")
    if guard.check_bash("sbt --client compile", d):
        print("SHOULD PASS: server already running (port file present)")
        fail += 1
    os.environ["SBT_AGENT_MIN_FREE_MB"] = "0"

total = len(BLOCK) + len(PASS) + 4
print(f"{total - fail}/{total} passed")
sys.exit(1 if fail else 0)
