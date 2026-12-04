---
name: sbt-gotchas
description: >-
  Workarounds for known sbt issues, each with symptom, cause and fix: "Waiting for lock on .ivy2/.sbt.ivy.lock"
  or the Coursier cache lock when two sbt servers (git worktrees, or Metals running `sbt bloopInstall` while the
  agent runs sbt) resolve at once; stale project/target/active.json after a killed server; TCP server mode
  (serverConnectionType := Tcp) - RCE fixed in sbt 1.12.15 / 2.0.6, keep the domain-socket default; sbt 1.x
  server flags autoStartServer / -Dsbt.server.autostart / -Dsbt.server.forcestart; Linux "permission denied" on
  the boot socket in batch builds (sbt/sbt#10141); old sbt-metals causing "Not a valid key: metalsEnable";
  full recompile in a fresh git worktree (Bloop analysis paths - -Dbloop.analysis.portable=true); sbt 2.x vs
  1.x plugin/DSL differences. Use when an sbt command hangs or fails with a lock/server error, or misbehaves in
  a worktree.
license: Apache-2.0
metadata:
  library: sbt
  library-version: "2.1.2"
---

# sbt gotchas and workarounds

Collected from the sbt and Metals docs and issue trackers; describes the sbt **2.1.x** line and 1.x where
noted. Check the workspace's `sbt.version` in `project/build.properties` first - most surprises come from the
build using a different sbt than the agent assumes.

## Lock contention: "Waiting for lock on .ivy2/.sbt.ivy.lock" (or the Coursier cache lock)

- **Symptom**: an sbt command (or Metals' build import) hangs for a long time on a lock message, typically
  when several worktrees build at the same time, or Metals runs `sbt bloopInstall` in a separate process while
  the agent runs `sbt` in the same project.
- **Cause**: dependency resolution locks the shared `~/.ivy2` / Coursier cache; two sbt processes resolving
  concurrently serialize on it.
- **Fix**: retry the command after the other one finishes; stagger dependency-changing builds across
  worktrees; avoid running `sbt` and a Metals import in the same directory at the same time. With the `sbt`
  plugin both live in their own worktree server, so this mostly happens when two *worktrees* resolve the
  same new dependency simultaneously.

## Stale server: "server was not detected" / connection refused with a port file present

- **Symptom**: `project/target/active.json` exists but `sbt --client ...` (1.x) cannot connect; or 2.x seems to
  start a fresh server although one "should" be running.
- **Cause**: the server JVM was killed (crash, `kill`, machine sleep) and left the port file behind.
- **Fix**: delete `project/target/active.json` (and any stale socket under `~/.sbt/<version>/server/`) and run
  plain `sbt <cmd>` (2.x) or `sbt <cmd>` once to start the 1.x server, then use the client again. The `sbt`
  plugin's SessionEnd hook does exactly this cleanup path when it finds the port file after a failed shutdown.

## Never enable TCP server mode: `serverConnectionType := Tcp`

- **Symptom/risk**: sbt server over TCP exposes a network API; a remote-code-execution vulnerability in TCP mode
  was fixed in **sbt 1.12.15 and 2.0.6**.
- **Fix**: keep the default domain-socket/named-pipe mode (`serverConnectionType := ConnectionType.Local`); if
  TCP was configured, remove it and upgrade past the patched versions.

## sbt 1.x server control flags

- `autoStartServer := false` (setting, since 1.1.1) or `-Dsbt.server.autostart=false` (JVM flag): no server is
  started - every `sbt` run is a fresh JVM (slow for agents; avoid).
- `-Dsbt.server.forcestart=true`: force-start a server in non-interactive runs when the boot socket is
  unavailable - the documented fallback for batch builds on locked-down Linux (see below).
- `sbt --client <cmd>` only works while a server is up; start one with any plain `sbt <cmd>` first.

## Linux: "permission denied" creating the boot domain socket in batch builds

- **Symptom**: on Linux, a one-shot `sbt <task>` in a workspace where the process may not create a local
  Unix-domain listening socket misreports an active server and aborts (sbt/sbt#10141).
- **Fix**: run with `-Dsbt.server.forcestart=true`, or ensure the server directory
  (`~/.sbt/<version>/server/...`) is writable; batch builds can also proceed without the boot socket.

## Metals: "[error] Not a valid key: metalsEnable"

- **Symptom**: build import fails with `Not a valid key: metalsEnable (similar: scalafixEnabled)`.
- **Cause**: an old `sbt-metals` plugin in `project/plugins.sbt`.
- **Fix**: remove `sbt-metals` from the build; Metals >= 1.4 (incl. 1.6.x/2.0) needs no sbt-side plugin - it
  imports via Bloop (`sbt bloopInstall`) or the built-in BSP (`.bsp/sbt.json`, sbt >= 1.4.1).

## Fresh git worktree recompiles everything

- **Symptom**: first compile in a new `git worktree` is a full compile although nothing changed.
- **Cause**: Bloop's incremental-analysis files store absolute paths; the worktree lives at a different path.
- **Fix**: `export BLOOP_JAVA_OPTS="-Dbloop.analysis.portable=true -Xmx4g -Xss4m"` so analysis is stored
  relative to the workspace and reused across worktrees. Same for sbt's own `target/` - it is per-worktree
  by design (and that is what gives each worktree its own sbt server port file).

## sbt 2.x vs 1.x in the same repo

- **Symptom**: `build.sbt` or a plugin fails with Scala 3 syntax errors (or vice versa) after switching
  branches/worktrees.
- **Cause**: `project/build.properties` pins the sbt version per directory; sbt 2.x metabuilds (build.sbt,
  plugins) are Scala 3 and plugins must be published for 2.x (`_3` / sbt 2.x artifacts), while 1.x uses
  Scala 2.12/2.13 plugin artifacts. The installed `sbt` runner handles both.
- **Fix**: check `sbt.version`; use the matching plugin version; expect the server to restart when you switch
  between worktrees with different sbt versions (separate servers per directory).

## Links

- sbt server docs (1.x): <https://www.scala-sbt.org/1.x/docs/sbt-server.html>
- The Book of sbt 2.x: <https://www.scala-sbt.org/2.x/docs/en/guide/sbt-components.html>, changes
  <https://www.scala-sbt.org/2.x/docs/en/changes/sbt-2.0-change-summary.html>
- Metals sbt troubleshooting (locks, sbt-metals): <https://scalameta.org/metals/docs/build-tools/sbt/>
- Bloop portable analysis: <https://scalacenter.github.io/bloop/docs/server-reference/>
