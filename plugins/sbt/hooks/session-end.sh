#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# SessionEnd hook: stop the sbt server of THIS workspace, and the
# servers of removed worktrees under it, so sessions do not leak
# sbt JVMs.
#
# 1. Port file project/target/active.json present -> graceful
#    `sbt --client shutdown` (1.x and 2.x), bounded by a timeout
#    that works without coreutils.
# 2. A server JVM (sbt-launch.jar / xsbt.boot.Boot / sbt.xMain)
#    whose cwd is this workspace and that is still alive -> kill
#    that PID.
# 3. Server JVMs whose cwd was a directory under this workspace
#    that no longer exists (removed worktrees) -> kill those PIDs.
# Servers of other existing checkouts are never touched; no
# pattern kills. Never blocks: exit 0 always.
#
# In-process subagents do not trigger SessionEnd: their briefs must
# end with `sbt --client shutdown` in each directory they built in.
# ─────────────────────────────────────────────────────────────
set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

WORKSPACE="${CLAUDE_PROJECT_DIR:-$PWD}"
cd "$WORKSPACE" 2>/dev/null || exit 0
WS_REAL="$(pwd -P)"
[ -f project/build.properties ] || exit 0

if [ -f project/target/active.json ] && command -v sbt >/dev/null 2>&1; then
  sbt_log "shutting down the sbt server of $WS_REAL"
  run_with_timeout 90 sbt --client shutdown </dev/null >/dev/null 2>&1 || true
fi

# Give a server that accepted shutdown a moment to exit.
for _ in 1 2 3 4 5; do
  alive=""
  for p in $(sbt_server_pids); do
    [ "$(pid_cwd "$p")" = "$WS_REAL" ] && alive="$alive $p"
  done
  [ -z "$alive" ] && break
  sleep 1
done

for p in $alive; do
  sbt_log "sbt server pid $p (cwd $WS_REAL) is still running; killing it"
  kill "$p" 2>/dev/null || true
done

for p in $(sbt_server_pids); do
  cwd="$(pid_cwd "$p")"
  is_orphan_cwd "$cwd" || continue
  dir="$(strip_deleted "$cwd")"
  case "$dir" in
    "$WS_REAL"/*)
      sbt_log "killing sbt server pid $p of removed directory $dir"
      kill "$p" 2>/dev/null || true
      ;;
  esac
done

exit 0
