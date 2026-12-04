#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# SessionEnd hook: shut down the sbt server of THIS workspace
# (worktree), so agent sessions do not leak sbt JVMs.
#
# - Only acts when a server is actually running for this build, i.e.
#   the port file project/target/active.json exists.
# - sbt 2.x (client-server by default): 'sbt shutdown' - the runner
#   delegates to the sbtn thin client, which sends the shutdown
#   command to the daemon.
# - sbt 1.x: 'sbt --client shutdown' - the thin client sends the
#   shutdown command to the running server.
# - Fallback: if the port file survives, kill the sbt server JVM
#   (sbt.xMain) whose working directory is this workspace.
# Never blocks: everything is best-effort and exit 0 always.
# ─────────────────────────────────────────────────────────────
set -uo pipefail

WORKSPACE="${CLAUDE_PROJECT_DIR:-$PWD}"
cd "$WORKSPACE" 2>/dev/null || exit 0

BP="project/build.properties"
[ -f "$BP" ] || exit 0
SBT_VERSION="$(sed -n 's/^sbt\.version=//p' "$BP" | head -n 1 | tr -d '[:space:]')"
[ -n "$SBT_VERSION" ] || exit 0

ACTIVE="project/target/active.json"
[ -f "$ACTIVE" ] || exit 0 # no server running for this build

log() { echo "[sbt] $*" >&2; }

if ! command -v sbt >/dev/null 2>&1; then
  log "sbt is not on PATH; leaving the server (if any) for $WORKSPACE running"
  exit 0
fi

MAJOR="${SBT_VERSION%%.*}"
if [ "$MAJOR" -ge 2 ] 2>/dev/null; then
  log "sbt $SBT_VERSION (2.x, client-server by default): running 'sbt shutdown' for $WORKSPACE"
  timeout 120 sbt shutdown >/dev/null 2>&1 || timeout 120 sbt --client shutdown >/dev/null 2>&1 || true
else
  log "sbt $SBT_VERSION (1.x): running 'sbt --client shutdown' for $WORKSPACE"
  timeout 120 sbt --client shutdown >/dev/null 2>&1 || true
fi

# Fallback: port file still present -> kill the server JVM of this workspace.
if [ -f "$ACTIVE" ]; then
  WS_REAL="$(pwd -P)"
  for p in $(pgrep -f 'xMain' 2>/dev/null); do
    cwd=""
    if [ -e "/proc/$p/cwd" ]; then
      cwd="$(readlink "/proc/$p/cwd" 2>/dev/null || true)"
    elif command -v lsof >/dev/null 2>&1; then
      cwd="$(lsof -a -p "$p" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1)"
    fi
    if [ "$cwd" = "$WS_REAL" ]; then
      log "port file still present; killing leftover sbt server pid $p (cwd $WS_REAL)"
      kill "$p" 2>/dev/null || true
    fi
  done
fi

exit 0
