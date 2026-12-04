#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# Launcher for the standalone Metals MCP server, used as the
# `command` of the `metals` MCP server declared in .mcp.json.
#
# Resolves metals-mcp at the pinned version, in order:
#   1. on PATH (manual install or an earlier SessionStart hook),
#   2. in $METALS_INSTALL_DIR (where hooks/session-start.sh installs it),
#   3. via `cs launch` of the pinned Maven artifact (needs Coursier).
# Anything not at the pinned version is ignored, so METALS_VERSION
# can be overridden to try a different line (e.g. 2.0.0-RC1).
# ─────────────────────────────────────────────────────────────
set -uo pipefail

METALS_VERSION="${METALS_VERSION:-1.6.9}"
INSTALL_DIR="${METALS_INSTALL_DIR:-$HOME/.local/share/metals-agent/$METALS_VERSION/bin}"

version_of() { "$1" --version 2>/dev/null | grep -m1 -oE '[0-9]+(\.[0-9]+)+(-[A-Za-z0-9.]+)?'; }

if command -v metals-mcp >/dev/null 2>&1 && [ "$(version_of metals-mcp)" = "$METALS_VERSION" ]; then
  exec metals-mcp "$@"
fi

if [ -x "$INSTALL_DIR/metals-mcp" ] && [ "$(version_of "$INSTALL_DIR/metals-mcp")" = "$METALS_VERSION" ]; then
  exec "$INSTALL_DIR/metals-mcp" "$@"
fi

CS="$(command -v cs || command -v coursier || true)"
if [ -n "$CS" ]; then
  exec "$CS" launch "org.scalameta:metals-mcp_2.13:$METALS_VERSION" -- "$@"
fi

echo "[metals] metals-mcp $METALS_VERSION is not installed and Coursier (cs) is not on PATH." >&2
echo "[metals] Install it with: cs install metals-mcp:$METALS_VERSION   (or restart the session so the SessionStart hook runs)" >&2
exit 1
