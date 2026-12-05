---
name: sbt-gotchas
description: >-
  Symptom, cause and fix for sbt problems agents keep hitting, mostly with sbt 2 and git worktrees: `test`
  reporting 0 or skipping suites (use testFull), a failure replayed as CachedCompileFailure after `clean`, the
  shared ~/Library/Caches/sbt/v2 (~/.cache/sbt/v2) ac/cas store across worktrees (dangling target/out symlinks,
  NoClassDefFoundError, nonsense "is not a member" errors, pruning cas) and a per-checkout localCacheDirectory,
  macros not re-expanded after clean, spurious Scala 3 incremental "Cyclic reference" errors, a task-graph deadlock
  at 0% CPU, OutOfMemoryError in a long-lived server, sbt-git/JGit versions becoming timestamps in a worktree,
  scalafmt "no matching files", maxErrors capping printed errors at 100, coverage left on, macro output invisible
  through --client, Metals' `sbt bsp` sharing the agent's server, the JDK picked by java_home or launchd, stale
  active.json, TCP server mode, old sbt-metals. Use when an sbt result looks wrong, stale or stuck.
license: Apache-2.0
metadata:
  library: sbt
  library-version: "2.1.2"
---

# sbt gotchas and fixes

Describes sbt **2.1.x** (verified against the 2.1.2 sources) and 1.x where noted. Check `sbt.version` in
`project/build.properties` first. Many surprises come from the build using a different sbt than assumed. Driving
the server (one quoted `--client` string, `reload`, shutdown, memory) is in the `sbt-server` skill.

## sbt 2 caching

sbt 2 caches task results like Bazel does: an **action cache** (`ac/`) maps task inputs to results, and a
**content-addressed store** (`cas/`) holds the outputs. Outputs are restored as symlinks into `cas`. The default
location is machine-wide: `~/Library/Caches/sbt/v2` on macOS, `~/.cache/sbt/v2` on Linux. Every checkout and
every sbt process on the machine shares it.

### `test` runs 0 suites or skips the one you changed

- **Symptom**: `passed: total 0` (2.0: `Passed: Total 0`), or a suite you expected to rerun did not.
- **Cause**: by design, `test` reruns a suite only when the classes it links change. This is not a bug. A spec
  that reads files at run time (lint over sources, golden files, generated resources) does not see those files
  as inputs, so its cached pass is replayed.
- **Fix**: `testFull` (or `testOnly <Suite>`) is the gate before a push and in CI. Declare files a spec reads as
  inputs of the test task. `-Dsbt.cache_test_result=false` turns test-result caching off for one run. Read the
  failure lines, not the totals, which vary between runs.

### A failure that survives `clean`: `CachedCompileFailure`

- **Symptom**: a compile fails again instantly after a fix or after `clean`, often with no diagnostics, or with
  `CachedCompileFailure`. It can show up in *another* worktree with identical inputs.
- **Cause**: the action cache recorded the failed result (for example a compile that raced a `clean`, or a macro
  that timed out under load) and replays it for the same inputs.
- **Fix**: move the action cache aside and rerun:
  `mv ~/Library/Caches/sbt/v2/ac ~/Library/Caches/sbt/v2/ac.stale-$(date +%F)`. `cleanFull` also works, but it
  clears the whole disk action-cache store the build uses. With the default location, that is every checkout's
  cache on the machine. Never `rm -rf ~/Library/Caches/sbt`: it cold-starts every other session.

### Dangling symlinks, `NoClassDefFoundError` for a class that exists, nonsense errors

- **Symptom**: `NoClassDefFoundError`/`ClassNotFoundException` for a class in the build, or errors like
  `value dsl is not a member of …` or cyclic-import errors in code that compiled a minute ago. Check with
  `find target/out -type l ! -exec test -e {} \; -print`.
- **Cause**: `target/out` links into `cas` blobs that were pruned (for example to free disk space, since `cas`
  grows to tens of GB with parallel worktrees), overwritten or still being written by another process. An `ac`
  entry whose blob is gone still counts as a hit.
- **Fix now**: `rm -rf target/out project/target` in the affected checkout and move `ac` aside (above). Never
  prune `cas` by age while checkouts still use it.
- **Fix for good (worktrees, parallel agents)**: one cache per checkout, in **both** `build.sbt` and
  `project/plugins.sbt` (the meta-build has its own):

  ```scala
  Global / localCacheDirectory := appConfiguration.value.baseDirectory.getCanonicalFile / "target" / "sbt-cache"
  ```

  Worktrees then never replay each other's results, `rm -rf target` resets one checkout, and `cleanFull` only
  touches that checkout. The price is a cold first build in each new worktree. Do not "fix" caching with
  `cacheStores := Seq.empty`.

### `clean` does not re-run macros

- **Symptom**: after changing a macro library, a compiler plugin, or a ServiceLoader-loaded macro extension,
  tests still behave like the old code. `clean` + `compile` finishes without `compiling N Scala sources`.
- **Cause**: the classes that use the macro did not change, so their cache key did not change, and their
  outputs are restored from the cache.
- **Fix**: confirm `compiling N Scala sources` in the log before trusting a result. Force re-expansion by
  changing the content of the sources that use the macro (append a comment, revert later), or use a
  per-checkout cache plus `cleanFull`.

## Compilation

### Spurious Scala 3 incremental errors

- **Symptom**: after editing shared sources, `Cyclic reference involving val …` or `value X is not a member of
  …` on unedited lines, finishing suspiciously fast.
- **Cause**: stale incremental (Zinc) state, common in macro-heavy Scala 3 code.
- **Fix**: `sbt --client "<module>/clean; <module>/compile"`. Trust the result of the clean compile.

### Error counts stop at 100

- `maxErrors` caps the *printed* diagnostics at 100. The summary line (`149 errors found`) has the real count.
  Raise it with `maxErrors := 100000` when you count errors from the log.

### Output you print from a macro does not show

- `System.err.println` inside a macro goes to the **server's** stderr, which `--client` does not show. Report
  through the compiler instead (`report.info` / `c.info`), or run once with `sbt --server`.

### `coverage` stays on

- An aborted `"coverage; test; coverageReport"` chain leaves `coverage` enabled in the server, and later
  compiles are instrumented. Run `coverageOff` (or `reload`).

### Build never finishes: task-graph deadlock (sbt 2)

- **Symptom**: a compile hangs at 0% CPU forever. `jstack <server pid>` shows the task thread parked in
  `sbt.ConcurrentRestrictions…take` / `Execute.processAll`, with idle workers and no compiler thread.
- **Cause** seen in practice: a cycle that sbt 1.x tolerated. Module A `dependsOn(B)` while B's task (for
  example `Test / unmanagedClasspath` or `packageBin / mappings`) pulls `(A / Compile / products).value`. sbt 2
  resolves the task graph eagerly and waits forever.
- **Fix**: break the cycle in the build (move the code that needs the other module, or make the edge one-way).
  Retrying, killing the server or disabling the cache does not help.

### `OutOfMemoryError: Java heap space` after many builds

- A long-lived server accumulates memory. Shut it down and rerun the failed task alone. In scripted loops,
  restart the server every N heavy builds. Raise `-Xmx` in `.jvmopts` only after checking free memory.

## Worktrees

### Version becomes a timestamp, or project load fails with `NoWorkTreeException`

- **Cause**: sbt-git's bundled JGit cannot read a linked worktree (`.git` is a file, not a directory). The
  version falls back to a timestamp, so tests of the version fail, a published snapshot gets the wrong version,
  or loading aborts.
- **Fix**: `ThisBuild / git.useConsoleForROGit := true` (sbt-git reads through the `git` CLI), or the plugin
  that wraps sbt-git at a version that sets it (sbt-kubuszok 0.2.6+).

### `scalafmt` says "no matching files" in a worktree

- The standalone `scalafmt` CLI resolves files against the main repository. Format through the build instead:
  `sbt --client scalafmtAll` (check with `scalafmtCheckAll`). The standalone launcher can also fail with
  `UnsupportedClassVersionError` on an older default JDK.

### Metals and the agent on one sbt server

- With Metals importing through sbt BSP (`.bsp/sbt.json`), Metals runs `sbt bsp`. That is a launcher JVM (not
  sbtn) talking to the checkout's server, so the agent's `sbt --client shutdown` also takes down Metals' build
  server. In one sbt 2.0.x setup, a BSP launcher started in the same server directory as scripted thin-client
  runs left those clients waiting at 0% CPU for 48 minutes.
- **Fix**: give scripted runs their own `SBT_GLOBAL_SERVER_DIR` (see `sbt-server`). Expect Metals to reconnect
  after a shutdown. Prefer Metals' default Bloop import when the agent drives sbt heavily.

## JDK and environment

- The server's JDK is fixed when it starts. After switching JDKs, `sbt --client shutdown` and start again.
- On macOS, `/usr/libexec/java_home -v N` silently answers another installed JDK when N is not registered. Check
  `java -version`.
- Jobs started by launchd/cron/systemd have no `JAVA_HOME` and a bare `PATH`, so `java` resolves to whatever
  `/usr/bin/java` picks (often the newest JDK). Export `JAVA_HOME` and put `$JAVA_HOME/bin` first in such jobs.

## Server plumbing

- **Stale `project/target/active.json`** after a crash or `kill -9`: the client cannot connect. sbt 2.1 retries
  a corrupt port file (sbt/sbt#9617). Otherwise delete it once you have confirmed (`ps` + cwd, see
  `sbt-server`) that no server for this checkout is alive, then rerun.
- **Never `serverConnectionType := ConnectionType.Tcp`**: TCP mode exposes the server on the network. A
  remote-code-execution issue in it was fixed in sbt 1.12.15 / 2.0.6. Keep the default local socket.
- **Linux "permission denied" on the boot socket** in batch builds (sbt/sbt#10141): make the server directory
  writable (`$XDG_RUNTIME_DIR` or `java.io.tmpdir`), or run with `-Dsbt.server.forcestart=true`.
- **`[error] Not a valid key: metalsEnable`**: an old `sbt-metals` plugin in `project/plugins.sbt`. Remove it;
  Metals ≥ 1.4 needs no sbt plugin.
- **"Waiting for lock on …"** (Ivy/Coursier cache or boot lock): two sbt processes resolving at once. Let one
  finish; it is not a hang.

## Links

- sbt 2 caching: <https://www.scala-sbt.org/2.x/docs/en/concepts/caching.html>
- sbt 2.0 change summary: <https://www.scala-sbt.org/2.x/docs/en/changes/sbt-2.0-change-summary.html>
- sbt-git (`useConsoleForROGit`): <https://github.com/sbt/sbt-git>
- Metals sbt import: <https://scalameta.org/metals/docs/build-tools/sbt/>
