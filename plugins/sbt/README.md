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

- **`PreToolUse` guard** (`hooks/guard.py`, Bash and Monitor): refuses the sbt mistakes agents kept repeating,
  and says what to run instead:
  - bare `sbt`, `sbt -batch`, `sbt --server` (use `sbt --client "a; b"`);
  - several arguments to `sbt --client` (pass one `;`-joined string);
  - `pkill`/`killall` and `pgrep | xargs kill` (machine-wide; stop one server by directory or PID);
  - `rm -rf` of the shared sbt/Coursier/Ivy caches and pruning sbt 2's `cas` store;
  - loops that wait for build output text (sbt caches and skips work, so the text may never appear);
  - starting a *new* sbt server when available memory is below `SBT_AGENT_MIN_FREE_MB` (default 3072; `0`
    disables). `SBT_AGENT_GUARD=0` turns the guard off. Cases: `python3 hooks/guard_test.py`.
- **`SessionStart` hook** (`hooks/session-start.sh`): prints the build's sbt version and the `--client` rule,
  lists sbt servers whose directory no longer exists (servers of removed worktrees), and shows running servers
  and free memory. `SBT_AGENT_REAP_ORPHANS=1` kills the orphaned servers by PID instead of listing them.
- **`SubagentStop` hook** (`hooks/subagent_stop.py`): reads the finished subagent's transcript and runs
  `sbt --client shutdown` in each directory it built in (other than the session's own project directory).
  In-process subagents never trigger SessionEnd, so this is what stops their worktree servers.
- **`SessionEnd` hook** (`hooks/session-end.sh`): `sbt --client shutdown` in the session's directory, then
  kills by PID a server still running there and servers of deleted directories under it. Its `timeout` is
  raised in `hooks.json` (Claude Code's SessionEnd default is 1.5 s). Works on stock macOS (no coreutils).

## Skills

| Skill | Covers |
|---|---|
| `sbt-server` | Driving sbt through the server: `sbt --client "a; b"` for 1.x and 2.x, what the 2.x runner does (`--batch` still uses sbtn, `--server`, `sbt bsp`), one server per checkout (port file, socket, `SBT_GLOBAL_SERVER_DIR`), what a running server does not pick up (environment, JDK, `.jvmopts`, `-D` before 2.1.1, `reload`), busy vs stuck, memory, finding and stopping servers without `pkill` |
| `sbt-gotchas` | sbt 2 caching (`testFull`, `CachedCompileFailure`, shared `ac`/`cas` and a per-checkout `localCacheDirectory`, macros not re-expanded), spurious incremental errors, `maxErrors`, `coverageOff`, task-graph deadlock, server OOM, sbt-git/JGit in worktrees, scalafmt in worktrees, Metals and the agent on one server, JDK selection, stale port file, TCP mode, old sbt-metals |

## Notes

- Hooks are read by Claude Code and Codex (both accept Claude-compatible plugin manifests and set
  `CLAUDE_PLUGIN_ROOT`). Harnesses without plugins get the skills via `skills/sbt`.
- The plugin version follows the current sbt 2.x stable release (2.1.2); the skills also cover 1.x builds, which
  are still widespread.
