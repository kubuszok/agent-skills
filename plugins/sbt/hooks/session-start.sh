#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# SessionStart hook for sbt builds:
# - tells the agent which sbt version the build uses and the one
#   invocation rule (`sbt --client "a; b"`, shutdown when done);
# - lists sbt servers whose working directory no longer exists
#   (servers of removed worktrees live on for days), and with
#   SBT_AGENT_REAP_ORPHANS=1 kills them by PID;
# - shows how many sbt servers run and how much memory is free,
#   because other sessions share the machine.
# Never runs sbt itself, never blocks: exit 0 always.
# ─────────────────────────────────────────────────────────────
set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

WORKSPACE="${CLAUDE_PROJECT_DIR:-$PWD}"
BP="$WORKSPACE/project/build.properties"
[ -f "$BP" ] || exit 0

SBT_VERSION="$(sed -n 's/^[[:space:]]*sbt\.version[[:space:]]*=[[:space:]]*//p' "$BP" | head -n 1 | tr -d '[:space:]')"
[ -n "$SBT_VERSION" ] || exit 0
MAJOR="${SBT_VERSION%%.*}"

if [ "$MAJOR" -ge 2 ] 2>/dev/null; then
  mode="sbt $SBT_VERSION (2.x: the runner always goes through the sbtn thin client, --batch included)"
else
  mode="sbt $SBT_VERSION (1.x: bare 'sbt' starts a new JVM; only --client reuses the server)"
fi
echo "[sbt] $mode. Run sbt as: sbt --client \"<task>; <task>\" (ONE quoted string). After build/plugin/pin changes: 'reload'. Environment, JDK and .jvmopts changes need 'sbt --client shutdown' first. Gate with testFull, not test. Never pkill; run 'sbt --client shutdown' in every directory you built in before you finish (subagent briefs too). Skills: sbt-server, sbt-gotchas."

# Running servers, orphans, memory.
total=0
rss_total=0
orphans=""
for p in $(sbt_server_pids); do
  total=$((total + 1))
  rss_total=$((rss_total + $(pid_rss_mb "$p")))
  cwd="$(pid_cwd "$p")"
  if is_orphan_cwd "$cwd"; then
    orphans="$orphans $p:$(strip_deleted "$cwd")"
  fi
done

if [ -n "$orphans" ]; then
  if [ "${SBT_AGENT_REAP_ORPHANS:-0}" = "1" ]; then
    for entry in $orphans; do
      p="${entry%%:*}"
      echo "[sbt] killing orphaned sbt server pid $p (its directory ${entry#*:} no longer exists)"
      kill "$p" 2>/dev/null || true
    done
  else
    echo "[sbt] sbt servers whose directory no longer exists (removed worktrees; safe to stop by PID with 'kill <pid>', or set SBT_AGENT_REAP_ORPHANS=1):"
    for entry in $orphans; do echo "[sbt]   pid ${entry%%:*}  ${entry#*:}"; done
  fi
fi

mem=""
if command -v memory_pressure >/dev/null 2>&1; then
  mem="$(memory_pressure -Q 2>/dev/null | sed -n 's/.*free percentage: *//p')"
  [ -n "$mem" ] && mem="memory free: $mem"
  swap="$(sysctl -n vm.swapusage 2>/dev/null | sed -n 's/.*used = *\([^ ]*\).*/\1/p')"
  [ -n "$swap" ] && mem="$mem, swap used: $swap"
elif [ -r /proc/meminfo ]; then
  avail="$(awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo)"
  [ -n "$avail" ] && mem="memory available: ${avail} MB"
fi
if [ "$total" -gt 0 ] || [ -n "$mem" ]; then
  echo "[sbt] $total sbt server(s) running (${rss_total} MB resident)${mem:+; $mem}. Check memory before starting another JVM; other sessions share this machine."
fi
exit 0
