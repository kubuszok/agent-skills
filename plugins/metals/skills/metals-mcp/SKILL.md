---
name: metals-mcp
description: >-
  Using the Metals MCP server (`metals-mcp`) from a coding agent for everything codebase-related: which MCP
  tools exist (compile-file/compile-module/compile-full, test, glob-search/typed-glob-search, inspect,
  get-docs, get-usages, get-source, import-build, find-dep, list-modules, format-file, scalafix rule tools),
  when to call each, search semantics and result caps, and how the server is wired (plugin .mcp.json stdio
  per workspace; manual stdio or HTTP config for Claude Code/Codex). Use whenever the task touches a Scala
  codebase - prefer these tools over grep/glob for symbol lookup, references, docs and compile errors, and
  call compile-file/compile-full after edits to get real compiler diagnostics.
license: Apache-2.0
metadata:
  library: metals
  library-version: "1.6.9"
---

# Metals MCP: using Metals tools instead of grep

This skill describes Metals **1.6.9**. Check `metals-mcp --version`; if it differs, see
<https://scalameta.org/metals/docs/features/mcp/>. MCP support exists since 1.5.3; the standalone
`metals-mcp` server since 1.6.6; stdio transport since 1.6.7.

The `metals` plugin registers one MCP server, `metals`, that runs
`metals-mcp --workspace <project dir> --transport stdio` (see the plugin's `.mcp.json` and
`scripts/metals-mcp.sh`). Every session in a worktree therefore talks to a Metals instance for that worktree.

## Wiring (if the plugin's .mcp.json was not picked up)

stdio (per project; `${CLAUDE_PROJECT_DIR}` is the session's project/worktree dir in Claude Code and Codex):

```json
{
  "mcpServers": {
    "metals": {
      "command": "metals-mcp",
      "args": ["--workspace", "${CLAUDE_PROJECT_DIR}", "--transport", "stdio"]
    }
  }
}
```

HTTP (when an editor runs Metals with `metals.startMcpServer: true`, or you started `metals-mcp --transport
http`): the endpoint is `http://localhost:<port>/mcp`, port in `.metals/mcp.json`:

```bash
claude mcp add --transport http metals "http://localhost:$(grep -oE 'localhost:[0-9]+' .metals/mcp.json | head -n1 | sed 's/.*://')/mcp"
```

`metals-mcp --client claude` prints the config snippet for a workspace.

## Tool catalog and when to use it

| Tool | Use it for |
|---|---|
| `glob-search` | Find symbols by (part of) their name across all modules and dependencies. Query matches the **last part** of the fully qualified name, ignoring case, at name boundaries (`Probe` finds `com.example.MidWordProbe`; `com.example` and `idWordProbe` do not). No wildcards. Results capped (`-Dmetals.max-mcp-search-results`, default 100). |
| `typed-glob-search` | Same, restricted to kinds: package, class, object, function, method, trait. |
| `inspect` | Members/signatures/constructors of a known symbol (package/object/trait/class/method). |
| `get-docs` | ScalaDoc of a symbol. |
| `get-usages` | All references/usages of a symbol across the project. |
| `get-source` | Source file of a symbol (incl. library sources) - use before editing an API you don't know. |
| `compile-file` | Compile one file; returns its errors, or the containing module's if the file is clean. **Call after every edit.** |
| `compile-module` / `compile-full` | Compile one build target / the whole project; diagnostics capped (`-Dmetals.max-mcp-compile-diagnostics`, default 10). Use `compile-full` after build changes or when errors may be elsewhere. |
| `test` | Run test suites/classes/methods (ScalaTest, MUnit, ZIO Test, ...). |
| `import-build` | Re-import the build after `build.sbt`/`project/*` changes. **Always call after build edits.** |
| `list-modules` | List build targets (use before compile-module/test). |
| `find-dep` | Search Coursier for a dependency's organization/artifact/latest version before adding it to the build. |
| `format-file` | Format saved files with the project's Scalafmt config (`files` for changed files, `all` for the workspace; `all` fails when filters match nothing). Call after edits. |
| `generate-scalafix-rule`, `run-scalafix-rule`, `list-scalafix-rules` | One-off refactorings across the project (rules stored in `.metals/rules`). |

Workflow rules for agents:

1. **Lookups**: use `glob-search`/`typed-glob-search` + `inspect`/`get-docs`/`get-usages`/`get-source` instead of
   `grep` for anything symbol-shaped; fall back to grep only for non-symbol text (log messages, config values).
2. **After every code edit**: `compile-file` on the edited file (then `compile-full` if errors point elsewhere);
   read the returned diagnostics - do not claim the code compiles without them.
3. **After build edits**: `import-build`, then `list-modules`/`compile-full`.
4. **After edits**: `format-file` with the changed files.
5. **Before adding a dependency**: `find-dep` to get exact coordinates and latest version.
6. **Tests**: `test` with the suite/class/method after behavior changes.

## Troubleshooting

- Tool fails with "no build target" / nothing indexed: the workspace was not imported - call `import-build`, then
  `compile-full` once; check `.metals/metals.log`.
- Stale results after switching branches/worktrees: each directory has its own server - make sure the MCP server
  runs with `--workspace` = the current worktree (the plugin does this via `${CLAUDE_PROJECT_DIR}`).
- Server not starting: `metals-mcp --version` works? Java present (`java -version`, `JAVA_HOME`)? Port already in
  use (HTTP mode)? See `.metals/metals.log` and the global log (`~/Library/Caches/org.scalameta.metals/global.log`
  on macOS, `$XDG_CACHE_HOME/org.scalameta.metals/` on Linux).

## Links

- MCP docs (full tool reference, config, release history): <https://scalameta.org/metals/docs/features/mcp/>
- Server properties (`-Dmetals.max-mcp-search-results`, `-Dmetals.max-mcp-compile-diagnostics`): linked from the
  new-editor page <https://scalameta.org/metals/docs/integrations/new-editor/>
