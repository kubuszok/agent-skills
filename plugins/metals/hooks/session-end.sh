#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# SessionEnd hook: stop the Metals instance of THIS workspace (worktree).
#
# The harness kills the session's MCP processes (metals-mcp), and Metals
# stops when its stdin closes, so normally nothing is left. As a safety
# net this hook also kills, scoped to $CLAUDE_PROJECT_DIR only:
#   - metals-mcp processes started with `--workspace <this dir>` (the
#     Metals language server runs in-process in metals-mcp), and
#   - bare `metals` LSP servers whose working directory is this dir.
#
# Bloop is a shared per-user build server (one per user, not per
# worktree), so it is NOT stopped by default; set
# METALS_AGENT_SHUTDOWN_BLOOP=1 to also run `bloop exit`.
# Never blocks: exit 0 always.
# ─────────────────────────────────────────────────────────────
set -uo pipefail

WORKSPACE="${CLAUDE_PROJECT_DIR:-$PWD}"
WS_REAL="$(cd "$WORKSPACE" 2>/dev/null && pwd -P)" || WS_REAL="$WORKSPACE"

log() { echo "[metals] $*" >&2; }

found=""

# 1. metals-mcp processes bound to this workspace via --workspace.
for p in $(pgrep -f 'McpMain|metals-mcp' 2>/dev/null); do
  args="$(ps -o args= -p "$p" 2>/dev/null || true)"
  case "$args" in
    *"--workspace $WS_REAL"* | *"--workspace=$WS_REAL"*) found="$found $p" ;;
  esac
done

# 2. Bare `metals` LSP servers (scala.meta.metals.Main) with cwd = this workspace.
for p in $(pgrep -f 'scala\.meta\.metals\.Main' 2>/dev/null); do
  cwd=""
  if [ -e "/proc/$p/cwd" ]; then
    cwd="$(readlink "/proc/$p/cwd" 2>/dev/null || true)"
  elif command -v lsof >/dev/null 2>&1; then
    cwd="$(lsof -a -p "$p" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1)"
  fi
  [ "$cwd" = "$WS_REAL" ] && found="$found $p"
done

if [ -n "$found" ]; then
  log "stopping Metals for $WS_REAL (pids:$found)"
  # shellcheck disable=SC2086
  kill $found 2>/dev/null || true
  sleep 1
  # shellcheck disable=SC2086
  kill -9 $found 2>/dev/null || true
else
  log "no Metals process left for $WS_REAL"
fi

if [ "${METALS_AGENT_SHUTDOWN_BLOOP:-0}" = "1" ] && command -v bloop >/dev/null 2>&1; then
  log "METALS_AGENT_SHUTDOWN_BLOOP=1: running 'bloop exit' (shared per-user Bloop server)"
  bloop exit >/dev/null 2>&1 || true
fi

exit 0
