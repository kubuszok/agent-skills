#!/usr/bin/env bash
# Shared helpers for the sbt plugin's hooks. Sourced, never executed.
# Everything here is best-effort and works on stock macOS (no coreutils) and Linux.

sbt_log() { echo "[sbt] $*" >&2; }

# run_with_timeout SECONDS CMD...: like coreutils `timeout`, which stock macOS lacks.
# Returns the command's status, or 124 when it was killed.
run_with_timeout() {
  local secs="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$secs" "$@"
    return $?
  fi
  "$@" &
  local pid=$!
  (
    sleep "$secs"
    kill -TERM "$pid" 2>/dev/null
    sleep 5
    kill -KILL "$pid" 2>/dev/null
  ) >/dev/null 2>&1 &
  local watchdog=$!
  wait "$pid" 2>/dev/null
  local st=$?
  kill "$watchdog" 2>/dev/null
  wait "$watchdog" 2>/dev/null
  [ "$st" -ge 128 ] && return 124
  return "$st"
}

# PIDs of sbt server/launcher JVMs. sbt 1.x and 2.x servers started by the client run as
# `java ... -jar .../sbt-launch.jar --detach-stdio`; older launchers show xsbt.boot.Boot / sbt.xMain.
sbt_server_pids() {
  pgrep -f 'sbt-launch[^ ]*\.jar|xsbt\.boot\.Boot|sbt\.xMain' 2>/dev/null || true
}

# Working directory of a PID, or empty when it cannot be determined.
pid_cwd() {
  local p="$1"
  if [ -e "/proc/$p/cwd" ]; then
    readlink "/proc/$p/cwd" 2>/dev/null || true
  elif command -v lsof >/dev/null 2>&1; then
    lsof -a -p "$p" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1
  fi
}

# Resident memory of a PID in MB.
pid_rss_mb() {
  local kb
  kb="$(ps -o rss= -p "$1" 2>/dev/null | tr -d ' ')"
  [ -n "$kb" ] && echo $((kb / 1024)) || echo 0
}

# Linux reports a deleted cwd as "<path> (deleted)".
strip_deleted() { echo "${1% (deleted)}"; }

# A server is orphaned when its cwd is known and that directory no longer exists
# (its worktree or scratch clone was removed). Nobody can use such a server.
is_orphan_cwd() {
  local c="$1"
  [ -n "$c" ] || return 1
  case "$c" in *" (deleted)") return 0 ;; esac
  [ ! -d "$c" ]
}
