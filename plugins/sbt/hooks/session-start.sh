#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# SessionStart hook: detect the sbt version of this workspace
# (project/build.properties) and tell the agent which server mode
# applies, so it uses the server instead of one-shot sbt JVMs.
# Never runs sbt itself (slow); never blocks: exit 0 always.
# ─────────────────────────────────────────────────────────────
set -uo pipefail

WORKSPACE="${CLAUDE_PROJECT_DIR:-$PWD}"
BP="$WORKSPACE/project/build.properties"
[ -f "$BP" ] || exit 0

SBT_VERSION="$(sed -n 's/^sbt\.version=//p' "$BP" | head -n 1 | tr -d '[:space:]')"
[ -n "$SBT_VERSION" ] || exit 0

MAJOR="${SBT_VERSION%%.*}"
if [ "$MAJOR" -ge 2 ] 2>/dev/null; then
  echo "[sbt] sbt $SBT_VERSION detected: client-server is the default (sbt runner delegates to the sbtn thin client; the server daemon starts on first use and is reused by every 'sbt <cmd>'). Use plain 'sbt <cmd>'; 'sbt shutdown' ends the server. The SessionEnd hook will shut this workspace's server down."
else
  echo "[sbt] sbt $SBT_VERSION detected (1.x): any 'sbt' invocation starts the server and leaves it running (port file project/target/active.json); send further commands with 'sbt --client <cmd>'. The SessionEnd hook will run 'sbt --client shutdown' for this workspace."
fi
exit 0
