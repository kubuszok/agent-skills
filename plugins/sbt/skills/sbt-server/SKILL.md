---
name: sbt-server
description: >-
  How a coding agent should drive sbt through its server instead of one-shot JVMs, and clean up after itself:
  `sbt --client "a; b"` (one quoted string) on both 1.x and 2.x, what the runner does (sbt 2.x delegates to the
  sbtn thin client, also under `--batch`; `--server` runs a foreground server; `sbt bsp` is a full launcher JVM),
  one server per checkout (port file project/target/active.json, socket under $SBT_GLOBAL_SERVER_DIR or the global
  base), what the server does not pick up (environment, JAVA_HOME, .jvmopts, -D before 2.1.1, build changes
  without `reload`), one client at a time, telling a busy server from a stuck one, memory budgeting, finding and
  stopping the server of a worktree (including servers of deleted worktrees) without pkill, and the plugin's
  SessionStart/SessionEnd hooks. Use whenever running compile/test/publish or any sbt command in a Scala build,
  when sbt seems to hang, or when sbt processes must be found or stopped.
license: Apache-2.0
metadata:
  library: sbt
  library-version: "2.1.2"
---

# Driving sbt through its server

Describes the sbt **2.1.x** runner and server (checked against the sbt 2.1.2 sources) and contrasts 1.x where
it differs. The behaviour is decided by `sbt.version` in the build's `project/build.properties`, not by the
installed runner (one runner runs any version). Check it first. Docs: 1.x server
<https://www.scala-sbt.org/1.x/docs/sbt-server.html>, 2.x components
<https://www.scala-sbt.org/2.x/docs/en/guide/sbt-components.html>, 2.0 change summary
<https://www.scala-sbt.org/2.x/docs/en/changes/sbt-2.0-change-summary.html>.

## One rule for both versions

```bash
sbt --client "compile; test"          # ONE quoted string, tasks joined with ';'
sbt --client "core/testOnly *FooSpec"
sbt --client shutdown                 # when you are done in this directory
```

- `sbt --client` attaches the thin client to this checkout's server and starts the server in the background
  if none is running. On 2.x plain `sbt <cmd>` does the same, but writing `--client` everywhere keeps one form
  for 1.x and 2.x builds.
- Pass **one** argument. Several arguments (`sbt --client "a" "b"`) are joined into one command line and fail
  with `Expected ID character` / `Expected whitespace character`, or run `b` as arguments of `a`.
- Never start a second sbt in a checkout that has a server: bare `sbt` on 1.x, or `sbt --server`, starts
  another JVM on the same `target/` and fights the first one.
- A second client in the same checkout **queues** behind the first. A "hang" is often another session's
  command still running.

## What the runner actually does (2.x)

- `sbt <cmd>`, `sbt --client <cmd>` and also `sbt --batch <cmd>` go through **sbtn** (the native thin client).
  `--batch` only closes stdin; it is not a way to get a fresh JVM.
- `sbt --server <cmd>` runs the server in the foreground, without a client. This is what CI wants (one JVM that
  ends with the job), not what an agent session wants.
- `sbt bsp` (what `.bsp/sbt.json` runs for Metals/IntelliJ) is a full **launcher JVM**, not sbtn. See the
  `sbt-gotchas` skill for Metals and the agent sharing a server.
- `sbt shutdown` / `sbt --client shutdown` with no server running prints `no sbt server is running` and exits 0
  on 2.1.x. On 1.x and older 2.0.x, check for the port file first (the plugin's hooks do).

## One server per checkout

- The server writes the **port file** `project/target/active.json` in the build it serves; the client reads it
  from the current directory.
- Its socket lives in `<server dir>/<hash of the port file's path>/sock`. The server dir is
  `$SBT_GLOBAL_SERVER_DIR` if set, otherwise under sbt's global base (`~/.sbt/1.0/server` for 1.x;
  `~/.config/sbt/2/server` for 2.x on macOS and Linux).
- The hash comes from the checkout's own path, so each `git worktree` gets its own server. If a client ever
  appears to run *another* checkout's build, check that the command really ran in the intended directory
  (`cd` in a compound command, a symlinked path). A separate `SBT_GLOBAL_SERVER_DIR` per checkout isolates
  servers completely, and is the safe choice for scripted runs.
- Every worktree's server is a separate JVM (hundreds of MB to several GB). Budget for it.

## What a running server does not pick up

The server keeps the environment it started with:

| Change | What to do |
|---|---|
| `build.sbt`, `project/*.sbt`, `project/*.scala`, a plugin or library pin | `sbt --client "reload; …"` (sbt may also warn that build files changed) |
| A new commit when the version comes from git (sbt-git, sbt-dynver) | `reload` before `publishLocal`, or it publishes under the old version |
| Environment variables, `JAVA_HOME`/JDK, `PATH`, `.jvmopts`, `.sbtopts`, `SBT_OPTS` | `sbt --client shutdown`, then start again |
| `-Dkey=value` on the command line | 2.1.1+: the client restarts the server when these differ from the ones it started with (sbt/sbt#9682). Older: dropped silently, shut down first |

Flags a task must see belong in a file the build reads, not in the client's environment. The JDK a server runs
on is part of the build: check `java -version` in the server's log or restart it after switching JDKs.

## Busy or stuck?

- A cold compile of a big module legitimately takes minutes and prints nothing while the output is buffered.
  Look at the server's **CPU**, not at the silence: `ps -o pid,%cpu,rss,etime -p <pid>`. High CPU means it is
  working. Killing it mid-compile loses the work, and the next command starts the same cold compile again.
- 0% CPU for many minutes with a command outstanding is a real hang. `jstack <pid>` shows what it waits on
  (see `sbt-gotchas` for a task-graph deadlock). Then shut down that one server and rerun.
- Never decide "it finished" by waiting for text in the log (`until grep -q '[success]' …`, `tail -f | grep`).
  sbt caches compile and test results and skips unaffected work, so the text may never appear. Wait on the
  process (foreground with a timeout, or background with an exit notification), then read the exit code and the
  log.
- Log first, filter second: `sbt --client "…" 2>&1 | tee <scratch>/sbt.log`, then grep the file.
- Some agent harnesses kill a foreground process tree when the tool call ends (exit 137), and cap background
  calls. Run long builds as background jobs. A killed client mid-command can leave the server busy; the next
  client then reports `sbt server disconnected` or queues.

## Memory

Other agents and editors share the machine. Before starting a server or a heavy task:

- Check available memory and swap (`memory_pressure` and `sysctl vm.swapusage` on macOS, `free -m` on Linux)
  and the sbt servers already running (below). Growing swap means stop starting JVMs.
- Cap the heap per project in `.jvmopts` (`-Xmx4G`, `-Xss4m` for macro-heavy Scala 3 builds) or `SBT_OPTS`.
- A server that ran many builds can end in `OutOfMemoryError: Java heap space`; a task that dies without
  diagnostics late in a long session is usually the server. Shut it down and rerun.

## Finding and stopping servers

```bash
ps -axo pid,rss,etime,command | grep -E 'sbt-launch|xsbt\.boot|sbt\.xMain' | grep -v grep
lsof -a -p <pid> -d cwd -Fn | sed -n 's/^n//p'     # the checkout it serves (/proc/<pid>/cwd on Linux)
```

- Stop a server with `sbt --client shutdown` **in its directory**. Kill only that one PID if it does not stop.
- Never `pkill -f sbt` / `killall java`: it takes down other sessions' servers and editors' build servers.
- A server outlives the worktree it was started in. Servers whose working directory no longer exists serve
  nothing and are safe to kill by PID; they otherwise stay for days.
- Shut down every server you started (main checkout, worktrees, scratch clones) before reporting a task as done.
  Subagents that run inside the parent session do not trigger SessionEnd. The plugin's SubagentStop hook covers
  them in Claude Code; in other harnesses, or for directories the hook cannot see, end every brief with
  `sbt --client shutdown` in each directory the agent built in.

## The plugin's hooks

- **PreToolUse guard** (Claude Code; Bash and Monitor) refuses bare/batch/foreground `sbt`, several arguments
  to `sbt --client`, `pkill`/`killall`, deleting the shared sbt/Coursier/Ivy caches, polling loops on build
  output, and starting a new server when available memory is below `SBT_AGENT_MIN_FREE_MB` (default 3072). The
  refusal names the command to use instead. `SBT_AGENT_GUARD=0` disables it.
- **SubagentStop** reads the finished subagent's transcript and runs `sbt --client shutdown` in each directory
  it ran sbt in, except the session's own project directory.
- **SessionStart** prints the build's sbt version and the `--client` rule, lists sbt servers whose working
  directory was deleted (with PIDs), and shows the number of running servers and free memory.
  `SBT_AGENT_REAP_ORPHANS=1` makes it kill those orphaned servers instead of only listing them.
- **SessionEnd** runs `sbt --client shutdown` in the session's directory when its port file exists (with a
  timeout that works without coreutils). It then kills, by PID, a server whose working directory is that
  directory and that is still alive, and any server whose working directory was a deleted directory under it
  (removed worktrees).

## Links

- 2.x `sbt` command reference (incl. `shutdown`): <https://www.scala-sbt.org/2.x/docs/en/reference/sbt.html>
- 1.x server and `--client`: <https://www.scala-sbt.org/1.x/docs/sbt-server.html>
- sbt/sbt#9682 (thin client restarts the server when `-D` options change): <https://github.com/sbt/sbt/issues/9682>
