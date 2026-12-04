---
name: sbt-server
description: >-
  How a coding agent should run sbt in a project through the sbt server instead of one-shot JVMs: sbt 2.x is
  client-server by default (the `sbt` runner script delegates to sbtn, a GraalVM native thin client, and the
  server daemon starts on first use and is reused by every `sbt <cmd>`; `sbt shutdown` ends it), while sbt 1.x
  needs the server started once (any `sbt` invocation does, autoStartServer default) and then `sbt --client
  <cmd>` for every later command. Covers server discovery (port file project/target/active.json, domain socket
  under ~/.sbt/<version>/server/<hash>/sock, TCP mode via serverConnectionType), `exit` vs `shutdown`, per-worktree
  servers (each git worktree directory gets its own server), JVM options (.jvmopts/.sbtopts/SBT_OPTS/JAVA_OPTS),
  BSP (.bsp/sbt.json) for Metals, and the SessionEnd hook that shuts the workspace's server down. Use whenever
  running compile/test/package or any sbt command in a Scala build, or when a stray sbt process must be found
  or stopped.
license: Apache-2.0
metadata:
  library: sbt
  library-version: "2.1.2"
---

# sbt server lifecycle for agents

This skill describes the sbt **2.1.x** line and contrasts it with 1.x. The mode is decided by
`project/build.properties` (`sbt.version=...`) in the workspace, **not** by the installed runner - the sbt
runner script can run any version. Check the workspace's `sbt.version`; if it is 1.x, follow the 1.x rules below.
Docs: 1.x server <https://www.scala-sbt.org/1.x/docs/sbt-server.html>, 2.x "The Book of sbt"
<https://www.scala-sbt.org/2.x/docs/en/reference/sbt.html> and
<https://www.scala-sbt.org/2.x/docs/en/guide/sbt-components.html>.

## The pieces

- **sbt runner**: the `sbt` shell script on `PATH` (`sbt.bat` on Windows). It can run any sbt version.
- **sbt launcher**: the jar the runner boots; picks the version from `project/build.properties`.
- **sbt server**: the actual build tool, a long-running daemon JVM per project directory. Accepts commands
  from sbtn, the network API, or its own shell.
- **sbtn / thin client**: a GraalVM native client. In sbt **2.x the runner calls it automatically** (client
  mode by default); in 1.x you invoke it explicitly with `sbt --client`.

## sbt 2.x (sbt.version >= 2.0.0): server approach out of the box

```bash
sbt compile        # runner detects sbt 2.x -> runs in client mode via sbtn; starts the server daemon on
                   # first use, then reuses it for every later invocation in this directory
sbt test
sbt shutdown       # the built-in `shutdown` command: terminates the server for this build
```

- Plain `sbt <cmd>` **is** the client: no flags needed. The server stays up between invocations, so repeated
  commands are fast and share one JVM (one classloader, one dependency resolution).
- `sbt shutdown` ends the session's server. (`exit`/`quit` only disconnect a shell; `shutdown` terminates the
  server.)
- `sbt --client <cmd>` also works in 2.x (forces the sbtn thin client explicitly).

## sbt 1.x (sbt.version 1.x): `--client` against a running server

```bash
sbt compile            # starts the server (autoStartServer defaults to true since 1.1.1) and leaves it
                       # running in the background when the batch command finishes
sbt --client compile   # every later command: thin client, reuses the running server - fast
sbt --client shutdown  # terminate the server (the `shutdown` command exists in the 1.x shell too)
```

- Server discovery: the **port file** `project/target/active.json` in the build directory. Domain-socket mode
  (default since 1.1.x) points at `local:///~/.sbt/1.0/server/<hash>/sock`; TCP mode (`serverConnectionType :=
  Tcp`) uses a port + token. `sbt --client` reads the port file from the current directory.
- If no server is running, `sbt --client` fails with "server was not detected" - run plain `sbt <cmd>` once
  first. `-Dsbt.server.forcestart=true` is the non-interactive fallback that force-starts a server.
- Disable the server entirely with `autoStartServer := false` or `-Dsbt.server.autostart=false` (then every
  invocation is a fresh JVM).

## Worktrees and subagents: one server per directory

- The port file lives in `<build>/project/target/active.json` and the socket hash is per build directory, so
  **each git worktree of the same repository gets its own independent sbt server**. Start a session in the
  worktree and use sbt there; do not try to share one server across worktrees.
- The `sbt` plugin's `SessionEnd` hook shuts the workspace's server down automatically (`sbt shutdown` on 2.x,
  `sbt --client shutdown` on 1.x, then a cwd-scoped kill fallback) - this is what prevents subagent sessions
  from leaking sbt JVMs. Its `SessionStart` hook prints which mode applies.
- Concurrent servers on different worktrees are fine, but dependency *resolution* takes a lock on the shared
  `~/.ivy2`/Coursier cache - see `sbt-gotchas` for the "Waiting for lock" symptom.

## Practical rules for agents

- Always go through the server (plain `sbt <cmd>` on 2.x, `sbt --client <cmd>` on 1.x). Never start parallel
  one-shot sbt JVMs in the same directory - they fight over the build and the lock files.
- Set memory via `.jvmopts` / `.sbtopts` in the project, or `SBT_OPTS` / `JAVA_OPTS` env (the runner respects
  them); `SBT_OPTS="-Xmx4g"` is the usual lever for agents.
- Batch form for scripts: `sbt "compile" "test"` or `sbt compile test`. Interactive shell only when needed.
- sbt 2.x metabuild (build.sbt DSL, plugins) is Scala 3 - plugins must be published for sbt 2.x; on 1.x use the
  1.x-published line. Mixed 1.x/2.x in the same repo is decided per `project/build.properties`.
- Metals/BSP: sbt >= 1.4.1 speaks BSP; `metals.generate-bsp-config` writes `.bsp/sbt.json`, and Metals can use
  the sbt build server directly ("Connect to build server") or the default Bloop (`sbt bloopInstall`). Either
  way Metals runs its own sbt process - coordinate resolution-heavy moments (see gotchas).

## Links

- 2.x reference, `sbt` command incl. `shutdown`: <https://www.scala-sbt.org/2.x/docs/en/reference/sbt.html>
- 2.x change summary (client-server by default, sbtn): <https://www.scala-sbt.org/2.x/docs/en/changes/sbt-2.0-change-summary.html>
- sbt components (runner/launcher/server/sbtn): <https://www.scala-sbt.org/2.x/docs/en/guide/sbt-components.html>
- 1.x server (port file, `--client`, autostart): <https://www.scala-sbt.org/1.x/docs/sbt-server.html>
