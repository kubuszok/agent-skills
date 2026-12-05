#!/usr/bin/env python3
"""PreToolUse guard: keeps agents on the sbt practices from the sbt-server / sbt-gotchas skills.

Reads the hook payload on stdin. Exit 0 lets the call through; exit 2 blocks it, and the text on stderr is
shown to the model, so every refusal names what to run instead. Each rule is a mistake agents kept repeating
although a skill or a brief stated the rule.

Environment:
  SBT_AGENT_MIN_FREE_MB   refuse to START a new sbt server below this much available memory (default 3072;
                          0 disables the check)
  SBT_AGENT_GUARD=0       disable the guard entirely
"""
import json
import os
import re
import shlex
import subprocess
import sys

SBT_ALLOWED_WITHOUT_CLIENT = {"--version", "-V", "--help", "-h", "--script-version", "new", "init", "--numeric-version"}
CACHE_ROOTS = re.compile(
    r"(Library/Caches/sbt|\.cache/sbt|/sbt/v2\b|/sbt/v2/(ac|cas)\b|\.ivy2\b|Library/Caches/Coursier|\.cache/coursier|\.sbt/boot)"
)


def drop_heredocs(command: str) -> str:
    """Remove comment lines and heredoc bodies: they are data, not commands."""
    out, end = [], None
    for line in command.split("\n"):
        if end is not None:
            if line.strip() == end:
                end = None
            continue
        if line.lstrip().startswith("#"):
            continue
        m = re.search(r"<<-?\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)['\"]?", line)
        if m:
            end = m.group(1)
        out.append(line)
    return "\n".join(out)


def simple_commands(command: str):
    """Split a shell command line into simple commands (lists of words), respecting quotes."""
    text = drop_heredocs(command).replace("\n", " ; ")
    text = re.sub(r"\d*>&\d+|&>>?", " ", text)  # 2>&1, &>log: redirections, not separators
    lexer = shlex.shlex(text, posix=True, punctuation_chars=";&|()")
    lexer.whitespace_split = True
    cmds, cur, skip_next = [], [], False
    try:
        for tok in lexer:
            if skip_next:
                skip_next = False
                continue
            if re.match(r"^\d*(>>?|<)$", tok):  # `> file`: drop the operator and its target
                skip_next = True
                continue
            if re.match(r"^\d*(>>?|<)\S", tok):  # `>file`, `2>/dev/null`
                continue
            if tok and set(tok) <= set(";&|()"):
                if cur:
                    cmds.append(cur)
                cur = []
            else:
                cur.append(tok)
    except ValueError:  # unbalanced quotes: fall back to whitespace words
        return [command.split()]
    if cur:
        cmds.append(cur)
    return cmds


WRAPPERS = {"timeout", "gtimeout", "nohup", "time", "exec", "env", "command", "caffeinate"}


def unwrap(words):
    """Drop env assignments and wrappers (`FOO=1 timeout 600 sbt ...` -> `sbt ...`)."""
    i = 0
    while i < len(words):
        w = words[i]
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", w):
            i += 1
        elif w in WRAPPERS:
            i += 1
            while i < len(words) and (words[i].startswith("-") or re.match(r"^\d+[smh]?$", words[i])):
                i += 1
        else:
            break
    return words[i:]


def is_sbt(word: str) -> bool:
    return os.path.basename(word) == "sbt"


def check_sbt(words, cwd):
    args = words[1:]
    if not args or args[0] in SBT_ALLOWED_WITHOUT_CLIENT:
        return None
    client = any(a in ("--client", "-client") for a in args)
    if not client:
        return ("Run sbt through this checkout's server: `sbt --client \"<task>; <next task>\"` (ONE quoted string). "
                "Bare `sbt`, `sbt -batch` and `sbt --server` start another JVM on the same target/ "
                "(on sbt 2 `-batch` still goes through sbtn, so it fixes nothing). See the sbt-server skill.")
    commands = [a for a in args if not a.startswith("-")]
    if len(commands) > 1:
        joined = "; ".join(commands)
        return (f"Pass ONE quoted string to sbt --client: `sbt --client \"{joined}\"`. Separate arguments are joined into "
                "one command line and fail with `Expected ID character` or run as arguments of the first task.")
    if commands and commands[0].strip() in ("shutdown", "exit"):
        return None
    return check_memory(cwd)


def available_mb():
    try:
        if sys.platform == "darwin":
            out = subprocess.run(["vm_stat"], capture_output=True, text=True, timeout=3).stdout
            page = int(re.search(r"page size of (\d+)", out).group(1))
            pages = sum(int(re.search(rf"{k}:\s+(\d+)", out).group(1))
                        for k in ("Pages free", "Pages inactive", "Pages speculative"))
            return pages * page // (1024 * 1024)
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("MemAvailable:"):
                    return int(line.split()[1]) // 1024
    except Exception:
        return None
    return None


def check_memory(cwd):
    """Refuse to start a NEW server (no port file in the checkout) when memory is short."""
    limit = int(os.environ.get("SBT_AGENT_MIN_FREE_MB", "3072") or 0)
    if limit <= 0 or os.path.exists(os.path.join(cwd, "project", "target", "active.json")):
        return None
    if not os.path.exists(os.path.join(cwd, "project", "build.properties")):
        return None
    avail = available_mb()
    if avail is None or avail >= limit:
        return None
    return (f"Only {avail} MB of memory is available and this command would start a new sbt server in {cwd} "
            f"(threshold SBT_AGENT_MIN_FREE_MB={limit}). Other sessions share this machine. First stop servers you no "
            "longer need (`sbt --client shutdown` in their directories; servers whose directory was deleted can be "
            "killed by PID: `ps -axo pid,rss,command | grep sbt-launch`, `lsof -a -p <pid> -d cwd`), or wait and retry.")


def check_kill(words, text):
    prog = os.path.basename(words[0])
    if prog in ("pkill", "killall"):
        return ("Pattern kills are machine-wide: they take down other sessions' sbt servers, editors' build servers and "
                "Metals. Stop a server with `sbt --client shutdown` in its directory, or kill ONE PID after checking "
                "its working directory (`lsof -a -p <pid> -d cwd`).")
    return None


def check_rm(words):
    prog = os.path.basename(words[0])
    targets = [w for w in words[1:] if not w.startswith("-")]
    if prog == "rm" and any(CACHE_ROOTS.search(t) for t in targets):
        return ("Do not delete the machine-wide sbt/Coursier/Ivy caches: every other session on this machine cold-starts "
                "or breaks (sbt 2's target/out links into the shared cas store). For a stale sbt 2 result move only "
                "the action cache aside: `mv ~/Library/Caches/sbt/v2/ac ~/Library/Caches/sbt/v2/ac.stale-$(date +%F)` "
                "(Linux: ~/.cache/sbt/v2/ac), or use a per-checkout `Global / localCacheDirectory`. See sbt-gotchas.")
    if prog == "find" and any(CACHE_ROOTS.search(t) for t in targets) and ("-delete" in words or "-exec" in words):
        return ("Pruning the shared sbt 2 cas store breaks every checkout whose target/out still links into it "
                "(NoClassDefFoundError, dangling symlinks). Use a per-checkout `Global / localCacheDirectory` instead. "
                "See sbt-gotchas.")
    return None


POLL_HINT = re.compile(r"\bsbt\b|\.log\b|\[success\]|[Pp]assed|[Tt]otal|compil")


def check_polling(text):
    """until/while loops or tail -f piped to grep, waiting for build output."""
    flat = drop_heredocs(text).replace("\n", " ")
    if not POLL_HINT.search(flat):
        return None
    loop = re.search(r"(^|[;&|({\s\"'])(until|while)\s.*?(;|\s)do(\s|$)", flat)
    if (loop and re.search(r"\b(grep|rg)\b", flat)) or re.search(r"tail\s+(-\w*[fF]|--follow)[^|]*\|\s*(grep|rg)", flat):
        return ("Do not wait for a build by polling its output for text: sbt caches compile and test results and skips "
                "unaffected work, so the text may never appear and the loop never ends. Run the command in the "
                "foreground with a timeout, or in the background and wait for the exit notification; then read the "
                "exit code and the log.")
    return None


def check_bash(command, cwd):
    reason = check_polling(command)
    if reason:
        return reason
    here = cwd
    for words in simple_commands(command):
        words = unwrap(words)
        if not words:
            continue
        if words[0] == "cd" and len(words) > 1:
            here = os.path.normpath(os.path.join(here, os.path.expanduser(words[1])))
            continue
        if is_sbt(words[0]):
            reason = check_sbt(words, here)
        elif os.path.basename(words[0]) in ("pkill", "killall"):
            reason = check_kill(words, command)
        elif os.path.basename(words[0]) in ("rm", "find"):
            reason = check_rm(words)
        if reason:
            return reason
    if re.search(r"\b(pgrep|ps)\b[^|]*\|\s*(xargs\s+(-\S+\s+)*)?kill\b", command) or re.search(r"\bkill\s+(-\S+\s+)*\$\((pgrep|ps)\b", command):
        return check_kill(["pkill"], command)
    return None


def main():
    if os.environ.get("SBT_AGENT_GUARD", "1") == "0":
        return 0
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return 0
    tool = payload.get("tool_name", "")
    data = payload.get("tool_input", {}) or {}
    cwd = payload.get("cwd") or os.getcwd()
    reason = None
    if tool == "Bash":
        reason = check_bash(data.get("command", "") or "", cwd)
    elif tool == "Monitor":
        reason = check_polling(json.dumps(data))
    if reason:
        print(reason, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
