# `sbt` plugin

Use [sbt](https://www.scala-sbt.org/) **through its server** from coding agents (Claude Code, Codex, ...), with a
hook that shuts the workspace's server down when the session ends - so git worktrees and subagent sessions each
get a reusable server and never leak sbt JVMs.

The skills describe the sbt **2.1.x** line (2.0.0 was the first 2.x release); the 1.x behavior they contrast
with is documented too. Check `project/build.properties` (`sbt.version=...`) in the user's build - the server
mode depends on that, not on the installed runner. Pair with [`metals`](../metals) for the Scala language
server / MCP side.

Install: `/plugin install sbt@kubuszok` (Claude Code) or `codex plugin add sbt@kubuszok` (Codex). See the
[root README](../../README.md) for other harnesses.

## What it does

- **`SessionStart` hook** (`hooks/session-start.sh`): reads `project/build.properties` and prints one line
  telling the agent which mode applies - sbt 2.x: client-server by default, plain `sbt <cmd>` reuses the daemon;
  sbt 1.x: use `sbt --client <cmd>` against the running server. Never runs sbt, never blocks.
- **`SessionEnd` hook** (`hooks/session-end.sh`): when a server is running for this workspace (port file
  `project/target/active.json` exists), shuts it down - `sbt shutdown` on sbt 2.x (the runner delegates to the
  sbtn thin client), `sbt --client shutdown` on sbt 1.x - with a fallback that kills the `sbt.xMain` JVM whose
  working directory is this workspace. Best-effort, never blocks.

## Skills

| Skill | Covers |
|---|---|
| `sbt-server` | sbt 1.x vs 2.x server model: runner vs launcher vs server vs sbtn thin client, client-server by default in 2.x, `--client` in 1.x, port file `project/target/active.json` and domain-socket/TCP modes, `exit` vs `shutdown`, per-worktree servers, how agents should invoke sbt (always via the server, memory via `.jvmopts`/`.sbtopts`/`SBT_OPTS`/`JAVA_OPTS`), BSP (`.bsp/sbt.json`) for Metals |
| `sbt-gotchas` | Workarounds for known issues: dependency-resolution lock contention across worktrees/Metals, stale `active.json`, `serverConnectionType := Tcp` (RCE fixed in 1.12.15/2.0.6 - keep the domain-socket default), `autoStartServer`/`-Dsbt.server.autostart`/`-Dsbt.server.forcestart`, Linux boot-socket permission errors, old sbt-metals removal, Bloop portable analysis for worktrees |

## Notes

- Hooks are read by Claude Code and Codex (both accept Claude-compatible plugin manifests and set
  `CLAUDE_PLUGIN_ROOT`). Harnesses without plugins get the skills via `skills/sbt`.
- The plugin version follows the current sbt 2.x stable release (2.1.2); the skills also cover 1.x builds, which
  are still widespread.
