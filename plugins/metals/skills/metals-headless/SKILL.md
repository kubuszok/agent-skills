---
name: metals-headless
description: >-
  Running Scala Metals headless (no editor) for coding agents: what Metals needs (Java, Coursier), how to
  install the `metals` launcher and the standalone `metals-mcp` MCP server with Coursier (`cs install metals`,
  `cs install metals-mcp`, or `coursier bootstrap org.scalameta:metals_2.13:<version>`), how to run them
  standalone (`metals-mcp --workspace <dir> --transport stdio|http`, LSP over stdio), how Metals keys servers
  per workspace directory (so every git worktree/subagent session gets its own instance, sharing only the
  global cache and the per-user Bloop server), and how to shut a workspace's Metals down. Covers the SessionStart
  and SessionEnd hooks the `metals` plugin installs. Use when setting up or debugging Metals without an editor,
  in CI, in agent sessions, or across git worktrees of an sbt/Scala project.
license: Apache-2.0
metadata:
  library: metals
  library-version: "1.6.9"
---

# Metals headless (standalone, no editor)

This skill describes Metals **1.6.9** (latest stable line; a 2.0.0-RC1 also exists - override
`METALS_VERSION` to try it). Check `metals --version` / `metals-mcp --version`; if it differs, consult the
versioned docs at <https://scalameta.org/metals/docs/> (e.g. `docs/integrations/new-editor`,
`docs/features/mcp`, `docs/build-tools/sbt`).

Metals is a language server: a single JVM process per **workspace directory** that speaks LSP over stdio to
one client, and speaks BSP to a build server (Bloop by default) to compile. "Headless" means an agent harness
runs that process for you - either as an LSP client over stdio, or through the standalone MCP server
(`metals-mcp`) which embeds Metals and exposes MCP tools.

## Requirements

- **Java**: JDK 11+ for Metals 1.6.x (17 or 21 recommended; Bloop needs JDK 17+ for JUnit 5 test discovery).
  `JAVA_HOME` set, or `java` on `PATH`. OpenJDK/Oracle; OpenJ9 is not supported.
- **Coursier** (`cs`/`coursier`) for installation and for downloading Bloop and dependencies.
- macOS, Linux or Windows. Scala 2.11-2.13 and 3.3.4+ projects are supported.
- For sbt projects nothing else is needed: Metals downloads a pinned Bloop itself and imports the build
  automatically on first use (runs `sbt bloopInstall` under the hood). sbt >= 1.4.1 can also be used directly
  as the BSP server via `.bsp/sbt.json`.

## Installing with Coursier

```bash
cs install metals:1.6.9          # the LSP server launcher (org.scalameta:metals_2.13)
cs install metals-mcp:1.6.9      # the standalone MCP server (org.scalameta:metals-mcp_2.13), since 1.6.6
cs install bloop                 # optional; Metals starts Bloop itself, this is only for `bloop exit` etc.
```

`cs install` puts the launchers in Coursier's bin dir (`cs install --env` prints the `PATH` export). To pin a
specific directory instead: `cs install --install-dir "$DIR" metals:1.6.9 metals-mcp:1.6.9`.

Alternative for a raw launcher without the app registry:
`coursier bootstrap org.scalameta:metals_2.13:1.6.9 -o metals -f` (add `--java-opt -Xss4m --java-opt -Xms100m`
and the `--add-opens`/`--add-exports` jdk.compiler options from the `cs install metals` app descriptor for
JDK 17+).

The `metals` launcher itself only supports `-v/--version` and `--list-settings`; run without arguments it
starts the LSP server on stdio and blocks. There is **no CLI shutdown flag** - a server is stopped by the LSP
`shutdown` request + `exit` notification from its client, or when its stdin closes.

## Running headless

Standalone MCP server (the recommended way for agents):

```bash
metals-mcp --workspace /path/to/project --transport stdio    # for MCP clients over stdio (since 1.6.7)
metals-mcp --workspace /path/to/project                       # HTTP: endpoint http://localhost:<port>/mcp, port auto-assigned
metals-mcp --workspace /path/to/project --port 8080 --transport http
metals-mcp --workspace /path/to/project --client claude      # prints the MCP client config snippet
metals-mcp --workspace /path/to/project --java-home /path/to/jdk   # any user-config key as --kebab-case [value]
```

`--workspace` is required and must be a directory. The HTTP port is also recorded in `.metals/mcp.json` and
`.metals/metals.log` (`Metals MCP server started on port: <port>`). With `--transport stdio`, Metals stops
when stdin closes (fixed in #8974), so the harness killing the MCP process also stops Metals.

LSP over stdio (when the harness speaks LSP, e.g. a custom editor integration):

```bash
coursier bootstrap org.scalameta:metals_2.13:1.6.9 -o metals -f
./metals    # JSON-RPC over stdin/stdout; before a client connects, logs go to the global log
```

Global log locations: `~/Library/Caches/org.scalameta.metals/global.log` (macOS),
`$XDG_CACHE_HOME/org.scalameta.metals/global.log` (Linux); after a client connects, per-workspace
`.metals/metals.log`.

## One Metals instance per workspace directory (worktrees, subagents)

- Metals keys everything off the workspace directory: per-workspace state lives in `<workspace>/.metals/`
  (logs, `mcp.json`, readonly sources); only the global cache dir is shared. **Each `git worktree` is a
  separate directory, so it gets its own independent Metals server** - run `metals-mcp --workspace
  <worktree>` (or start a session there) per worktree/subagent. Concurrent Metals servers in the *same*
  directory are also supported (H2 `AUTO_SERVER=TRUE` shares the DB over a local TCP port by default).
- The `metals` plugin automates this: its `.mcp.json` declares
  `metals-mcp --workspace ${CLAUDE_PROJECT_DIR} --transport stdio` (via `scripts/metals-mcp.sh`, which resolves the
  pinned binary), so **every harness session in a worktree spawns its own metals-mcp process, hence its own
  Metals instance for that worktree**; the `SessionStart` hook installs `metals`/`metals-mcp` with Coursier at
  the pinned version (`METALS_VERSION`, default 1.6.9) into `~/.local/share/metals-agent/<version>/bin`
  (`METALS_INSTALL_DIR`) and puts it on `PATH` via `$CLAUDE_ENV_FILE`; the `SessionEnd` hook kills the
  metals-mcp processes whose `--workspace` is this directory (plus any bare `metals` server with that cwd).
- Bloop is different: **one build server per user** (daemon dir `~/.bloop` / `--daemon-dir`, socket + pid +
  log there), shared by all worktrees. `bloop exit` stops it (kills compilation for every workspace), so the
  SessionEnd hook does not run it unless `METALS_AGENT_SHUTDOWN_BLOOP=1`. Use `bloop start --daemon-dir
  <dir>` if you ever need a second, isolated Bloop. Metals 1.6.6+ can also shut Bloop down itself on disconnect
  (`build-disconnect-and-shutdown` LSP command; `metals.shutdownBloopOnEditorClose` in editors).

## Worktree gotcha: portable Bloop analysis

Bloop's incremental-analysis files contain absolute paths, so a workspace checked out at a **different path**
(a git worktree) recompiles fully on first compile. Set `BLOOP_JAVA_OPTS="-Dbloop.analysis.portable=true"` (with
the usual `-Xmx`/`-Xss4m`) so analysis is stored relative to the workspace and reused across worktrees.

## Shutting down

- MCP stdio: closing stdin / killing the `metals-mcp` process stops the embedded Metals (since #8974).
- LSP: client sends `shutdown` then `exit` (Metals persists incremental compilation analysis on `shutdown` -
  without it the next start recompiles everything).
- Safety net (what the plugin's SessionEnd hook does): `pkill` the `metals-mcp` processes with
  `--workspace <dir>` and bare `metals` (`scala.meta.metals.Main`) processes whose cwd is `<dir>`.
- Bloop: `bloop exit` (per-user server; see above), or the `build-disconnect-and-shutdown` command.

## Gotchas

- First open of an sbt workspace triggers a build import prompt in editors; headless `metals-mcp`
  auto-imports when a project is detected. After changing `build.sbt`, call the MCP `import-build` tool.
- "Waiting for lock on .ivy2/.sbt.ivy.lock" (or the Coursier cache lock): two sbt processes (two worktrees,
  or Metals running `sbt bloopInstall` while you run `sbt`) resolve dependencies at the same time. Retry, or
  stagger resolution across worktrees.
- `[error] Not a valid key: metalsEnable` - an old `sbt-metals` plugin in `project/plugins.sbt`; remove it,
  Metals >= 1.4 does not need it.
- sbt 2.x builds use a separate sbt runner; Metals picks the right one automatically (`sbtScript` user config
  overrides). See the `sbt` plugin's skills for server lifecycle.
- If Metals seems stuck, read `.metals/metals.log` (workspace) and the global log; run `metals --version` to
  confirm which version is actually running.
- **Metals on sbt BSP shares the agent's sbt server.** With `.bsp/sbt.json` as the build server, Metals runs
  `sbt bsp`, a launcher JVM that attaches to (or starts) the same per-checkout sbt server the agent drives with
  `sbt --client`. The agent's `sbt --client shutdown` then disconnects Metals, and a long agent task queues
  Metals' compiles. In one sbt 2.0.x setup, a BSP launcher in the same server directory as scripted thin-client
  runs left those clients waiting for 48 minutes. When the agent drives sbt heavily, keep Metals on its default
  Bloop import, or give scripted sbt runs their own `SBT_GLOBAL_SERVER_DIR` (see the `sbt` plugin).
- **Cold build connection versus a startup timeout.** A cold sbt 2 BSP connection took 60-120 s on a large
  build; the Metals 2.0 milestone standalone server gave up after a fixed 2-minute wait and exited. If
  `metals-mcp` exits during startup on a big build, start it again once the build server is warm, instead of in
  a tight restart loop.
- **One Scala version at a time.** For a cross-built project Metals imports one build target per module (the
  one the build selects for the IDE). Check the other Scala version with `sbt --client`, not through MCP.
- **Do not start an HTTP `metals-mcp` from an agent's shell.** Some harnesses kill the process tree of a tool
  call when it returns, so a server started with `&`/`nohup` dies with it. Let the harness own it (the plugin's
  stdio `.mcp.json`), or start it from a service manager.
- **SessionEnd hooks are short.** Claude Code gives SessionEnd hooks 1.5 s unless the hook sets a `timeout`;
  the plugin's `hooks.json` sets one so the cleanup is not cut off.

## Links

- New-editor / headless LSP integration: <https://scalameta.org/metals/docs/integrations/new-editor/>
- MCP (tools, transports, config): <https://scalameta.org/metals/docs/features/mcp/>
- sbt build import: <https://scalameta.org/metals/docs/build-tools/sbt/>
- User configuration keys (usable as `metals-mcp --<kebab-key> value`): <https://scalameta.org/metals/docs/editors/user-configuration/>
- Bloop server lifecycle: <https://scalacenter.github.io/bloop/docs/server-reference/>
- Coursier install: <https://get-coursier.io/docs/cli-install>
