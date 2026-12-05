#!/usr/bin/env python3
"""SubagentStop hook: shut down the sbt servers a subagent started.

Subagents that run inside the parent session never trigger SessionEnd, and their worktree servers used to
outlive them by days. This hook reads the subagent's own transcript (`agent_transcript_path`), collects the
directories in which it ran sbt (each transcript entry records its `cwd`; `cd <dir> && sbt ...` is followed),
and runs `sbt --client shutdown` in each of them that has a running server (port file present).

The parent session's own project directory is left alone: the parent may still be using that server, and
its SessionEnd hook stops it. Never blocks the parent for long: each shutdown is bounded, exit 0 always.
"""
import json
import os
import re
import shlex
import subprocess
import sys

# sbt as the command word, possibly behind env assignments or a wrapper (`FOO=1 timeout 600 sbt ...`)
SBT_WORD = re.compile(r"^(?:[A-Za-z_]\w*=\S*\s+|(?:timeout|gtimeout)\s+\S+\s+|(?:time|nohup|exec)\s+)*(?:\S*/)?sbt(?:\s|$)")


def dirs_from_command(command: str, cwd: str):
    """The directories an sbt invocation in `command` ran in, following `cd <dir>` segments."""
    here, found = cwd, set()
    for segment in re.split(r"&&|\|\|?|;|\n", command):
        segment = segment.strip()
        m = re.match(r"^cd\s+(\S+)", segment)
        if m:
            try:
                target = shlex.split(m.group(1))[0]
            except ValueError:
                target = m.group(1)
            here = os.path.normpath(os.path.join(here, os.path.expanduser(target)))
            continue
        if SBT_WORD.search(segment):
            found.add(here)
    return found


def sbt_dirs(transcript: str):
    found = set()
    try:
        with open(transcript, errors="replace") as f:
            for line in f:
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if entry.get("type") != "assistant":
                    continue
                cwd = entry.get("cwd") or ""
                for block in (entry.get("message") or {}).get("content") or []:
                    if isinstance(block, dict) and block.get("type") == "tool_use" and block.get("name") == "Bash":
                        command = (block.get("input") or {}).get("command") or ""
                        if "sbt" in command and cwd:
                            found |= dirs_from_command(command, cwd)
    except OSError:
        pass
    return found


def main():
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return 0
    transcript = payload.get("agent_transcript_path") or ""
    if not transcript:
        return 0
    parent = os.path.realpath(os.environ.get("CLAUDE_PROJECT_DIR") or payload.get("cwd") or "")
    for d in sorted(sbt_dirs(transcript)):
        real = os.path.realpath(d)
        if real == parent or not os.path.isfile(os.path.join(real, "project", "target", "active.json")):
            continue
        print(f"[sbt] subagent finished: shutting down the sbt server in {real}", file=sys.stderr)
        try:
            subprocess.run(["sbt", "--client", "shutdown"], cwd=real, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
        except Exception:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
