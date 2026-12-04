#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# SessionStart hook: make sure `metals` and `metals-mcp` (the standalone
# MCP server) are installed at the pinned version and on PATH.
#
# - Skips non-Scala workspaces silently (no build.sbt/build.sc/
#   project/build.properties/.bsp/.metals/.bloop in the project dir).
# - Uses metals/metals-mcp already on PATH at the pinned version.
# - Otherwise reuses the copy installed by an earlier session in
#   $METALS_INSTALL_DIR (default ~/.local/share/metals-agent/<version>/bin)
#   and adds it to PATH via $CLAUDE_ENV_FILE when the harness provides one.
# - Otherwise installs both with Coursier (`cs`) from Maven Central.
# - Never blocks a session: every failure is a warning on stderr, exit 0.
#
# Each session (each worktree/subagent session has its own project dir)
# then gets its own Metals instance through the `metals` MCP server in
# .mcp.json, which runs `metals-mcp --workspace <this project dir>`.
# ─────────────────────────────────────────────────────────────
set -uo pipefail

METALS_VERSION="${METALS_VERSION:-1.6.9}"
INSTALL_DIR="${METALS_INSTALL_DIR:-$HOME/.local/share/metals-agent/$METALS_VERSION/bin}"
WORKSPACE="${CLAUDE_PROJECT_DIR:-$PWD}"

warn() { echo "[metals] WARNING: $*" >&2; }
# `metals --version` prints a "Checking available versions on ..." line first, so grab the first
# x.y.z-looking token instead of the second field of the first line.
version_of() { "$1" --version 2>/dev/null | grep -m1 -oE '[0-9]+(\.[0-9]+)+(-[A-Za-z0-9.]+)?'; }

put_on_path() {
  if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
    echo "export PATH=\"$INSTALL_DIR:\$PATH\"" >> "$CLAUDE_ENV_FILE"
  fi
}

is_scala_workspace() {
  [ -f "$WORKSPACE/build.sbt" ] || [ -f "$WORKSPACE/build.sc" ] ||
    [ -f "$WORKSPACE/project/build.properties" ] ||
    [ -d "$WORKSPACE/.bsp" ] || [ -d "$WORKSPACE/.metals" ] || [ -d "$WORKSPACE/.bloop" ]
}

[ -d "$WORKSPACE" ] || exit 0
is_scala_workspace || exit 0

if ! command -v java >/dev/null 2>&1 && [ -z "${JAVA_HOME:-}" ]; then
  warn "no java on PATH and JAVA_HOME is unset; Metals needs a JDK (17+ recommended, 11 minimum for 1.6.x)."
fi

have() { command -v "$1" >/dev/null 2>&1 && [ "$(version_of "$1")" = "$METALS_VERSION" ]; }

# 1. Already on PATH at the pinned version.
if have metals && have metals-mcp; then
  exit 0
fi

# 2. Installed by an earlier session.
if [ -x "$INSTALL_DIR/metals" ] && [ -x "$INSTALL_DIR/metals-mcp" ] &&
  [ "$(version_of "$INSTALL_DIR/metals")" = "$METALS_VERSION" ] &&
  [ "$(version_of "$INSTALL_DIR/metals-mcp")" = "$METALS_VERSION" ]; then
  put_on_path
  exit 0
fi

# 3. Install with Coursier.
CS="$(command -v cs || command -v coursier || true)"
if [ -z "$CS" ]; then
  warn "Coursier (cs) is not on PATH, so metals $METALS_VERSION cannot be installed."
  warn "Install it from https://get-coursier.io/docs/cli-installation and restart the session."
  warn "The metals MCP server will fall back to 'cs launch' only if cs exists, so without cs no Metals MCP."
  exit 0
fi

mkdir -p "$INSTALL_DIR" 2>/dev/null || {
  warn "cannot create $INSTALL_DIR; metals will not be installed."
  exit 0
}
LOG="$INSTALL_DIR/../install.log"

echo "[metals] Installing metals and metals-mcp $METALS_VERSION with Coursier..." >&2
: > "$LOG"
if "$CS" install --install-dir "$INSTALL_DIR" --force "metals:$METALS_VERSION" "metals-mcp:$METALS_VERSION" >> "$LOG" 2>&1 &&
  [ "$(version_of "$INSTALL_DIR/metals")" = "$METALS_VERSION" ] &&
  [ "$(version_of "$INSTALL_DIR/metals-mcp")" = "$METALS_VERSION" ]; then
  put_on_path
else
  warn "installing metals $METALS_VERSION failed; scripts/metals-mcp.sh will fall back to 'cs launch'. Log: $LOG"
  grep -v -e '^[[:space:]]*at ' -e '^WARNING' "$LOG" 2>/dev/null | tail -n 3 | sed 's/^/[metals]   /' >&2
fi
exit 0
