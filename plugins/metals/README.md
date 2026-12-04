# `metals` plugin

Run [Metals](https://scalameta.org/metals/) **1.6.9** headless for coding agents (Claude Code, Codex, and other
harnesses that read `.claude-plugin` marketplaces and Agent Skills), with one Metals instance per workspace
directory - so every git worktree and every subagent session gets its own server, and it is shut down when the
session ends.

Install: `/plugin install metals@kubuszok` (Claude Code) or `codex plugin add metals@kubuszok` (Codex). See the
[root README](../../README.md) for other harnesses. For sbt projects also install
[`sbt`](../sbt) - it manages the sbt server lifecycle the same way.

## What it does

- **`.mcp.json`** (plugin root): registers an MCP server `metals` running
  `scripts/metals-mcp.sh --workspace ${CLAUDE_PROJECT_DIR} --transport stdio`, i.e. the standalone
  [`metals-mcp`](https://scalameta.org/metals/docs/features/mcp/) server over stdio, scoped to the session's
  project directory. Because Metals keys its server per workspace directory, each worktree/session/subagent
  gets its own Metals instance; concurrent servers in the *same* directory are supported (H2 AUTO_SERVER).
- **`scripts/metals-mcp.sh`**: resolves `metals-mcp` at the pinned version - on `PATH`, then in the hook's install
  dir, then via `cs launch org.scalameta:metals-mcp_2.13:<version>` - and execs it.
- **`SessionStart` hook** (`hooks/session-start.sh`): in Scala workspaces only (build.sbt / build.sc /
  project/build.properties / .bsp / .metals / .bloop present), installs `metals` and `metals-mcp` at the pinned
  version with Coursier into `~/.local/share/metals-agent/<version>/bin` (`METALS_VERSION`, default `1.6.9`;
  `METALS_INSTALL_DIR` to change) and adds it to `PATH` via `$CLAUDE_ENV_FILE`. Never blocks the session - on any
  failure it warns on stderr and exits 0.
- **`SessionEnd` hook** (`hooks/session-end.sh`): kills the `metals-mcp` processes whose `--workspace` is this
  project dir and any bare `metals` LSP server with this working directory (the harness already stops the MCP
  process, and Metals exits when its stdin closes - this is the safety net). Bloop is a shared per-user server
  and is left alone unless `METALS_AGENT_SHUTDOWN_BLOOP=1` (then `bloop exit` runs).

## Skills

| Skill | Covers |
|---|---|
| `metals-headless` | Requirements (Java, Coursier), installing `metals`/`metals-mcp`/`bloop` with `cs`, running Metals standalone (MCP stdio/HTTP, LSP over stdio via `coursier bootstrap`), the per-workspace-dir server model for worktrees and subagents, Bloop lifecycle, portable analysis across worktrees, shutdown, gotchas |
| `metals-mcp` | The MCP tool catalog (`glob-search`, `inspect`, `get-usages`, `get-source`, `compile-file`/`compile-full`, `test`, `import-build`, `find-dep`, `list-modules`, `format-file`, scalafix tools), when to call each, search semantics and caps, manual MCP config snippets, troubleshooting |

## Notes

- Hooks and `.mcp.json` are read by Claude Code and Codex (both accept Claude-compatible plugin manifests and set
  `CLAUDE_PLUGIN_ROOT`; Codex also honors plugin-bundled MCP servers and hooks). Harnesses without a plugin
  system get the skills via `skills/metals` and can wire the MCP server by hand - see `metals-mcp`.
- The pinned version follows the latest **stable** Metals release (1.6.9; 2.0.0-RC1 exists). Set
  `METALS_VERSION=2.0.0-RC1` to try the 2.0 line.
